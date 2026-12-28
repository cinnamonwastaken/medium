using System.Diagnostics;
using System.Reflection;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using static Medium.Text;

namespace Medium;

/// <summary>When Medium looks for a new version and what it offers. Nothing installs without a press.</summary>
public static class Updater
{
    /// <summary>A newer version, if one is known.</summary>
    public static Release? Found { get; private set; } = Kept();
    public static event Action? Changed;
    private static string Cache => Paths.File("update.json");
    private static string Downloads => Paths.File("updates");

    private static Release? Kept()
    {
        try { return File.Exists(Cache) && new FileInfo(Cache).Length <= 64 << 10 && Updates.Parse(File.ReadAllBytes(Cache)) is { } r && Updates.Newer(r.Version, Updates.Current) ? r : null; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }

    /// <summary>false = no usable answer.</summary>
    public static async Task<bool> Look()
    {
        Settings.Now.LookedForUpdates = DateTime.UtcNow; Settings.Save(false);
        if (await Updates.Look() is not var (release, data)) return false;
        Paths.Save(Cache, data);
        Found = Updates.Newer(release.Version, Updates.Current) ? release : null;
        Changed?.Invoke();
        return true;
    }

    internal static bool Playing => global::Medium.Launcher.Now.Running is not null || global::Medium.Launcher.Now.Starting || MainWindow.Now.Launching;
    private static bool Loading => Library.Now.Games.Any(g => g.Progress is > 0 and < 1);

    /// <summary>At every start, then every hour.</summary>
    public static async void Watch()
    {
        if (!OperatingSystem.IsWindows()) return;
        // The old version may still be closing, or a virus scanner looks at it.
        _ = Task.Run(async () => { for (var n = 0; n < 5 && !Updates.Tidy(Environment.ProcessPath, Downloads, DateTime.UtcNow); n++) await Task.Delay(3000); });
        await Task.Delay(3000);
        for (var starts = true; ;)
        {
            try
            {
                if (Settings.Now.LookForUpdates && !Playing)
                {
                    if (starts || Updates.Due(Settings.Now.LookedForUpdates, DateTime.UtcNow, 1)) { starts = false; await Look(); }
                    if (Found is { } r && Asks(r)) await Offer(r);
                }
            }
            catch (Exception e) { Log.Write("update", e.ToString()); }
            await Task.Delay(TimeSpan.FromMinutes(15));
        }
    }
    private static bool Asks(Release r) => Updates.Asks(r.Version, Settings.Now.SkippedUpdate, Settings.Now.OfferedUpdate, Settings.Now.OfferedAt, DateTime.UtcNow);
    /// <summary>Waits for a quiet window: not over the introduction, Big Picture, a game or another pop-up.</summary>
    private static async Task Offer(Release r)
    {
        while (!MainWindow.Now.Quiet || Playing) await Task.Delay(2000);
        if (!Settings.Now.LookForUpdates || Found != r || !Asks(r)) return;
        Settings.Now.OfferedUpdate = r.Version; Settings.Now.OfferedAt = DateTime.UtcNow; Settings.Save(false);
        MainWindow.Now.Show(new UpdateOffer(r));
    }

    public static void Skip(Release r) { Settings.Now.SkippedUpdate = r.Version; Settings.Save(false); }

    private static bool Refused()
    {
        if (Playing) MainWindow.Now.Say(L("Gerade nicht", "Not right now"), L("Ein Spiel läuft gerade. Aktualisiere Medium, wenn du fertig bist.", "A game is running. Update Medium when you are done."));
        else if (Loading) MainWindow.Now.Say(L("Gerade nicht", "Not right now"), L("Ein Spiel wird gerade geladen oder installiert. Aktualisiere Medium danach.", "A game is downloading or installing. Update Medium afterwards."));
        else return false;
        return true;
    }

    private static bool busy;
    public static async void Install(Release r)
    {
        if (busy || Refused()) return;
        busy = true; Trail.Add(Trail.Step.Updates);
        var view = new UpdateProgress(r);
        MainWindow.Now.Show(view);
        try { await Run(r, view); }
        catch (Exception e) { Log.Write("update", e.ToString()); Reports.Problem("An update could not be installed", null, $"{e.GetType().Name}: {e.Message}"); view.Done(); Failed(L("Die Aktualisierung hat nicht geklappt.", "The update did not work.")); }
        finally { busy = false; }
    }
    private static void Failed(string what) => MainWindow.Now.Say(L("Nicht aktualisiert", "Not updated"), what + " " + L("Deine Version bleibt, wie sie ist.", "Your version stays as it is."));

    private static async Task Run(Release r, UpdateProgress view)
    {
        var folder = Path.Combine(Downloads, Guid.NewGuid().ToString("N"));
        var zip = Path.Combine(folder, Updates.Package);
        void Drop() { try { if (Directory.Exists(folder)) Directory.Delete(folder, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
        var stop = view.Stop;
        var percent = -1;
        var good = await Task.Run(() => Updates.Download(r, zip, part => { if ((int)(part * 100) != percent) { percent = (int)(part * 100); Dispatcher.UIThread.Post(() => view.Show(part)); } }, stop));
        if (stop.IsCancellationRequested) { Drop(); return; }
        if (!good) { Drop(); view.Done(); Failed(L("Der Download ist nicht vollständig oder nicht richtig angekommen.", "The download did not arrive completely or correctly.")); return; }
        var unpacked = Path.Combine(folder, "files");
        var fresh = await Task.Run(() => Updates.Unpack(zip, unpacked) is { } exe && Updates.IsProgram(exe, r.Version) ? exe : null);
        if (stop.IsCancellationRequested) { Drop(); return; }
        view.Done();
        if (fresh is null) { Drop(); Failed(L("Das Paket ist nicht das erwartete.", "The package is not the expected one.")); return; }
        if (Refused()) { Drop(); return; }

        // Only Medium.exe itself is replaced: started any other way, the running program is something else.
        if (!OperatingSystem.IsWindows() || Environment.ProcessPath is not { } running || !Updates.IsProgram(running, Updates.Current))
        {
            ByHand(folder); return;
        }
        // Started from inside the zip: a swap there would be gone the next time. The new version gets a place of its own.
        if (Setup.Passing)
        {
            Preload();
            var there = Setup.Install(fresh) && Setup.Start(["--after", Environment.ProcessId.ToString()]);
            if (!there) { ByHand(folder); return; }
            Drop(); MainWindow.Now.Close(); return;
        }
        Preload();
        var result = Updates.Swap(running, fresh, () => Start(running));
        if (result == Swapped.NotWritable) { ByHand(folder); return; }
        if (result == Swapped.Failed) { Drop(); Failed(L("Die neue Version ließ sich nicht einsetzen oder starten.", "The new version could not be put in place or started.")); return; }
        Updates.Texts(unpacked, running);
        Drop();
        MainWindow.Now.Close();
    }

    private static void ByHand(string folder)
    {
        Opener.Folder(folder);
        MainWindow.Now.Say(L("Von Hand aktualisieren", "Update by hand"), L("Medium kann sich hier nicht selbst ersetzen. Der geprüfte Download ist im Explorer geöffnet: Schließ Medium, entpacke ihn und ersetze Medium.exe.", "Medium cannot replace itself here. The checked download is open in Explorer: close Medium, unpack it and replace Medium.exe."));
    }

    private static bool Start(string exe)
    {
        try
        {
            var p = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe)! };
            p.ArgumentList.Add("--after"); p.ArgumentList.Add(Environment.ProcessId.ToString());
            using var started = Boost.Plainly(() => Process.Start(p));
            return started is not null;
        }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { Log.Write("update", e.Message); return false; }
    }

    /// <summary>
    /// The single exe loads its parts when they are first needed, by its path. After the swap another file stands there,
    /// so everything is loaded before.
    /// </summary>
    private static void Preload()
    {
        var seen = new HashSet<string>();
        var next = new Stack<Assembly>([typeof(Updater).Assembly]);
        while (next.TryPop(out var a))
            foreach (var name in a.GetReferencedAssemblies())
                if (seen.Add(name.FullName))
                    try { next.Push(Assembly.Load(name)); }
                    catch (Exception e) when (e is IOException or BadImageFormatException) { }
    }
}

/// <summary>Medium as a loose exe offers to install itself, once. Later: Settings → General.</summary>
public sealed class InstallOffer() : Dialog(L("Medium installieren?", "Install Medium?"),
    Kit.Col(12, Kit.T(L("Medium bekommt einen festen Platz auf diesem PC, mit Symbol auf dem Desktop und im Startmenü. Danach aktualisiert es sich immer an derselben Stelle.", "Medium gets a fixed place on this PC, with an icon on the desktop and in the Start menu. After that it always updates in the same place."), 14, FontWeight.Normal, 0.9, true),
        Kit.T(L("Deine Spiele und Einstellungen bleiben. Entfernen kannst du Medium in den Windows-Einstellungen.", "Your games and settings stay. You can remove Medium in Windows Settings."), 13.5, FontWeight.Normal, 0.62, true)),
    (L("Installieren", "Install"), Now), (L("Jetzt nicht", "Not Now"), null))
{
    public static bool Fits => Setup.Possible && !Setup.Here;
    public static async void Now()
    {
        if (Updater.Playing) { MainWindow.Now.Say(L("Gerade nicht", "Not right now"), L("Ein Spiel läuft gerade. Installiere Medium, wenn du fertig bist.", "A game is running. Install Medium when you are done.")); return; }
        Trail.Add(Trail.Step.Installs);
        if (Environment.ProcessPath is { } exe && await Task.Run(() => Setup.Install(exe)) && Setup.Start(["--after", Environment.ProcessId.ToString()])) { MainWindow.Now.Close(); return; }
        Reports.Problem("Medium could not be installed");
        MainWindow.Now.Say(L("Nicht installiert", "Not installed"), L("Windows hat es nicht zugelassen. Medium läuft weiter wie bisher.", "Windows did not allow it. Medium goes on as before."));
    }
    public static async void Come()
    {
        if (!Fits || Settings.Now.InstallAsked) return;
        for (var quiet = 0; quiet < 2; quiet = MainWindow.Now.Quiet && !Updater.Playing && Settings.Now.Introduced ? quiet + 1 : 0) await Task.Delay(1000);
        Settings.Now.InstallAsked = true; Settings.Save(false);
        MainWindow.Now.Show(new InstallOffer());
    }
}

/// <summary>What Medium may report, each kind with a yes of its own.</summary>
public sealed class ReportChoice
{
    public bool Crashes = Settings.Now.CrashReports == true, Problems = Settings.Now.ReportProblems, Names = Settings.Now.ReportNames, Number = Settings.Now.ReportNumbered, Speed = Settings.Now.ReportSpeed;
    public bool None => !Crashes && !Problems && !Names && !Number && !Speed;
    /// <summary>What holds whatever is chosen. The same words stand in CrashReportViews.swift, android's ReportViews.kt and PRIVACY.md.</summary>
    private static (string Icon, string Text)[] Facts =>
    [
        ("lock.fill", L("Nie dein Name, Konto, Passwörter oder Dateien.", "Never your name, account, passwords or files.")),
        ("globe", L("Liegt bei Sentry, einem eigenen Unternehmen, in der EU, höchstens 90 Tage. Nur der Entwickler von Medium liest es.", "Stored at Sentry, a separate company, in the EU for 90 days at most. Only Medium’s developer reads it.")),
        ("arrow.counterclockwise", L("Du kannst es jederzeit unter Einstellungen → Datenschutz ändern.", "You can change it under Settings → Privacy at any time.")),
    ];
    public const double Width = 640;
    public static string Name => L("Darf Medium Fehlerberichte senden?", "May Medium send error reports?");
    public static string Sentry => L("Sie helfen dem Entwickler, Fehler zu beheben.\nOhne deine Einwilligung wird nichts gesendet.", "They help the developer fix what breaks.\nNothing is sent without your consent.");
    private (bool, bool, bool, bool, bool) Now => (Crashes, Problems, Names, Number, Speed);
    private void Set(bool all) => Crashes = Problems = Names = Number = Speed = all;

    /// <summary>The whole pop-up: the two answers for everything first, then each kind by itself, and on wish what a report looks like.</summary>
    /// <param name="answer">true and false for everything, null for what was chosen by hand.</param>
    public Control Page(Action<bool?> answer, bool changes = false)
    {
        if (!changes) Set(false);
        var before = Now;
        var title = Kit.Title(Name, 30); title.TextWrapping = TextWrapping.Wrap; title.TextAlignment = TextAlignment.Center; title.Margin = new(0, 16, 0, 0);
        var words = Kit.T(Sentry, 15, FontWeight.Normal, 0.75, true); words.TextAlignment = TextAlignment.Center; words.Margin = new(0, 6, 0, 16);
        var page = Kit.Col(0, new LinkPicture(60, true) { HorizontalAlignment = HorizontalAlignment.Center, Margin = new(0, 4, 0, 0) }, title, words);
        var some = Kit.Button(L("Auswahl erlauben", "Allow Selection"), null, Look.White, () => answer(null), 13.5); some.Height = 40; some.HorizontalAlignment = HorizontalAlignment.Right;
        var save = Kit.Button(L("Sichern", "Save"), null, Look.White, () => answer(null), 13.5); save.Height = 40; save.HorizontalAlignment = HorizontalAlignment.Right;
        // Only once something was chosen by hand.
        var last = new Grid { Children = { some, save }, Margin = new(0, 14, 0, 0) };
        void Paint() { some.IsVisible = Now != before && !None; save.IsVisible = Now != before && None; last.IsVisible = Now != before; }
        page.Children.Add(Choice(all => answer(all), Paint)); Paint();
        // The pop-up keeps a last row like this in sight.
        page.Children.Add(last);
        return page;
    }
    private static Tap Policy { get { var b = Kit.Button(L("Datenschutz bei Sentry", "Sentry’s Privacy Policy"), null, Look.Soft, () => Opener.Open("https://sentry.io/privacy/"), 14); b.HorizontalAlignment = HorizontalAlignment.Left; return b; } }
    /// <summary>For the introduction and the pop-up. Without `answer` the two buttons only turn the switches.</summary>
    public Control Choice(Action<bool>? answer = null, Action? changed = null)
    {
        var col = Kit.Col(12); var rows = new Panel(); var example = new Panel { IsVisible = false }; Tap? shows = null;
        void Turn(Action? then) { then?.Invoke(); if (example.IsVisible) Example(); }
        void Fill() { rows.Children.Clear(); rows.Children.Add(Rows(() => Turn(changed)).With(r => r.Spacing = 7)); }
        void Example()
        {
            example.Children.Clear();
            var box = new Border { Background = new SolidColorBrush(Color.FromArgb(71, 0, 0, 0)), CornerRadius = new(18), Child = new ScrollViewer { MaxHeight = 260, Content = Lines(Medium.Reports.Example(Crashes, Problems, Names, Number, Speed)).Margin(18, 16, 18, 16) } };
            example.Children.Add(Kit.Col(12, Kit.T(L("Das ist alles, was beim Entwickler ankommt, hier von deinem PC. Nur was passiert ist, ist ausgedacht.", "This is all the developer receives, here from your PC. Only what happened is made up."), 13.5, FontWeight.Normal, 0.7, true), box,
                Kit.T(L("Beim Senden sieht Sentry technisch bedingt deine IP-Adresse. Sie steht nicht im Bericht.", "For technical reasons, Sentry sees your IP address while sending. It is not in the report."), 13.5, FontWeight.Normal, 0.7, true)));
        }
        // Yes is the white one (owner's wish); no is as large, beside it, and just as quick.
        Tap Both(string name, bool all) { var b = Kit.Button(name, null, all ? Look.White : Look.Soft, () => { if (answer is not null) answer(all); else { Set(all); Fill(); Turn(changed); } }, 14); b.Height = 42; b.HorizontalAlignment = HorizontalAlignment.Stretch; return b; }
        var yes = Both(L("Alles erlauben", "Allow All"), true); var no = Both(L("Nicht erlauben", "Don’t Allow"), false); Grid.SetColumn(no, 2);
        col.Children.Add(new Grid { ColumnDefinitions = new("*,12,*"), Children = { yes, no } });
        col.Children.Add(Kit.T(L("Oder wähle selbst", "Or choose yourself"), 17, FontWeight.SemiBold).Margin(0, 8, 0, 0));
        Fill(); col.Children.Add(rows);
        col.Children.Add(Kit.Col(10, [.. Facts.Select(f =>
        {
            var g = new Grid { ColumnDefinitions = new("30,*") }; var t = Kit.T(f.Text, 13.5, FontWeight.Normal, 0.7, true); Grid.SetColumn(t, 1);
            g.Children.Add(new Icon(f.Icon, 18) { HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top }); g.Children.Add(t); return (Control)g;
        })]).Margin(0, 6, 0, 0));
        var look = new Panel(); var policy = Policy; policy.Height = 40; col.Children.Add(Kit.Row(10, look, policy)); col.Children.Add(example);
        void Name() { look.Children.Clear(); shows = Kit.Button(example.IsVisible ? L("Beispiel ausblenden", "Hide the Example") : L("So sieht ein Bericht aus", "What a Report Looks Like"), null, Look.Soft, () => { example.IsVisible = !example.IsVisible; if (example.IsVisible) Example(); Name(); }, 14); shows.Height = 40; look.Children.Add(shows); }
        Name();
        return col;
    }
    /// <summary>Everything in one report, line by line.</summary>
    public static StackPanel Lines(Draft d) => Kit.Col(9, [.. d.Lines().Select(l =>
    {
        var g = new Grid { ColumnDefinitions = new("170,*") };
        var text = Kit.T(l.Text, 13, FontWeight.Normal, 0.95, true); Grid.SetColumn(text, 1);
        g.Children.Add(Kit.T(l.Name, 13, FontWeight.Normal, 0.62, true).With(n => n.VerticalAlignment = VerticalAlignment.Top)); g.Children.Add(text);
        return (Control)g;
    })]);
    public static string Summary
    {
        get
        {
            var s = Settings.Now; var all = new List<string>();
            if (s.CrashReports == true) all.Add(L("Abstürze von Medium", "Crashes of Medium"));
            if (s.ReportProblems) all.Add(L("Spiele und Updates, die scheitern", "Games and updates that fail"));
            if (s.ReportSpeed) all.Add(L("Wie lange etwas dauert", "How long things take"));
            if (s.ReportNames) all.Add(L("Name des Spiels", "Name of the game"));
            if (s.ReportNumbered) all.Add(L("Zufällige Nummer", "Random number"));
            return all.Count == 0 ? L("Aus. Medium schickt nichts.", "Off. Medium sends nothing.") : string.Join(", ", all);
        }
    }
    private StackPanel Rows(Action? changed = null) => Kit.Col(10,
        Kit.Line(L("Abstürze von Medium", "Crashes of Medium"), L("Der Fehler, die Stelle und welcher PC es ist.", "The error, where it happened and which PC."), Kit.Switch(Crashes, on => { Crashes = on; changed?.Invoke(); })),
        Kit.Line(L("Spiele und Updates, die scheitern", "Games and updates that fail"), L("Dazu Fehlermeldung, Shop, Strom und Bildschirme.", "Adds the error message, store, power and displays."), Kit.Switch(Problems, on => { Problems = on; changed?.Invoke(); })),
        Kit.Line(L("Wie lange etwas dauert", "How long things take"), L("Medium öffnen, ein Spiel starten, langsame Seiten.", "Opening Medium, starting a game, slow pages."), Kit.Switch(Speed, on => { Speed = on; changed?.Invoke(); })),
        Kit.Line(L("Name des Spiels", "Name of the game"), L("Nur bei Spielen von Steam.", "Only for games from Steam."), Kit.Switch(Names, on => { Names = on; changed?.Invoke(); })),
        Kit.Line(L("Zufällige Nummer", "Random number"), L("Zeigt, welche Berichte zusammengehören.", "Shows which reports belong together."), Kit.Switch(Number, on => { Number = on; changed?.Invoke(); })));
    public ReportChoice All() { Crashes = Problems = Names = Number = Speed = true; return this; }
    public void Save(bool answered = true)
    {
        var s = Settings.Now; s.CrashReports = Crashes; s.ReportProblems = Problems; s.ReportNames = Names; s.ReportNumbered = Number; s.ReportSpeed = Speed;
        Reports.Chosen(answered);
    }
}

/// <summary>Sentry and Medium in white, and six dots between them that turn like a loading sign.</summary>
public sealed class LinkPicture : StackPanel
{
    private readonly RotateTransform turn = new();
    public LinkPicture(double size, bool named = false)
    {
        Orientation = Orientation.Horizontal; Spacing = size * 0.62;
        Avalonia.Automation.AutomationProperties.SetName(this, L("Von Medium zu Sentry", "From Medium to Sentry"));
        Control Side(string name, Icon mark)
        {
            mark.HorizontalAlignment = HorizontalAlignment.Center; mark.VerticalAlignment = VerticalAlignment.Center;
            var picture = new Panel { Width = size, Height = size, Children = { mark } }; if (!named) return picture;
            var t = Kit.T(name, 15, FontWeight.SemiBold); t.HorizontalAlignment = HorizontalAlignment.Center; return Kit.Col(10, picture, t);
        }
        var ring = new Canvas { Width = size, Height = size, VerticalAlignment = VerticalAlignment.Top, RenderTransform = turn };
        for (var n = 0; n < 6; n++)
        {
            // The first is the brightest and largest, the rest fall off behind it.
            double k = n == 0 ? 0 : 6 - n, d = size * (0.13 - k * 0.0085), a = n * Math.PI / 3;
            var dot = new Avalonia.Controls.Shapes.Ellipse { Width = d, Height = d, Fill = Brushes.White, Opacity = 1 - k * 0.11 };
            Canvas.SetLeft(dot, size / 2 + Math.Sin(a) * size * 0.34 - d / 2); Canvas.SetTop(dot, size / 2 - Math.Cos(a) * size * 0.34 - d / 2); ring.Children.Add(dot);
        }
        Children.Add(Side("Sentry", new Icon("mark.sentry", size)));
        Children.Add(ring);
        var clear = new LinearGradientBrush { StartPoint = new(0, 0, Avalonia.RelativeUnit.Relative), EndPoint = new(1, 1, Avalonia.RelativeUnit.Relative), GradientStops = { new(Color.FromArgb(242, 255, 255, 255), 0), new(Color.FromArgb(128, 255, 255, 255), 1) } };
        Children.Add(Side("Medium", new Icon("mark.medium", size * 0.86).With(i => i.SetValue(Avalonia.Controls.Documents.TextElement.ForegroundProperty, clear))));
    }
    /// <summary>Two times round, a step at a time, then they rest.</summary>
    protected override void OnAttachedToVisualTree(Avalonia.VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        if (!Clock.Moves) return;
        var t = -0.5;
        Clock.Run(dt =>
        {
            t += dt; var steps = Math.Clamp(t / 0.472, 0, 12); var part = Math.Min(1, (steps - Math.Floor(steps)) / 0.8);
            turn.Angle = steps >= 12 ? 0 : (Math.Floor(steps) + 1 - Math.Pow(1 - part, 3)) * 60;
            return steps < 12 && TopLevel.GetTopLevel(this) is not null;
        });
    }
}

/// <summary>Asked once. Leaving without an answer changes nothing and is not asked again.</summary>
public sealed class ReportQuestion : Dialog
{
    public ReportQuestion() : this(new(), new()) { }
    private sealed class Door { public Action? Close; }
    private ReportQuestion(ReportChoice c, Door door) : base(null, c.Page(all =>
    {
        if (all == true) c.All(); else if (all == false) c.Crashes = c.Problems = c.Names = c.Number = false;
        c.Save(); door.Close?.Invoke();
    }), ReportChoice.Width) => door.Close = Close;
    protected override void OnDetachedFromVisualTree(Avalonia.VisualTreeAttachmentEventArgs e)
    {
        base.OnDetachedFromVisualTree(e);
        // The buttons answer right after the pop-up has gone.
        Dispatcher.UIThread.Post(() => { if (!Settings.Now.ReportsAnswered) new ReportChoice().Save(false); }, DispatcherPriority.Background);
    }
    /// <summary>Right after the start, once nothing else is open; new people meet it in the introduction.</summary>
    public static async void Come()
    {
        if (!OperatingSystem.IsWindows() || Settings.Now.ReportsAnswered || !Settings.Now.Introduced) return;
        for (var quiet = 0; quiet < 1; quiet = MainWindow.Now.Quiet && !Updater.Playing ? quiet + 1 : 0) { await Task.Delay(1500); if (Settings.Now.ReportsAnswered) return; }
        MainWindow.Now.Show(new ReportQuestion());
    }
}

/// <summary>Settings: another choice.</summary>
public sealed class ReportSettings : Dialog
{
    private sealed class Door { public Action? Close; }
    public ReportSettings(ReportChoice c, Action done) : this(c, done, new()) { }
    private ReportSettings(ReportChoice c, Action done, Door door) : base(null, c.Page(all =>
    {
        if (all == true) c.All(); else if (all == false) c.Crashes = c.Problems = c.Names = c.Number = false;
        c.Save(); door.Close?.Invoke(); done();
    }, true), ReportChoice.Width) => door.Close = Close;
}

/// <summary>Right after something went wrong: one report, with everything that is in it. Goes out only with the press.</summary>
public sealed class TroubleOffer : Dialog
{
    private sealed class Door { public Action? Close; }
    public TroubleOffer(Draft d) : this(d, new()) { }
    private TroubleOffer(Draft d, Door door) : base(L("Einen Bericht darüber senden?", "Send a report about this?"), Inner(d, door), 640) => door.Close = Close;
    private static Control Inner(Draft d, Door door)
    {
        // Yes and no look the same: nobody is to be led to a yes.
        Tap Soft(string name, Action? also) { var b = Kit.Button(name, null, Look.Soft, () => { door.Close?.Invoke(); also?.Invoke(); }, 14); b.Height = 40; return b; }
        var never = Soft(L("Nicht mehr fragen", "Don’t Ask Again"), () => { Settings.Now.AskAfterTrouble = false; Settings.Save(); }); never.HorizontalAlignment = HorizontalAlignment.Left;
        var answers = Kit.Row(10, Soft(L("Nicht senden", "Don’t Send"), null), Soft(L("Senden", "Send"), () => { Reports.Offered(d); MainWindow.Now.Say(L("Danke", "Thanks"), L("Der Bericht ist unterwegs.", "The report is on its way.")); }));
        answers.HorizontalAlignment = HorizontalAlignment.Right;
        var rows = ReportChoice.Lines(d);
        return Kit.Col(14, Kit.T(d.Title, 15, FontWeight.SemiBold, 1, true),
            Kit.T(L("Er geht an den Entwickler von Medium und liegt bei Sentry in der EU, höchstens 90 Tage.\nDas ist der ganze Inhalt:", "It goes to Medium’s developer and is stored by Sentry in the EU for 90 days at most.\nThis is everything in it:"), 13.5, FontWeight.Normal, 0.7, true),
            new ScrollViewer { MaxHeight = 270, Content = rows.Margin(0, 4, 14, 22),
                OpacityMask = new LinearGradientBrush { StartPoint = new(0, 0, Avalonia.RelativeUnit.Relative), EndPoint = new(0, 1, Avalonia.RelativeUnit.Relative), GradientStops = { new(Colors.White, 0), new(Colors.White, 0.9), new(Colors.Transparent, 1) } } },
            new Grid { Children = { never, answers }, Margin = new(0, 6, 0, 0) });
    }
    /// <summary>Looks every second whether something is waiting and nothing is in its way.</summary>
    public static async void Come()
    {
        if (!OperatingSystem.IsWindows()) return;
        if (Reports.LastCrash() is { } c) Trouble.Offer(c);
        while (true)
        {
            await Task.Delay(1000);
            if (Trouble.Waits && Settings.Now.ReportsAnswered && Settings.Now.Introduced && MainWindow.Now.Quiet && !Updater.Playing && Trouble.Take() is { } d) MainWindow.Now.Show(new TroubleOffer(d));
        }
    }
}

/// <summary>An idea, praise or a problem, in the user's own words. Goes out with the press, whatever else is switched off.</summary>
public sealed class ProblemDialog : Dialog
{
    private sealed class Said { public string Topic = ""; public Action? Close; public readonly TextBox Words = Kit.Field("", 15); }
    private static readonly string[] problems = ["look", "engine", "stuck", "controls", "other"];
    public ProblemDialog(Game? game, string topic = "") : this(game, new Said { Topic = topic }) { }
    private ProblemDialog(Game? game, Said s) : base(game is null ? "Feedback" : L("Problem melden", "Report a problem"), Inner(game, s), 580)
    {
        s.Close = Leave;
        Loses = () => string.IsNullOrWhiteSpace(s.Words.Text) ? null : (L("Text verwerfen?", "Discard your text?"), L("Was du geschrieben hast, ist dann weg.", "What you wrote will be gone."));
        AttachedToVisualTree += (_, _) => Avalonia.Threading.Dispatcher.UIThread.Post(() => s.Words.Focus());
    }
    private static Control Inner(Game? game, Said s)
    {
        if (s.Topic == "") s.Topic = game is null ? "idea" : "start";
        s.Words.MaxLength = 1000; s.Words.AcceptsReturn = true; s.Words.TextWrapping = TextWrapping.Wrap; s.Words.Height = 132; s.Words.FontWeight = FontWeight.Medium; s.Words.VerticalContentAlignment = VerticalAlignment.Top;
        var with = Kit.T("", 13, FontWeight.Normal, 0.62, true); var more = Kit.T("", 13, FontWeight.Normal, 0.62, true); more.IsVisible = false;
        var kinds = new Grid { ColumnDefinitions = new("*,10,*,10,*") }; var parts = new Panel(); var tiles = new List<(string Kind, Tap Tap)>();
        Tap which = null!, send = null!;
        var last = problems.Contains(s.Topic) ? s.Topic : problems[0];
        bool Ready() => !Reports.Opinion(s.Topic) || !string.IsNullOrWhiteSpace(s.Words.Text);
        void Turn(string topic)
        {
            s.Topic = topic; var opinion = Reports.Opinion(topic);
            foreach (var (kind, tap) in tiles) tap.On = kind == topic || kind == "problem" && !opinion;
            parts.IsVisible = game is not null || !opinion;
            s.Words.Watermark = topic switch { "idea" => L("Was wünschst du dir?", "What would you like?"), "good" => L("Was gefällt dir?", "What do you like?"), _ => L("Was ist passiert? (freiwillig)", "What happened? (optional)") };
            with.Text = opinion ? L("Nur deine Worte und die Versionen von Medium und Windows gehen mit.", "Only your words and the versions of Medium and Windows go along.")
                : game is { Store: Store.Steam } ? L("Der Name des Spiels und technische Angaben gehen mit.", "The game’s name and technical details go along.") : L("Technische Angaben gehen mit.", "Technical details go along.");
            with.Text += "\n" + L("Bitte keine Namen oder Passwörter.", "Please no names or passwords.");
            more.Text = L("Mediums Version, letzte Schritte und Einstellungen, Windows, Grafikchip mit Treiber, Prozessor, Arbeitsspeicher und freier Speicherplatz.", "Medium’s version, last steps and settings, Windows, graphics chip and driver, processor, memory and free storage.");
            which.IsVisible = !opinion; if (opinion) more.IsVisible = false;
            send.Opacity = Ready() ? 1 : 0.4;
        }
        Tap Tile(string kind, string icon, string name)
        {
            var inside = Kit.Col(9, new Icon(icon, 26) { HorizontalAlignment = HorizontalAlignment.Center }, Kit.T(name, 14.5, FontWeight.SemiBold).With(t => t.HorizontalAlignment = HorizontalAlignment.Center)); inside.VerticalAlignment = VerticalAlignment.Center;
            var t = new Tap(inside, Look.Bare, () => { if (kind != "problem") Turn(kind); else if (Reports.Opinion(s.Topic)) Turn(last); s.Words.Focus(); }) { Height = 88, Corner = 16 };
            Grid.SetColumn(t, tiles.Count * 2); tiles.Add((kind, t)); return t;
        }
        void Part(string topic) { last = topic; Turn(topic); s.Words.Focus(); }
        which = new Tap(Kit.T(L("Welche?", "Which ones?"), 13, FontWeight.SemiBold), Look.Bare, () => more.IsVisible = !more.IsVisible) { Corner = 8, Inset = new(8, 3), Margin = new(-8, 0, 0, 0), HorizontalAlignment = HorizontalAlignment.Left };
        send = Kit.Button(L("Senden", "Send"), null, Look.White, () =>
        {
            if (!Ready()) { s.Words.Focus(); return; }
            var opinion = Reports.Opinion(s.Topic);
            Reports.ByHand(s.Topic, s.Words.Text ?? "", game); s.Close?.Invoke();
            MainWindow.Now.Say(L("Danke", "Thank you"), opinion ? L("Dein Feedback ist unterwegs.", "Your feedback is on its way.") : L("Dein Bericht ist unterwegs.", "Your report is on its way."));
        }, 13);
        send.Height = 38;
        if (game is null)
        {
            kinds.Children.Add(Tile("idea", "sparkles", L("Idee", "Idea"))); kinds.Children.Add(Tile("good", "heart", L("Lob", "Praise"))); kinds.Children.Add(Tile("problem", "flag", L("Problem", "Problem")));
            parts.Children.Add(Kit.Choice<string>([("look", L("Aussehen", "Looks")), ("engine", L("Spiele", "Games")), ("stuck", L("Absturz", "Crash")), ("controls", L("Steuerung", "Controls")), ("other", L("Anderes", "Other"))], last, Part));
        }
        else parts.Children.Add(Kit.Choice<string>([("start", L("Startet nicht", "Won’t start")), ("stutter", L("Ruckelt", "Stutters")), ("picture", L("Bild", "Picture")), ("sound", L("Ton", "Sound")), ("controls", L("Steuerung", "Controls")), ("other", L("Anderes", "Other"))], s.Topic, Part));
        s.Words.TextChanged += (_, _) => send.Opacity = Ready() ? 1 : 0.4;
        Turn(s.Topic);
        Tap Soft(string name, string? icon, Action act) { var b = Kit.Button(name, icon, Look.Soft, act, 13.5); b.Height = 38; return b; }
        // One way only: whoever wants an answer writes in public.
        var github = game is null ? Soft(L("Auf GitHub schreiben", "Write on GitHub"), "globe", () => Opener.Open("https://github.com/cinnamonwastaken/medium/issues")) : null;
        if (github is not null) ToolTip.SetTip(github, L("Dort kann ich dir antworten. Dafür brauchst du ein Konto bei GitHub.", "I can answer you there. You need a GitHub account for that."));
        var end = Kit.Row(10, github, Soft(L("Abbrechen", "Cancel"), null, () => s.Close?.Invoke()), send); end.HorizontalAlignment = HorizontalAlignment.Right;
        return Kit.Col(14, game is null ? kinds : Kit.T(game.Name, 14.5, FontWeight.Medium, 0.7, true), parts,
            new Border { Background = Kit.White(0.1), CornerRadius = new(14), Padding = new(14, 10, 10, 10), Child = s.Words },
            Kit.Col(3, with, which, more), end);
    }
}

/// <summary>A new version is there.</summary>
public sealed class UpdateOffer(Release r) : Dialog(L($"Medium {r.Version} ist da", $"Medium {r.Version} is here"),
    Kit.Col(12, r.News.Count > 0 ? NewsDialog.Rows(r.News.Select(n => (global::Medium.Icon.Exists(n.Icon) ? n.Icon : "sparkles", n.Title, n.Text, false)), 18).Margin(0, 0, 0, 8) : r.Notes == "" ? null : Kit.T(r.Notes, 14, FontWeight.Normal, 0.85, true), Kit.T(Text.Size(r.Size), 12.5, FontWeight.Medium, 0.6)),
    (L("Aktualisieren", "Update"), () => Updater.Install(r)), (L("Später", "Later"), null), (L("Version überspringen", "Skip This Version"), () => Updater.Skip(r)));

/// <summary>The download, with its way out. Closing it in any way cancels.</summary>
public sealed class UpdateProgress : Dialog
{
    private readonly CancellationTokenSource stop = new();
    private readonly Rolling state;
    private readonly Border fill;
    private bool done;
    public CancellationToken Stop => stop.Token;
    public UpdateProgress(Release r) : this(new Rolling(13.5, FontWeight.Medium, 0.8) { Text = L("Wird geladen …", "Downloading…") }, new Border { Height = 6, Width = 0, CornerRadius = new(3), Background = Kit.White(0.9), HorizontalAlignment = HorizontalAlignment.Left }, r) { }
    private UpdateProgress(Rolling state, Border fill, Release r) : base(L($"Medium {r.Version} wird geholt", $"Getting Medium {r.Version}"),
        Kit.Col(12, state, new Border { Width = 384, Height = 6, CornerRadius = new(3), Background = Kit.White(0.16), Child = fill, HorizontalAlignment = HorizontalAlignment.Left }),
        (L("Abbrechen", "Cancel"), null))
    { this.state = state; this.fill = fill; }
    public void Show(double part)
    {
        fill.Width = 384 * Math.Clamp(part, 0, 1);
        state.Text = part < 1 ? L($"Wird geladen, {Percent(part)}", $"Downloading, {Percent(part)}") : L("Wird geprüft …", "Checking…");
    }
    /// <summary>The work is over: closing no longer means cancelling.</summary>
    public void Done() { done = true; base.Close(); }
    public override void Close() { if (!done) { done = true; stop.Cancel(); } base.Close(); }
}
