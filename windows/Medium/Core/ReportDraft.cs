using static Medium.Text;

namespace Medium;

/// <summary>What Medium did last, from a fixed list: no names. Kept in memory, goes along with reports.</summary>
public static class Trail
{
    public enum Step { Opens, Play, GameRuns, GameEnds, DidNotStart, Installs, Updates }
    private static readonly List<(Step Step, long At)> past = [];
    public static void Add(Step s) { lock (past) { past.Add((s, Environment.TickCount64)); if (past.Count > 20) past.RemoveAt(0); } }
    public static string[] Steps { get { lock (past) return [.. past.Select(p => $"{p.Step}, {(Environment.TickCount64 - p.At) / 1000} s before")]; } }
}

/// <summary>The PC, as far as it can explain an error.</summary>
public static class Pc
{
    private static readonly Lazy<Dictionary<string, string>> still = new(() => Read(new WindowsRegistry()));
    /// <summary>`discord`: the question that said so was answered, or everything was on show. Sentry sends its notice to Discord only for those. Free space is looked up anew: it may be the very reason.</summary>
    public static Dictionary<string, string> Tags => new(still.Value) { ["free"] = Free(Space), ["discord"] = "yes" };
    /// <summary>How things stand right now: with what did not work, not with crashes.</summary>
    public static Dictionary<string, string> Moment
    {
        get
        {
            var t = new Dictionary<string, string> { ["used"] = $"{Environment.WorkingSet >> 20} MB", ["after"] = $"{Environment.TickCount64 / 1000 - opened} s", ["screens"] = Screens };
            if (OperatingSystem.IsWindows()) t["power"] = Power();
            return t;
        }
    }
    private static readonly long opened = Environment.TickCount64 / 1000;
    /// <summary>Set by the window, which knows them.</summary>
    public static string Screens { get; set; } = "?";
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)] private struct PowerNow { public byte Line, Flag, Percent, Saver; public int Life, Full; }
    [System.Runtime.InteropServices.DllImport("kernel32.dll")] private static extern bool GetSystemPowerStatus(out PowerNow p);
    private static string Power() => GetSystemPowerStatus(out var p) ? p.Saver == 1 ? "saving" : p.Line == 0 ? "battery" : "plug" : "?";
    public static Dictionary<string, string> Read(IRegistry r)
    {
        const string cards = @"SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}";
        var t = new Dictionary<string, string>();
        // Only real chips: Windows' own stand-ins and virtual screens have no vendor's number.
        var chips = r.Keys("HKLM", cards).Where(k => k.Length == 4 && k.All(char.IsAsciiDigit))
            .Select(k => (Name: r.Text("HKLM", $@"{cards}\{k}", "DriverDesc"), Driver: r.Text("HKLM", $@"{cards}\{k}", "DriverVersion"), Id: r.Text("HKLM", $@"{cards}\{k}", "MatchingDeviceId")))
            .Where(c => c.Name is { Length: > 0 } && c.Id?.StartsWith("pci", StringComparison.OrdinalIgnoreCase) == true).Distinct().Take(2).ToList();
        if (chips.Count > 0) { t["gpu"] = string.Join(" + ", chips.Select(c => c.Name)); t["driver"] = string.Join(" + ", chips.Select(c => c.Driver ?? "?")); }
        if (r.Text("HKLM", @"HARDWARE\DESCRIPTION\System\CentralProcessor\0", "ProcessorNameString")?.Trim() is { Length: > 0 } cpu) t["cpu"] = cpu;
        t["ram"] = $"{Math.Round(GC.GetGCMemoryInfo().TotalAvailableMemoryBytes / (double)(1 << 30))} GB";
        return t;
    }
    private static long Space { get { try { return new DriveInfo(Path.GetPathRoot(Paths.Home)!).AvailableFreeSpace; } catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException) { return 0; } } }
    /// <summary>In steps: the exact number would single a PC out, and nobody needs it.</summary>
    public static string Free(long bytes) => (bytes / 1_000_000_000) switch { < 5 => "under 5 GB", < 20 => "5 to 20 GB", < 100 => "20 to 100 GB", _ => "over 100 GB" };
    /// <summary>How Medium is set: fixed names, no words of the user's.</summary>
    public static string[] Settings
    {
        get
        {
            var s = global::Medium.Settings.Now; string On(bool b) => b ? "on" : "off";
            return [$"performance {On(s.Favor)}", $"power plan {On(s.FastPlan)}", $"steam {s.SteamHead}", $"motion {On(s.Motion)}", $"installed {On(Setup.Here)}", $"software drawing {On(Environment.GetEnvironmentVariable("MEDIUM_SOFTWARE")?.Trim() == "1")}"];
        }
    }
}

/// <summary>What is kept on this PC about a crash of Medium until the next start.</summary>
public sealed record CrashNote(string Kind, string Text, string[] Places, string Version, DateTime At);

/// <summary>A report that is put together, but not sent: the user sees it and decides.</summary>
public sealed record Draft(string What, Game? Game, Dictionary<string, string> Tags, Dictionary<string, object> More, string[] Group)
{
    public const string Crash = "Medium crashed";
    /// <summary>Only for the example: the number a report would carry. "" = none.</summary>
    public string? Number { get; init; }
    /// <summary>What happened, in the user's language.</summary>
    public string Title => What switch
    {
        Crash => L("Medium ist beim letzten Mal abgestürzt.", "Medium crashed last time."),
        _ when What.Contains("update", StringComparison.OrdinalIgnoreCase) => L("Die Aktualisierung hat nicht geklappt.", "The update did not work."),
        "Medium could not be installed" => L("Medium ließ sich nicht installieren.", "Medium could not be installed."),
        "A game ended right away" when Game is not null => L($"„{Game.Name}“ hat sich gleich wieder beendet.", $"“{Game.Name}” closed again right away."),
        _ when Game is not null => L($"„{Game.Name}“ ist nicht gestartet.", $"“{Game.Name}” did not start."),
        _ => L("Etwas hat nicht geklappt.", "Something did not work."),
    };
    /// <summary>With what every report on the spot holds.</summary>
    public Draft Full()
    {
        var t = new Dictionary<string, string>(Tags); foreach (var (k, v) in What == Crash ? Pc.Tags : Pc.Tags.Concat(Pc.Moment)) t.TryAdd(k, v);
        var m = new Dictionary<string, object>(More); m.TryAdd("settings", Pc.Settings); m.TryAdd("steps", Trail.Steps);
        return this with { Tags = t, More = m };
    }
    /// <summary>Everything that would leave, line by line.</summary>
    public IEnumerable<(string Name, string Text)> Lines()
    {
        yield return (L("Was", "What"), What);
        (string, string)[] names = [("error", L("Meldung", "Message")), ("times", L("Zeiten", "Times")), ("places", L("Stelle im Programm", "Place in the program")), ("code", L("Fehlercode", "Error code")), ("app", L("Spiel", "Game")), ("steam", L("Steam-Nummer", "Steam number")), ("store", L("Shop", "Store")),
            ("steps", L("Letzte Schritte", "Last steps")), ("gpu", L("Grafikchip", "Graphics chip")), ("driver", L("Grafiktreiber", "Graphics driver")), ("cpu", L("Prozessor", "Processor")), ("ram", L("Arbeitsspeicher", "Memory")), ("free", L("Freier Speicherplatz", "Free storage")), ("used", L("Mediums Speicher", "Medium’s memory")), ("after", L("Medium offen seit", "Medium open for")), ("screens", L("Bildschirme", "Displays")), ("power", L("Strom", "Power")), ("settings", L("Einstellungen", "Settings")), ("discord", L("Nachricht bei Discord", "Notice at Discord"))];
        foreach (var (key, name) in names)
            if (Tags.TryGetValue(key, out var v)) yield return (name, v);
            else if (More.TryGetValue(key, out var o) && o is string[] { Length: > 0 } all) yield return (name, string.Join("\n", all));
            else if (o is string { Length: > 0 } one) yield return (name, one);
        yield return (L("Versionen", "Versions"), $"Medium {(More.TryGetValue("version", out var old) ? old : Updates.Current)}, {System.Runtime.InteropServices.RuntimeInformation.OSDescription}, {System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription}");
        if ((Number ?? (Settings.Now is { ReportNumbered: true } s ? s.ReportNumber : "")) is { Length: > 0 } n) yield return (L("Zufällige Nummer", "Random number"), n);
    }
}

/// <summary>Something went wrong and no yes covers it: the user is asked, once things are quiet.</summary>
public static class Trouble
{
    private static readonly Lock gate = new();
    private static Draft? pending;
    private static DateTime since;
    public static void Offer(Draft d)
    {
        var s = Settings.Now;
        if (!s.AskAfterTrouble || !OperatingSystem.IsWindows()) return;
        lock (gate)
        {
            if (pending is not null) return;
            foreach (var old in s.TroubleAsked.Where(p => DateTime.Now - p.Value > TimeSpan.FromDays(1)).Select(p => p.Key).ToList()) s.TroubleAsked.Remove(old);
            if (!s.TroubleAsked.TryAdd($"{d.What} {d.Game?.Id}", DateTime.Now)) return;
            pending = d.Full(); since = DateTime.Now;
        }
        Settings.Save(false);
    }
    /// <summary>Half an hour later nobody knows any more what it was about.</summary>
    public static Draft? Take() { lock (gate) { var d = pending; pending = null; return DateTime.Now - since > TimeSpan.FromMinutes(30) ? null : d; } }
    public static bool Waits { get { lock (gate) return pending is not null; } }
}
