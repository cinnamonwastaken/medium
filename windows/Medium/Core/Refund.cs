namespace Medium;

/// <summary>Steam's usual rule: back within 14 days of buying and under two hours of play. Medium does not know when a game was
/// bought; it counts from the day it first saw it in the account. The same rules stand in launcher/Sources/Medium/Model/Refund.swift.</summary>
public static class Refund
{
    public const int Days = 14, Minutes = 120;

    /// <summary>`seen`: app number → when first seen, 0 for what was there at the first look. null: no list yet. An empty answer says nothing.</summary>
    public static Dictionary<int, long>? Note(IReadOnlyDictionary<int, long>? seen, IReadOnlyCollection<int> owned, DateTime now)
    {
        if (owned.Count == 0) return seen?.ToDictionary();
        var all = seen?.ToDictionary() ?? [];
        var stamp = seen is null ? 0 : new DateTimeOffset(now).ToUnixTimeSeconds();
        foreach (var id in owned) all.TryAdd(id, stamp);
        return all;
    }

    public sealed record Clock(DateTime Until, int Left, bool Urgent);
    /// <summary>null once either limit is reached, and for what was old at the first look.</summary>
    public static Clock? Of(long? seen, int played, DateTime now)
    {
        if (seen is not > 0 || played >= Minutes) return null;
        var until = DateTimeOffset.FromUnixTimeSeconds(seen.Value).LocalDateTime.AddDays(Days);
        if (now >= until) return null;
        var left = Minutes - Math.Max(played, 0);
        return new(until, left, left < 30 || until - now < TimeSpan.FromDays(2));
    }
    public static string Page(int app) => $"https://help.steampowered.com/wizard/HelpWithGame/?appid={app}";
}

/// <summary>When each game was first seen in the account, and which warnings were given. Kept beside the other files.</summary>
public sealed class RefundClock(string file)
{
    public sealed class Kept { public string Account { get; set; } = ""; public Dictionary<int, long>? Seen { get; set; } public List<int> Told { get; set; } = []; }
    public static RefundClock Now { get; } = new(Paths.File("firstseen.json"));
    private Kept kept = Paths.Load<Kept>(file) ?? new();

    /// <summary>A list of another account starts anew: everything in it counts as old.</summary>
    public void Saw(string account, IReadOnlyCollection<int> owned, DateTime now)
    {
        if (kept.Account != account) kept = new() { Account = account };
        var next = Refund.Note(kept.Seen, owned, now);
        if (next is null || kept.Seen is not null && next.Count == kept.Seen.Count) return;
        kept.Seen = next; Paths.Save(file, kept);
    }
    public long? Seen(int app) => kept.Seen is { } s && s.TryGetValue(app, out var at) ? at : null;
    public bool Told(int app) => kept.Told.Contains(app);
    public void Tell(int app) { if (!kept.Told.Contains(app)) { kept.Told.Add(app); Paths.Save(file, kept); } }
    public void Forget()
    {
        kept = new();
        try { File.Delete(file); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("refund", e.Message); }
    }

    /// <summary>The clock of a game the person bought and paid for: not a lent one, not a free one, not another store's.</summary>
    public Refund.Clock? For(Game g, ShopItem? item, DateTime now) =>
        g is { Store: Store.Steam, Owned: true, Shared: false, SteamId: { } id } && item is { Free: false, Price.Cents: > 0 } ? Refund.Of(Seen(id), g.Minutes, now) : null;
}
