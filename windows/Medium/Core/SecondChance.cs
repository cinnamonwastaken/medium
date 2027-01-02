using System.Globalization;
using static Medium.Text;

namespace Medium;

/// <summary>Once a week one owned game that was hardly played gets another chance. The same rules stand in
/// launcher/Sources/Medium/Model/SecondChance.swift.</summary>
public static class SecondChance
{
    public sealed record State(int Week = 0, int? App = null, string Reason = "")
    {
        /// <summary>"Not this one", for this week.</summary>
        public List<int> Skipped { get; init; } = [];
    }
    /// <summary>ISO year and week, as 202701.</summary>
    public static int Week(DateTime d) => ISOWeek.GetYear(d) * 100 + ISOWeek.GetWeekOfYear(d);

    public static bool Eligible(int minutes, DateTime? lastPlayed, bool staged, bool disliked, int positive, DateTime now) =>
        minutes < 90 && (lastPlayed is not { } t || now - t > TimeSpan.FromDays(60)) && !staged && !disliked && positive >= 75;

    /// <summary>`ranked`: the eligible games, best first. This week's choice stays, unless it was sent away since (`gone`).</summary>
    public static State Choose(State state, IEnumerable<(int App, string Reason)> ranked, int week, Func<int, bool>? gone = null)
    {
        var s = state.Week == week ? state : new State(week);
        if (s.App is { } id && !s.Skipped.Contains(id) && gone?.Invoke(id) != true) return s;
        var next = ranked.Where(r => !s.Skipped.Contains(r.App) && gone?.Invoke(r.App) != true).Select(r => ((int App, string Reason)?)r).FirstOrDefault();
        return s with { App = next?.App, Reason = next?.Reason ?? "" };
    }

    /// <summary>Best taste fit first; without a fit, by the week's own luck.</summary>
    public static List<(int App, string Reason)> Rank(IEnumerable<ShopItem> items, Taste taste, int week) =>
        [.. items.Select(i => (Item: i, Fit: Picks.Score(i, taste, week)))
            .OrderByDescending(x => x.Fit is not null).ThenByDescending(x => x.Fit?.Score ?? Picks.Noise(week, x.Item.Id))
            .Select(x => (x.Item.Id, x.Fit?.Why ?? ""))];

    public static string Sentence(string reason, int positive, int minutes) => reason != "" ? reason
        : minutes < 1 ? L($"{positive} % mögen es, und du hast es noch nie gestartet.", $"{positive}% like it, and you have never started it.")
        : L($"{positive} % mögen es, und du hast {minutes} Minuten gespielt.", $"{positive}% like it, and you have played {minutes} minutes.");
}

/// <summary>This week's choice, on disk, so that it stays the same through the week.</summary>
public sealed class SecondStore(string file)
{
    public static SecondStore Now { get; } = new(Paths.File("secondchance.json"));
    public SecondChance.State State { get; private set; } = Paths.Load<SecondChance.State>(file) ?? new();
    public Dictionary<int, ShopItem> Items { get; } = [];
    public event Action? Changed;
    private void Keep(SecondChance.State s) { State = s; Paths.Save(file, s); Changed?.Invoke(); }

    private static bool Fits(Game g, int positive) => SecondChance.Eligible(g.Minutes, g.LastPlayed, Library.Now.StageOf(g) is not null, Library.Now.Mine.Unwanted.Contains(g.Id), positive, DateTime.Now);

    private bool looking;
    /// <summary>Looks for this week's game. Steam is only asked about games it has not told of yet.</summary>
    public async Task Look()
    {
        if (looking) return;
        looking = true;
        try { await Ask(); } finally { looking = false; }
    }
    private async Task Ask()
    {
        var week = SecondChance.Week(DateTime.Today);
        var games = Library.Now.Games.Where(g => g is { Store: Store.Steam, Owned: true, SteamId: not null } && Fits(g, 100)).ToDictionary(g => g.SteamId!.Value);
        var chosen = State.Week == week && State.App is { } now && games.ContainsKey(now) ? now : (int?)null;
        var ask = chosen is { } c ? [c] : games.Keys.OrderBy(i => Picks.Noise(week, i)).Where(i => State.Week != week || !State.Skipped.Contains(i)).Take(100).ToArray();
        var missing = ask.Where(a => !Items.ContainsKey(a)).ToArray();
        if (missing.Length > 0)
        {
            if (await SteamShop.Items(missing) is not { } found) return;
            foreach (var i in found) Items[i.Id] = i;
        }
        var fit = ask.Where(a => Items.TryGetValue(a, out var i) && Fits(games[a], i.Positive)).Select(a => Items[a]);
        var next = SecondChance.Choose(State, SecondChance.Rank(fit, Settings.Now.Taste, week), week, id => !games.ContainsKey(id));
        if (next != State) Keep(next); else Changed?.Invoke();
    }
    public async Task Skip()
    {
        if (State.App is not { } id) return;
        Keep(State with { App = null, Skipped = [.. State.Skipped, id] });
        await Look();
    }
    public async Task Never(Game g) { Library.Now.Unwant(g); Keep(State with { App = null }); await Look(); }
}
