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

    /// <summary>Some seconds after the start, then whenever a day is over.</summary>
    public static async void Watch()
    {
        if (!OperatingSystem.IsWindows()) return;
        // The old version may still be closing, or a virus scanner looks at it.
        _ = Task.Run(async () => { for (var n = 0; n < 5 && !Updates.Tidy(Environment.ProcessPath, Downloads, DateTime.UtcNow); n++) await Task.Delay(3000); });
        await Task.Delay(8000);
        while (true)
        {
            try
            {
                if (Settings.Now.LookForUpdates && !Playing && Updates.Due(Settings.Now.LookedForUpdates, DateTime.UtcNow) && await Look()
                    && Found is { } r && r.Version != Settings.Now.SkippedUpdate) await Offer(r);
            }
            catch (Exception e) { Log.Write("update", e.ToString()); }
            await Task.Delay(TimeSpan.FromMinutes(15));
        }
    }
    /// <summary>Waits for a quiet window: not over the introduction, Big Picture, a game or another pop-up.</summary>
    private static async Task Offer(Release r)
    {
        while (!MainWindow.Now.Quiet || Playing) await Task.Delay(2000);
        if (Settings.Now.LookForUpdates && Found == r && r.Version != Settings.Now.SkippedUpdate) MainWindow.Now.Show(new UpdateOffer(r));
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
    public bool Crashes = Settings.Now.CrashReports == true, Problems = Settings.Now.ReportProblems, Names = Settings.Now.ReportNames, Number = Settings.Now.ReportNumbered;
    public bool None => !Crashes && !Problems && !Names && !Number;
    /// <summary>What holds whatever is chosen. The same words stand in CrashReportViews.swift and PRIVACY.md.</summary>
    private static (string Icon, string Title, string Text)[] Facts =>
    [
        ("lock.fill", L("Nie dabei", "Never included"), L("Dein Name, dein Steam-Konto, Passwörter, Ordner, Dateien, Bilder und andere Aktivitäten auf dem PC.", "Your name, your Steam account, passwords, folders, files, pictures and other activity on your PC.")),
        ("globe", L("Wo es liegt", "Where it’s stored"), L("Auf Servern von Sentry in der EU, höchstens 90 Tage. Medium selbst hat keinen Server.", "On Sentry’s servers in the EU, for 90 days at most. Medium itself has no server.")),
        ("person", L("Wer es sieht", "Who sees it"), L("Der Entwickler von Medium. Beim Senden sieht Sentry technisch bedingt die IP-Adresse. Sie ist nicht Teil des Berichts.", "Medium’s developer. For technical reasons, Sentry sees your IP address while sending. It is not part of the report.")),
        ("arrow.counterclockwise", L("Du kannst es ändern", "You can change it"), L("Jederzeit unter Einstellungen → Datenschutz. Nach dem Ausschalten wird nichts mehr gesendet.", "At any time under Settings → Privacy. Once switched off, nothing more is sent.")),
    ];
    public const double Width = 980;
    public static string Name => L("Darf Medium Daten an Sentry senden?", "May Medium send data to Sentry?");
    public static string Sentry => L("Medium kann Berichte über Fehler an Sentry senden. Sentry ist ein eigenständiges Unternehmen, das sie für den Entwickler von Medium speichert. Sie dienen nur dazu, Probleme zu finden und zu beheben. Ohne deine Einwilligung wird nichts gesendet.", "Medium can send reports about errors to Sentry, a separate company that stores them for Medium’s developer. They are used only to find and fix problems. Nothing is sent without your consent.");
    /// <summary>The whole pop-up: what Sentry is, the choice, and what becomes of it.</summary>
    public Control Page(Action<bool?>? answer = null)
    {
        var title = Kit.Title(Name, 32); title.TextWrapping = TextWrapping.Wrap; title.TextAlignment = TextAlignment.Center; title.Margin = new(0, 20, 0, 0);
        var words = Kit.T(Sentry, 15, FontWeight.Normal, 0.75, true); words.TextAlignment = TextAlignment.Center; words.MaxWidth = 800; words.Margin = new(0, 8, 0, 30);
        var page = Kit.Col(0, new LinkPicture(92, true) { HorizontalAlignment = HorizontalAlignment.Center, Margin = new(0, 8, 0, 0) }, title, words);
        if (answer is null) { page.Children.Add(Choice()); return page; }
        // Yes and no look the same: nobody is to be led to a yes. White comes only with a choice of one's own.
        Tap Soft(string name, bool? all) { var b = Kit.Button(name, null, Look.Soft, () => answer(all), 14); b.Height = 40; return b; }
        Tap no = Soft(L("Nicht erlauben", "Don’t Allow"), false), all = Soft(L("Alles erlauben", "Allow All"), true);
        var some = Kit.Button(L("Auswahl erlauben", "Allow Selection"), null, Look.White, () => answer(null), 13.5); some.Height = 40;
        void Paint() { all.IsVisible = None; some.IsVisible = !None; }
        page.Children.Add(Choice(Paint, false)); Paint();
        // The pop-up keeps a last row like this in sight.
        var row = Kit.Row(10, no, all, some); row.HorizontalAlignment = HorizontalAlignment.Right;
        var policy = Policy; policy.Height = 40; page.Children.Add(new Grid { Children = { policy, row }, Margin = new(0, 14, 0, 0) });
        return page;
    }
    /// <summary>The choice on the left, what holds for all of it on the right.</summary>
    private static Tap Policy { get { var b = Kit.Button(L("Datenschutz bei Sentry", "Sentry’s Privacy Policy"), null, Look.Soft, () => Opener.Open("https://sentry.io/privacy/"), 14); b.HorizontalAlignment = HorizontalAlignment.Left; return b; } }
    public Control Choice(Action? changed = null, bool policy = true)
    {
        var both = new Grid { ColumnDefinitions = new("*,48,320") };
        var rows = Rows(changed); rows.Spacing = 16; rows.Children.Insert(0, Kit.T(L("Was darf Medium schicken?", "What may Medium send?"), 17, FontWeight.SemiBold));
        // Among the content: a button of the pop-up itself would close it without an answer.
        if (policy) rows.Children.Add(Policy.Margin(0, 6, 0, 0));
        both.Children.Add(rows);
        var facts = Kit.Col(20, [.. Facts.Select(f => (Control)Kit.Col(5, Kit.Row(9, new Icon(f.Icon, 18), Kit.T(f.Title, 15, FontWeight.SemiBold)), Kit.T(f.Text, 13, FontWeight.Normal, 0.66, true)))]);
        Grid.SetColumn(facts, 2); both.Children.Add(facts);
        return both;
    }
    public static string Summary
    {
        get
        {
            var s = Settings.Now; var all = new List<string>();
            if (s.CrashReports == true) all.Add(L("Abstürze von Medium", "Crashes of Medium"));
            if (s.ReportProblems) all.Add(L("Wenn etwas nicht klappt", "When something doesn’t work"));
            if (s.ReportNames) all.Add(L("Um welches Spiel es geht", "Which game it’s about"));
            if (s.ReportNumbered) all.Add(L("Zufällige Nummer", "Random number"));
            return all.Count == 0 ? L("Aus. Medium schickt nichts.", "Off. Medium sends nothing.") : string.Join(", ", all);
        }
    }
    public StackPanel Rows(Action? changed = null) => Kit.Col(10,
        Kit.Line(L("Abstürze von Medium", "Crashes of Medium"), L("Welcher Fehler es war und wo im Programm, Mediums letzte Schritte und Einstellungen, die Versionen von Medium und Windows, Grafikchip mit Treiber, Prozessor, Arbeitsspeicher und freier Speicherplatz.", "Which error it was and where in the program, Medium’s last steps and settings, the versions of Medium and Windows, graphics chip and driver, processor, memory and free storage."), Kit.Switch(Crashes, on => { Crashes = on; changed?.Invoke(); })),
        Kit.Line(L("Wenn etwas nicht klappt", "When something doesn’t work"), L("Ein Spiel startet nicht oder endet sofort, eine Aktualisierung scheitert: dasselbe wie oben, dazu Fehlercode, Fehlermeldung und der Shop des Spiels.", "A game won’t start or ends at once, an update fails: the same as above, plus error code, error message and the game’s store."), Kit.Switch(Problems, on => { Problems = on; changed?.Invoke(); })),
        Kit.Line(L("Um welches Spiel es geht", "Which game it’s about"), L("Sein Name und seine Steam-Nummer, zusätzlich zum Punkt darüber. Nur bei Spielen von Steam.", "Its name and Steam number, with the one above. Only for Steam games."), Kit.Switch(Names, on => { Names = on; changed?.Invoke(); })),
        Kit.Line(L("Zufällige Nummer", "Random number"), L("Zeigt, welche Berichte vom selben Medium stammen. Sie wird gewürfelt, sagt nichts über dich und lässt sich jederzeit neu erzeugen.", "Shows which reports come from the same Medium. It is made at random, says nothing about you and can be renewed at any time."), Kit.Switch(Number, on => { Number = on; changed?.Invoke(); })));
    public ReportChoice All() { Crashes = Problems = Names = Number = true; return this; }
    public void Save(bool answered = true)
    {
        var s = Settings.Now; s.CrashReports = Crashes; s.ReportProblems = Problems; s.ReportNames = Names; s.ReportNumbered = Number;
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
public sealed class ReportSettings(ReportChoice c, Action done) : Dialog(null, c.Page(), ReportChoice.Width, (L("Sichern", "Save"), () => { c.Save(); done(); }), (L("Abbrechen", "Cancel"), null));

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
        var rows = Kit.Col(9, [.. d.Lines().Select(l =>
        {
            var g = new Grid { ColumnDefinitions = new("170,*") };
            var text = Kit.T(l.Text, 13, FontWeight.Normal, 0.95, true); Grid.SetColumn(text, 1);
            g.Children.Add(Kit.T(l.Name, 13, FontWeight.Normal, 0.62, true).With(n => n.VerticalAlignment = VerticalAlignment.Top)); g.Children.Add(text);
            return (Control)g;
        })]);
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

/// <summary>The user says what is wrong. Goes out with the press, whatever else is switched off.</summary>
public sealed class ProblemDialog : Dialog
{
    private sealed class Said { public string Topic = "start"; public TextBox Words = Kit.Field(L("Was ist passiert? (freiwillig)", "What happened? (optional)"), 14); }
    public ProblemDialog(Game? game) : this(game, new()) { }
    private ProblemDialog(Game? game, Said s) : base(L("Problem melden", "Report a problem"), Inner(game, s), 540,
        (L("Bericht senden", "Send Report"), () => { Reports.ByHand(s.Topic, s.Words.Text ?? "", game); MainWindow.Now.Say(L("Danke", "Thanks"), L("Dein Bericht ist unterwegs.", "Your report is on its way.")); }), (L("Abbrechen", "Cancel"), null)) { }
    private static Control Inner(Game? game, Said s)
    {
        s.Words.MaxLength = 1000;
        return Kit.Col(16, Kit.Choice<string>([("start", L("Startet nicht", "Won’t start")), ("stutter", L("Ruckelt", "Stutters")), ("picture", L("Bild", "Picture")), ("sound", L("Ton", "Sound")), ("controls", L("Steuerung", "Controls")), ("other", L("Anderes", "Other"))], s.Topic, t => s.Topic = t),
            new Border { Background = Kit.White(0.08), CornerRadius = new(10), Padding = new(14, 6), Child = s.Words },
            Kit.T(game is { Store: Store.Steam } ? L("Mit dabei: der Name des Spiels, Mediums Version, letzte Schritte und Einstellungen, Windows, Grafikchip mit Treiber, Prozessor, Arbeitsspeicher und freier Speicherplatz. Schreib keine Namen oder Passwörter dazu.", "Included: the game’s name, Medium’s version, last steps and settings, Windows, graphics chip and driver, processor, memory and free storage. Don’t add names or passwords.")
                : L("Mit dabei: Mediums Version, letzte Schritte und Einstellungen, Windows, Grafikchip mit Treiber, Prozessor, Arbeitsspeicher und freier Speicherplatz. Schreib keine Namen oder Passwörter dazu.", "Included: Medium’s version, last steps and settings, Windows, graphics chip and driver, processor, memory and free storage. Don’t add names or passwords."), 13.5, FontWeight.Normal, 0.62, true));
    }
}

/// <summary>A new version is there.</summary>
public sealed class UpdateOffer(Release r) : Dialog(L($"Medium {r.Version} ist da", $"Medium {r.Version} is here"),
    Kit.Col(12, r.Notes == "" ? null : Kit.T(r.Notes, 14, FontWeight.Normal, 0.85, true), Kit.T(Text.Size(r.Size), 12.5, FontWeight.Medium, 0.6)),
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
