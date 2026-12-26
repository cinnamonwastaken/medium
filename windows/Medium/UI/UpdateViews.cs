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
        busy = true;
        var view = new UpdateProgress(r);
        MainWindow.Now.Show(view);
        try { await Run(r, view); }
        catch (Exception e) { Log.Write("update", e.ToString()); view.Done(); Failed(L("Die Aktualisierung hat nicht geklappt.", "The update did not work.")); }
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

/// <summary>Asked once. Leaving without an answer is a no.</summary>
public sealed class ReportQuestion() : Dialog(L("Hilfst du mit, Abstürze zu beheben?", "Help fix crashes?"),
    Kit.Col(12, Kit.T(What, 14, FontWeight.Normal, 0.9, true),
        Kit.T(Not, 14, FontWeight.Normal, 0.62, true)),
    (L("Berichte senden", "Send Reports"), () => Answer(true)), (L("Nein, danke", "No, Thanks"), () => Answer(false)))
{
    internal static string What => L("Wenn Medium abstürzt, kann es einen Bericht schicken: wo im Programm es passiert ist, welche Version von Medium und welches System läuft.", "When Medium crashes, it can send a report: where in the program it happened, and which version of Medium and which system you use.");
    internal static string Not => L("Nicht dabei sind dein Name, deine Spiele, dein Steam-Konto oder Bilder. Die Berichte liegen bei Sentry in der EU. Ändern kannst du das jederzeit in den Einstellungen.", "Your name, your games, your Steam account and pictures are never in it. The reports are kept by Sentry in the EU. You can change this in Settings at any time.");
    internal static void Answer(bool yes) { Settings.Now.CrashReports = yes; Settings.Save(false); Reports.Follow(yes); }
    protected override void OnDetachedFromVisualTree(Avalonia.VisualTreeAttachmentEventArgs e)
    {
        base.OnDetachedFromVisualTree(e);
        // The buttons answer right after the pop-up has gone.
        Dispatcher.UIThread.Post(() => { if (Settings.Now.CrashReports is null) Answer(false); }, DispatcherPriority.Background);
    }
    /// <summary>After a quiet moment; not in the same round as the introduction.</summary>
    public static async void Come()
    {
        if (!OperatingSystem.IsWindows() || Settings.Now.CrashReports is not null || !Settings.Now.Introduced) return;
        for (var quiet = 0; quiet < 10; quiet = MainWindow.Now.Quiet && !Updater.Playing ? quiet + 1 : 0) { await Task.Delay(2000); if (Settings.Now.CrashReports is not null) return; }
        MainWindow.Now.Show(new ReportQuestion());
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
