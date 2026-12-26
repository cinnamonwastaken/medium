using System.Text.RegularExpressions;
using Sentry;

namespace Medium;

/// <summary>
/// Reports about crashes and errors of Medium itself, sent to Sentry (stored in the EU). Off until the user says yes.
/// The same rules stand in launcher/Sources/Medium/Services/CrashReports.swift and android's Reports.kt: change all three together.
/// </summary>
public static partial class Reports
{
    // Not a secret: it only lets somebody send reports, not read them.
    private const string Address = "https://8fef1bf67ba4f1342ee125df2524dee6@o4512669631578112.ingest.de.sentry.io/4512669642457168";
    private static IDisposable? running;
    private static readonly Lock gate = new();

    /// <summary>At the start, and whenever the switch turns.</summary>
    public static void Follow(bool? wanted)
    {
        var address = Address; var place = "production";
#if DEBUG
        // Development and pictures send nothing, unless somebody tries the way itself.
        if (Environment.GetEnvironmentVariable("MEDIUM_REPORTS") is not { Length: > 0 } other) return;
        if (other != "1") address = other; place = "development";
#else
        if (!OperatingSystem.IsWindows()) return;
#endif
        lock (gate)
        {
            if (wanted != true) { running?.Dispose(); running = null; return; }
            running ??= SentrySdk.Init(o => Set(o, address, place));
        }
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
        o.SetBeforeSend((e, _) => Strip(e));
    }

    /// <summary>An error that Medium lived through.</summary>
    public static void Tell(Exception e) { if (running is not null) SentrySdk.CaptureException(e); }

    /// <summary>Only what names the place in the code, the version and the system stays. Whatever cannot be cleaned is not sent.</summary>
    internal static SentryEvent? Strip(SentryEvent e)
    {
        try
        {
            e.User = new(); e.Request = new(); e.ServerName = null; e.TransactionName = null; e.Message = null;
            foreach (var k in e.Contexts.Keys.Where(k => k is not ("os" or "runtime")).ToArray()) e.Contexts.Remove(k);
            foreach (var k in e.Tags.Keys.ToArray()) e.UnsetTag(k);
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
    private static void Strip(SentryStackFrame f) { f.AbsolutePath = null; f.FileName = Last(f.FileName); f.Vars.Clear(); }
    private static string? Last(string? path) => path?.Split('/', '\\')[^1];

    /// <summary>A message without what could name somebody or their games: quotes, paths, links, addresses, long numbers, the names of user and PC.</summary>
    internal static string? Clean(string? text) => Clean(text, Environment.UserName, Environment.MachineName);
    internal static string? Clean(string? text, params string[] names)
    {
        if (text is null) return null;
        text = Link().Replace(text, "<link>"); text = Mail().Replace(text, "<address>");
        text = Quote().Replace(text, "<text>"); text = Folder().Replace(text, "<path>"); text = Long().Replace(text, "<number>");
        foreach (var n in names) if (n.Length > 1) text = Regex.Replace(text, $@"(?<!\w){Regex.Escape(n)}(?!\w)", "<name>", RegexOptions.IgnoreCase);
        return text.Length > 300 ? text[..300] : text;
    }
    [GeneratedRegex(@"[A-Za-z][A-Za-z0-9+.\-]*://\S+")] private static partial Regex Link();
    [GeneratedRegex(@"[^\s@]+@[^\s@]+\.[^\s@]+")] private static partial Regex Mail();
    // From the first quotation mark of a line to its last: a name may hold one itself.
    [GeneratedRegex(@"(?<!\w)['""„“”‘‚«»`].*['""“”’‘»«`](?!\w)")] private static partial Regex Quote();
    // Names hold spaces, so nobody knows where a path ends: the rest of the line goes.
    [GeneratedRegex(@"(?<!\w)([A-Za-z]:[\\/]|\\\\|~?/(?=\S)).*")] private static partial Regex Folder();
    [GeneratedRegex(@"(?<![0-9A-Fa-fxX])\d{5,}")] private static partial Regex Long();
}
