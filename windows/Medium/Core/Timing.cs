using System.Text.Json;
using Sentry;

namespace Medium;

/// <summary>
/// How long things take, sent only with a yes to it: opening Medium, starting a game, pages that came slowly. Words from here only, never which game
/// or what stands on a page. The same names in launcher/Sources/Medium/Services/Timing.swift and android's Timing.kt.
/// </summary>
public static class Timing
{
    internal static readonly Dictionary<string, string> Kinds = new() { ["Open Medium"] = "app.open", ["Start a game"] = "game.start", ["Open a page"] = "page.open" };
    internal static readonly string[] Steps = ["Prepare", "Store", "Home", "Library", "Shop", "Wishlist", "Friends", "Settings", "Game", "Search"];

    private static bool opened;
    /// <summary>Home stands behind the opening. Counted from the moment Windows started the program.</summary>
    public static async void HomeStands()
    {
        if (opened) return;
        opened = true;
        var now = DateTimeOffset.Now; DateTimeOffset began;
        try { using var me = System.Diagnostics.Process.GetCurrentProcess(); began = me.StartTime; } catch (Exception) { return; }
        if (now - began > TimeSpan.FromMinutes(1)) return;
        await Task.Delay(4000);   // sending has time until the opening is over
        Send("Open Medium", began, now);
    }

    private static (string Id, DateTimeOffset From, DateTimeOffset? Handed)? start;
    public static void Starts(string id) => start = (id, DateTimeOffset.Now, null);
    /// <summary>The store or the program was asked; from now on Medium waits.</summary>
    public static void HandedOver(string id) { if (start is { } s && s.Id == id) start = s with { Handed = DateTimeOffset.Now }; }
    public static void Runs(string id, bool ok = true)
    {
        if (start is not { } s || s.Id != id) return;
        start = null; var now = DateTimeOffset.Now;
        Send("Start a game", s.From, now, ok, s.Handed is { } h ? [("Prepare", s.From, h), ("Store", h, now)] : [("Prepare", s.From, now)]);
    }
    /// <summary>Given up by the user, or never begun: such a time says nothing.</summary>
    public static void Forget() => start = null;

    private static int sent;
    /// <summary>Called right after the change: the page is there when the window's thread has nothing left to draw.</summary>
    public static void Turned(DateTimeOffset from, Page page)
    {
        if (sent >= 20 || !Reports.Times) return;
        Avalonia.Threading.Dispatcher.UIThread.Post(() =>
        {
            var now = DateTimeOffset.Now; var took = (now - from).TotalSeconds;
            if (took is < 0.25 or > 20) return;
            sent++; Send("Open a page", from, now, true, (Word(page), from, now));
        }, Avalonia.Threading.DispatcherPriority.Background);
    }
    private static string Word(Page p) => p switch { HomePage => "Home", LibraryPage => "Library", ShopPage => "Shop", WishPage => "Wishlist", FriendsPage => "Friends", SettingsPage => "Settings", SearchPage => "Search", _ => "Game" };

    private static void Send(string what, DateTimeOffset from, DateTimeOffset to, bool ok = true, params (string Name, DateTimeOffset From, DateTimeOffset To)[] steps)
    {
        if (!Reports.Times || to <= from) return;
        try { SentrySdk.CaptureTransaction(Make(what, from, to, ok, steps)); } catch (Exception e) { Log.Write("timing", e.Message); }   // never at the cost of a game
    }
    /// <summary>Made from the finished times: Sentry's own way only knows clocks that still run.</summary>
    internal static SentryTransaction Make(string what, DateTimeOffset from, DateTimeOffset to, bool ok, params (string Name, DateTimeOffset From, DateTimeOffset To)[] steps)
    {
        static string T(DateTimeOffset t) => t.UtcDateTime.ToString("O");
        string trace = SentryId.Create().ToString(), root = SpanId.Create().ToString(), state = ok ? "ok" : "internal_error";
        var text = JsonSerializer.Serialize(new Dictionary<string, object>
        {
            ["type"] = "transaction", ["event_id"] = SentryId.Create().ToString(), ["transaction"] = what, ["start_timestamp"] = T(from), ["timestamp"] = T(to),
            ["contexts"] = new Dictionary<string, object> { ["trace"] = new Dictionary<string, object> { ["type"] = "trace", ["trace_id"] = trace, ["span_id"] = root, ["op"] = Kinds[what], ["status"] = state } },
            ["tags"] = new Dictionary<string, string> { ["kind"] = "speed" },
            ["spans"] = steps.Select(s => new Dictionary<string, object> { ["span_id"] = SpanId.Create().ToString(), ["parent_span_id"] = root, ["trace_id"] = trace, ["op"] = "step", ["description"] = s.Name, ["start_timestamp"] = T(s.From), ["timestamp"] = T(s.To) }).ToArray(),
        });
        return SentryTransaction.FromJson(JsonDocument.Parse(text).RootElement);
    }
}
