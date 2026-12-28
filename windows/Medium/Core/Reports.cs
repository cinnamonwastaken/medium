using System.Text.RegularExpressions;
using Sentry;
using static Medium.Text;

namespace Medium;

/// <summary>
/// Reports about crashes of Medium and about what did not work, sent to Sentry (stored in the EU). Each kind is off until the user says yes to it.
/// The same rules stand in launcher/Sources/Medium/Services/CrashReports.swift and android's Reports.kt: change all three together.
/// </summary>
public static partial class Reports
{
    // Not a secret: it only lets somebody send reports, not read them.
    private const string Address = "https://8fef1bf67ba4f1342ee125df2524dee6@o4512669631578112.ingest.de.sentry.io/4512669642457168";
    private static IDisposable? running;
    private static readonly Lock gate = new();

    private static (bool Crashes, bool Problems, bool Speed) kinds;
    /// <summary>Times may go out.</summary>
    internal static bool Times => running is not null && kinds.Speed;

    /// <summary>At the start, and whenever a switch turns.</summary>
    public static void Follow() => Follow((Settings.Now.CrashReports == true, Settings.Now.ReportProblems, Settings.Now.ReportSpeed));
    private static void Follow((bool Crashes, bool Problems, bool Speed) wanted)
    {
        lock (gate)
        {
            if (wanted == kinds && (running is not null) == (wanted.Crashes || wanted.Problems || wanted.Speed)) return;
            running?.Dispose(); running = null; kinds = wanted;
            if (wanted.Crashes || wanted.Problems || wanted.Speed) running = Begin();
        }
    }
    /// <summary>
    /// Which question the user answered. **Raise it whenever reports hold something new**: then everybody is asked again after the update,
    /// and nothing new goes along before that. The same number in all three editions; a test notices a change of `Tags` without it.
    /// </summary>
    public const int Words = 6;
    /// <summary>What a report from this PC looks like at the developer's. What happened is made up, everything else is real.</summary>
    public static Draft Example(bool crashes, bool problems, bool names, bool number, bool speed = false)
    {
        var all = !crashes && !problems && !speed; var tags = Pc.Tags; var more = new Dictionary<string, object> { ["steps"] = new[] { "Opens, 95 s before", "Play, 9 s before", "GameEnds, 1 s before" }, ["settings"] = Pc.Settings };
        var n = all || number ? Number ?? "3f6c1b52-8a0e-4d7b-9c41-2e5d90a7f418" : "";
        if (all || speed) more["times"] = new[] { "Open Medium, 1.9 s", "Start a game, 11.2 s (Prepare 0.3 s, Store 10.9 s)", "Open a page, Shop, 0.4 s" };
        if (!all && !problems && !crashes)
        {
            foreach (var k in tags.Keys.Except(["cpu", "ram", "gpu"]).ToArray()) tags.Remove(k);
            more.Remove("steps"); more.Remove("settings"); return new("Start a game", null, tags, more, []) { Number = n };
        }
        if (!all && !problems) { more["error"] = "System.InvalidOperationException: Sequence contains no elements"; more["places"] = new[] { "Medium.CoverFlow.Move()", "Medium.HomePage.Draw()" }; return new(Draft.Crash, null, tags, more, []) { Number = n }; }
        foreach (var (k, v) in Pc.Moment) tags[k] = v;
        tags["code"] = "0xC0000005"; tags["store"] = "Steam"; more["error"] = "The specified module could not be found.";
        if (all || names) { tags["app"] = L("Name des Spiels", "The game’s name"); tags["steam"] = "123456"; }
        return new("A game ended right away", null, tags, more, []) { Number = n };
    }
    /// <summary>After a choice. `answered`: false when the question was left without an answer: then the new parts stay out.</summary>
    public static void Chosen(bool answered)
    {
        var s = Settings.Now; s.ReportWords = Words;
        s.ReportMore = answered && (s.CrashReports == true || s.ReportProblems || s.ReportSpeed);
        // Rolled only after a yes, made of nothing, gone with a no.
        if (!s.ReportNumbered) s.ReportNumber = ""; else if (s.ReportNumber == "") s.ReportNumber = Roll();
        Settings.Save(false); Follow();
    }
    public static string Roll() => Guid.NewGuid().ToString();
    private static string? Number => Settings.Now is { ReportNumbered: true, ReportNumber: { Length: > 0 } n } ? n : null;

    private static IDisposable? Begin()
    {
        var address = Address; var place = "production";
#if DEBUG
        // Development and pictures send nothing, unless somebody tries the way itself.
        if (Environment.GetEnvironmentVariable("MEDIUM_REPORTS") is not { Length: > 0 } other) return null;
        if (other != "1") address = other; place = "development";
#else
        if (!OperatingSystem.IsWindows()) return null;
#endif
        var all = kinds.Crashes;
        return SentrySdk.Init(o => { Set(o, address, place); if (!all) o.DisableAppDomainUnhandledExceptionCapture(); });
    }

    internal static void Set(SentryOptions o, string address, string place)
    {
        o.Dsn = address; o.Environment = place; o.Release = "medium-windows@" + Updates.Current;
        o.IsGlobalModeEnabled = true;
        o.SendDefaultPii = false; o.MaxBreadcrumbs = 0; o.AutoSessionTracking = false; o.SendClientReports = false; o.CaptureFailedRequests = false; o.TracesSampleRate = null;
        o.ReportAssembliesMode = ReportAssembliesMode.None;
        // Tasks nobody waited for: nearly always a lost connection.
        o.DisableUnobservedTaskExceptionCapture();
        o.AddExceptionFilterForType<OperationCanceledException>(); o.AddExceptionFilterForType<HttpRequestException>(); o.AddExceptionFilterForType<TimeoutException>();
        // Only what `Timing` made itself: it goes past this switch, and nothing is measured by Sentry.
        o.SetBeforeSendTransaction((t, _) => Strip(t, Settings.Now is { ReportSpeed: true, ReportWords: >= Words } ? Pc.Tags : null, Number));
        o.SetBeforeSend((e, _) => Strip(e) is { } clean ? Add(clean, Number, Settings.Now is { ReportMore: true, ReportWords: >= Words }) : null);
    }

    /// <summary>An error that Medium lived through.</summary>
    public static void Tell(Exception e) { if (running is not null && kinds.Crashes) SentrySdk.CaptureException(e); }

    /// <summary>Something did not work. Words from here only: what a program is called goes along with a yes of its own.</summary>
    public static void Problem(string what, Game? game = null, string? error = null, int? code = null)
    {
        bool sends; lock (gate) sends = running is not null && kinds.Problems;
        string[] group = [what, code?.ToString() ?? "", error is null ? "" : Pattern(Clean(error)!)];
        var more = new Dictionary<string, object>(); if (error is not null) more["error"] = Clean(error) ?? "";
        if (sends) Send(what, SentryLevel.Error, About(game, Settings.Now.ReportNames, code), more, group);
        else Trouble.Offer(new(what, game, About(game, true, code), more, group));
    }

    /// <summary>The user has read it and pressed Send: it goes out also when everything else is off.</summary>
    internal static void Offered(Draft d) => Once(() => Send(d.What, d.What == Draft.Crash ? SentryLevel.Fatal : SentryLevel.Error, d.Tags, d.More, d.Group));
    private static void Once(Action send) => Task.Run(() =>
    {
        lock (gate)
        {
            var only = running is null ? Begin() : null;
            if (running is null && only is null) return;
            send();
            if (only is not null) { SentrySdk.Flush(TimeSpan.FromSeconds(8)); only.Dispose(); }
        }
    });

    /// <summary>Medium is about to end by an error, and no yes covers it: the kind of error and the places in the code are kept on this PC for a question at the next start.</summary>
    public static void Keep(Exception e)
    {
        try
        {
            if (kinds.Crashes && running is not null) return;
            Paths.Save(CrashFile, new CrashNote(e.GetType().FullName ?? "", Clean(e.Message) ?? "", [.. Places(e).Take(25)], Updates.Current, DateTime.Now));
        }
        catch (Exception) { }   // it ends anyway
    }
    internal static IEnumerable<string> Places(Exception e) => (e.StackTrace ?? "").Split('\n').Select(l => l.Trim()).Where(l => l.StartsWith("at ")).Select(l => Regex.Replace(l[3..], @" in .*$", ""));
    private static string CrashFile => Paths.File("crash.json");
    internal static Draft? LastCrash()
    {
        if (!File.Exists(CrashFile)) return null;
        var c = Paths.Load<CrashNote>(CrashFile);
        try { File.Delete(CrashFile); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
        if (c is null || DateTime.Now - c.At > TimeSpan.FromDays(7)) return null;
        return new(Draft.Crash, null, new() { ["kind"] = "crash" }, new() { ["error"] = $"{c.Kind}: {c.Text}", ["places"] = c.Places, ["version"] = c.Version }, ["crash", c.Kind, c.Places.FirstOrDefault() ?? ""]);
    }

    /// <summary>An idea or praise is no problem: the words, the version and the system go along, nothing about the PC and nothing that ties it to other reports.</summary>
    internal static bool Opinion(string? topic) => topic is "idea" or "good";
    /// <summary>What the user sends by hand goes out also when everything else is off. The pop-up says that the game's name is in it.</summary>
    public static void ByHand(string topic, string words, Game? game)
    {
        var opinion = Opinion(topic);
        var tags = opinion ? [] : About(game, true, null); tags["kind"] = "byhand"; tags["about"] = topic; tags["discord"] = "yes";
        var more = new Dictionary<string, object>();
        if (Clean(words.Trim(), 1000, Environment.UserName, Environment.MachineName) is { Length: > 0 } said) more["words"] = said;
        if (!opinion) { foreach (var (k, v) in Pc.Tags.Concat(Pc.Moment)) tags[k] = v; more["settings"] = Pc.Settings; more["steps"] = Trail.Steps; }
        // One entry per report: in a common one, only the first person's words would ever be seen.
        Once(() => Send(Heading(topic, tags.GetValueOrDefault("app"), more.GetValueOrDefault("words") as string), opinion ? SentryLevel.Info : SentryLevel.Warning, tags, more, ["byhand", Guid.NewGuid().ToString()]));
    }
    /// <summary>What Sentry shows as the title: what it is about, the game, and the words. Long ones follow in full below. The same on the Mac (`Reports.heading`).</summary>
    internal static string Heading(string topic, string? game, string? words)
    {
        var about = topic switch { "idea" => "Idea", "good" => "Likes something", "look" => "Looks wrong", "engine" => "Engine", "stuck" => "Hangs or crashes", "start" => "Doesn't start", "stutter" => "Stutters", "picture" => "Picture", "sound" => "Sound", "controls" => "Controls", _ => "" };
        var name = string.Join(", ", new[] { about, game ?? "" }.Where(s => s != ""));
        var said = Regex.Replace(words ?? "", @"\s+", " ").Trim();
        var line = (name == "" ? "Report: " : $"Report ({name}): ") + (said == "" ? "nothing written" : said.Length > 90 ? said[..90].TrimEnd() + "…" : said);
        return said.Length > 90 ? line + "\n\n" + words!.Trim() : line;
    }

    private static void Send(string what, SentryLevel level, Dictionary<string, string> tags, Dictionary<string, object>? more, string[] group)
    {
        var e = new SentryEvent { Message = what, Level = level };
        foreach (var (k, v) in tags) e.SetTag(k, v);
        if (more is { Count: > 0 }) e.Contexts["medium"] = more;
        e.SetFingerprint(group);
        SentrySdk.CaptureEvent(e);
    }
    /// <summary>Only games of Steam are named: own programs can be called anything.</summary>
    internal static Dictionary<string, string> About(Game? g, bool named, int? code)
    {
        var t = new Dictionary<string, string> { ["kind"] = "problem" };
        if (g is not null) t["store"] = g.Store.ToString();
        if (code is { } c) t["code"] = c < 0 ? $"0x{c:X8}" : $"{c}";
        if (named && g is { Store: Store.Steam, SteamId: { } id }) { t["app"] = g.Name.Replace('/', ' '); t["steam"] = $"{id}"; }
        return t;
    }
    /// <summary>The same trouble with other numbers is the same trouble.</summary>
    private static string Pattern(string s) => Regex.Replace(s, @"(0x)?[0-9A-Fa-f]*\d[0-9A-Fa-f]*", "#");
    internal static readonly string[] Tags = ["kind", "store", "code", "app", "steam", "about", "gpu", "driver", "cpu", "ram", "free", "used", "after", "screens", "power", "discord"];

    /// <summary>Only what names the place in the code, the version and the system stays. Whatever cannot be cleaned is not sent.</summary>
    internal static SentryEvent? Strip(SentryEvent e)
    {
        try
        {
            e.User = new(); e.Request = new(); e.ServerName = null; e.TransactionName = null;
            // Medium's own reports say what they are; every other text goes.
            var own = e.Tags.ContainsKey("kind"); if (!own) e.Message = null;
            foreach (var k in e.Contexts.Keys.Where(k => k is not ("os" or "runtime") && !(own && k == "medium")).ToArray()) e.Contexts.Remove(k);
            foreach (var (k, v) in e.Tags.ToArray())
                if (!Tags.Contains(k)) e.UnsetTag(k); else e.SetTag(k, k == "steam" ? new string([.. v.Where(char.IsAsciiDigit).Take(8)]) : Clean(v) ?? "");
            if (own && e.Tags.TryGetValue("kind", out var kind) && kind == "byhand") e.SentryThreads = null;   // where Medium stood says nothing here and hides the words
            foreach (var x in e.SentryExceptions ?? [])
            {
                x.Value = Clean(x.Value);
                x.Mechanism?.Data.Clear();
                foreach (var f in x.Stacktrace?.Frames ?? []) Strip(f);
            }
            foreach (var f in (e.SentryThreads ?? []).SelectMany(t => t.Stacktrace?.Frames ?? [])) Strip(f);
            foreach (var i in e.DebugImages ?? []) { i.CodeFile = Last(i.CodeFile); i.DebugFile = Last(i.DebugFile); }
            return e;
        }
        catch (Exception) { return null; }
    }
    /// <summary>How long something took: what it was, on which kind of PC, and nothing that happened meanwhile. Without `pc` it was not allowed.</summary>
    internal static SentryTransaction? Strip(SentryTransaction t, IDictionary<string, string>? pc, string? number)
    {
        if (pc is null || !Timing.Kinds.ContainsKey(t.Name) || t.Spans.Any(s => !Timing.Steps.Contains(s.Description))) return null;
        t.User = number is null ? new() : new SentryUser { Id = number }; t.Request = new();
        foreach (var k in t.Contexts.Keys.Where(k => k is not ("os" or "runtime" or "trace")).ToArray()) t.Contexts.Remove(k);
        foreach (var k in t.Tags.Keys.Where(k => k != "kind").ToArray()) t.UnsetTag(k);
        foreach (var k in new[] { "cpu", "ram", "gpu" }) if (pc.TryGetValue(k, out var v)) t.SetTag(k, v);
        return t;
    }
    /// <summary>What goes along since 1.7.0, only with a yes to it.</summary>
    internal static SentryEvent Add(SentryEvent e, string? number, bool more)
    {
        if (e.Tags.GetValueOrDefault("kind") == "byhand" && Opinion(e.Tags.GetValueOrDefault("about"))) return e;
        if (number is not null) e.User = new SentryUser { Id = number };
        if (!more) return e;
        foreach (var (k, v) in e.Tags.GetValueOrDefault("kind") == "problem" ? Pc.Tags.Concat(Pc.Moment) : Pc.Tags) if (!e.Tags.ContainsKey(k)) e.SetTag(k, v);
        var m = e.Contexts.TryGetValue("medium", out var old) && old is Dictionary<string, object> d ? d : [];
        m.TryAdd("settings", Pc.Settings); m.TryAdd("steps", Trail.Steps);
        e.Contexts["medium"] = m;
        return e;
    }
    private static void Strip(SentryStackFrame f) { f.AbsolutePath = null; f.FileName = Last(f.FileName); f.Vars.Clear(); }
    private static string? Last(string? path) => path?.Split('/', '\\')[^1];

    /// <summary>A message without what could name somebody or their games: quotes, paths, links, addresses, long numbers, the names of user and PC.</summary>
    internal static string? Clean(string? text) => Clean(text, Environment.UserName, Environment.MachineName);
    internal static string? Clean(string? text, params string[] names) => Clean(text, 300, names);
    internal static string? Clean(string? text, int most, params string[] names)
    {
        if (text is null) return null;
        text = Link().Replace(text, "<link>"); text = Mail().Replace(text, "<address>");
        text = Quote().Replace(text, "<text>"); text = Folder().Replace(text, "<path>"); text = Long().Replace(text, "<number>");
        foreach (var n in names) if (n.Length > 1) text = Regex.Replace(text, $@"(?<!\w){Regex.Escape(n)}(?!\w)", "<name>", RegexOptions.IgnoreCase);
        return text.Length > most ? text[..most] : text;
    }
    [GeneratedRegex(@"[A-Za-z][A-Za-z0-9+.\-]*://\S+")] private static partial Regex Link();
    [GeneratedRegex(@"[^\s@]+@[^\s@]+\.[^\s@]+")] private static partial Regex Mail();
    // From the first quotation mark of a line to its last: a name may hold one itself.
    [GeneratedRegex(@"(?<!\w)['""„“”‘‚«»`].*['""“”’‘»«`](?!\w)")] private static partial Regex Quote();
    // Names hold spaces, so nobody knows where a path ends: the rest of the line goes.
    [GeneratedRegex(@"(?<!\w)([A-Za-z]:[\\/]|\\\\|~?/(?=\S)).*")] private static partial Regex Folder();
    [GeneratedRegex(@"(?<![0-9A-Fa-fxX])\d{5,}")] private static partial Regex Long();
}
