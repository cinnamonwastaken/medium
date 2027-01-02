using System.Text.Json.Nodes;
using static Medium.Text;

namespace Medium;

public enum Genre { Action, Adventure, Rpg, Strategy, Simulation, Puzzle, Platformer, Shooter, Horror, Racing, Sports, Rhythm, Roguelike, Sandbox, Story, Cozy }
public enum Company { Both, Alone, Friends }
public enum Pace { Any, Short, Long }
public enum Mood { Any, Relaxed, Story, Challenge }

/// <summary>What the user likes, from the introduction. It stays on this PC; Steam is only asked for games with these words.</summary>
public sealed class Taste
{
    public string Name { get; set; } = "";
    public List<Genre> Genres { get; set; } = [];
    /// <summary>Steam's numbers for finer words.</summary>
    public List<int> Tags { get; set; } = [];
    public Company Company { get; set; }
    public Pace Pace { get; set; }
    public Mood Mood { get; set; }
    [System.Text.Json.Serialization.JsonIgnore] public bool Empty => Genres.Count == 0 && Tags.Count == 0;
}

public static class TasteWords
{
    public static string Title(this Genre g) => g switch
    {
        Genre.Action => "Action", Genre.Adventure => L("Abenteuer", "Adventure"), Genre.Rpg => L("Rollenspiele", "Role-playing"), Genre.Strategy => L("Strategie", "Strategy"),
        Genre.Simulation => L("Simulationen", "Simulation"), Genre.Puzzle => L("Rätsel", "Puzzles"), Genre.Platformer => L("Jump ’n’ Runs", "Platformers"), Genre.Shooter => L("Shooter", "Shooters"),
        Genre.Horror => "Horror", Genre.Racing => L("Rennspiele", "Racing"), Genre.Sports => L("Sportspiele", "Sports"), Genre.Rhythm => L("Musikspiele", "Music"),
        Genre.Roguelike => "Roguelikes", Genre.Sandbox => L("Bauen und Überleben", "Building and survival"), Genre.Story => L("Geschichten", "Stories"), _ => L("Gemütliches", "Cozy")
    };
    public static string Reason(this Genre g) => g switch
    {
        Genre.Puzzle => L("Weil du gern rätselst", "Because you like puzzles"), Genre.Horror => L("Weil du dich gern gruselst", "Because you like a good scare"),
        Genre.Sandbox => L("Weil du gern baust und erkundest", "Because you like to build and explore"), Genre.Story => L("Weil du gute Geschichten magst", "Because you like good stories"),
        Genre.Cozy => L("Weil du es gemütlich magst", "Because you like it cozy"), _ => L($"Weil du {g.Title()} magst", "Because you like " + g switch
        {
            Genre.Rpg => "role-playing games", Genre.Simulation => "simulations", Genre.Rhythm => "music games", Genre.Sports => "sports games",
            Genre.Adventure => "adventures", _ => g.Title().ToLowerInvariant()
        })
    };
    /// <summary>Steam's words for it, the most fitting first. The numbers are those of the Mac version.</summary>
    public static int[] Tags(this Genre g) => g switch
    {
        Genre.Action => [19, 1646, 4106, 4158, 3955], Genre.Adventure => [21, 3834, 4106, 1698], Genre.Rpg => [122, 4231, 4474, 4434, 17305, 21725], Genre.Strategy => [9, 1741, 1676, 14139, 4364, 1670, 1645],
        Genre.Simulation => [599, 4328, 10235, 87918, 12472, 1100687], Genre.Puzzle => [1664, 5537, 6129, 1730, 1738], Genre.Platformer => [1625, 5379, 5395, 3877, 1628], Genre.Shooter => [1774, 1663, 3814, 4637, 1023537],
        Genre.Horror => [1667, 3978, 1721, 7432], Genre.Racing => [699, 1644, 1100687, 4102], Genre.Sports => [701, 1254546, 7038, 1753, 5914], Genre.Rhythm => [1752, 1621],
        Genre.Roguelike => [1716, 3959, 42804, 1091588], Genre.Sandbox => [3810, 1662, 1643, 1702, 7332, 1100689], Genre.Story => [1742, 3799, 7702, 6426, 5900], _ => [97376, 1654, 552282, 87918]
    };
    public static int[] Tags(this Mood m) => m switch { Mood.Relaxed => [1654, 97376, 552282, 5350, 87918], Mood.Story => [1742, 7702, 6426, 42152, 6971], Mood.Challenge => [4026, 29482, 3877, 1759, 11095], _ => [] };
    public static int[] Tags(this Pace p) => p switch { Pace.Short => [4234, 1773, 3959, 1716, 5154, 1665, 7178, 597, 8093], Pace.Long => [1695, 122, 4364, 1670, 7332, 3810, 220585, 4474, 4434, 1754, 255534], _ => [] };

    /// <summary>Finer answers than the genres, grouped so that they read as questions.</summary>
    public static (string Title, (int Id, string Name)[] Tags)[] Groups =>
    [
        (L("Welten", "Worlds"), [(1684, "Fantasy"), (3942, "Sci-Fi"), (1755, L("Weltraum", "Space")), (4115, "Cyberpunk"), (4172, L("Mittelalter", "Medieval")), (3835, L("Postapokalypse", "Post-apocalyptic")), (1659, "Zombies"), (1681, L("Piraten", "Pirates")), (16094, L("Mythologie", "Mythology")), (1777, "Steampunk"), (1647, L("Wilder Westen", "Wild West")), (9157, L("Unterwasser", "Underwater")), (30358, L("Natur", "Nature")), (9626, L("Tiere", "Animals")), (7432, "Lovecraft")]),
        (L("Spielweise", "Gameplay"), [(1695, L("Offene Welt", "Open world")), (1677, L("Rundenbasiert", "Turn-based")), (7332, L("Basisbau", "Base building")), (32322, L("Deckbau", "Deckbuilding")), (1628, "Metroidvania"), (29482, "Soulslike"), (1687, L("Schleichen", "Stealth")), (255534, L("Automatisieren", "Automation")), (1662, L("Überleben", "Survival")), (1702, L("Herstellen", "Crafting")), (3834, L("Erkunden", "Exploration")), (1645, "Tower Defense"), (916648, L("Kreaturen sammeln", "Creature collecting")), (5613, L("Ermitteln", "Investigation")), (4885, "Bullet Hell"), (3968, L("Physik", "Physics"))]),
        (L("Look", "Look"), [(3964, L("Pixelgrafik", "Pixel art")), (4085, "Anime"), (6815, L("Handgezeichnet", "Hand-drawn")), (4175, L("Realistisch", "Realistic")), (4004, "Retro"), (4726, L("Niedlich", "Cute")), (4094, L("Schlicht", "Minimalist")), (4342, L("Düster", "Dark"))]),
        (L("Gefühl", "Feeling"), [(4166, L("Atmosphärisch", "Atmospheric")), (4136, L("Witzig", "Funny")), (5608, L("Berührend", "Emotional")), (5716, L("Rätselhaft", "Mysterious")), (1734, L("Schnell", "Fast")), (4026, L("Knackig schwer", "Tough")), (6426, L("Eigene Entscheidungen", "Choices matter")), (14720, L("Nostalgisch", "Nostalgic"))])
    ];
}

/// <summary>Which games fit. Same input, same result; `day` only lets games that fit equally well take turns.</summary>
public static class Picks
{
    public sealed record Pick(ShopItem Item, string Why, double Score);

    /// <summary>How much of a word a game has, 0…1, measured against its most used one.</summary>
    public static double Share(ShopItem f, int tag)
    {
        var i = Array.IndexOf(f.Tags, tag);
        if (i < 0) return 0;
        return f.Weights.Length == f.Tags.Length && f.Weights[0] > 0 ? f.Weights[i] / f.Weights[0] : 1 - i / (double)f.Tags.Length;
    }
    private static double Best(ShopItem f, IEnumerable<int> tags) => tags.Select(t => Share(f, t)).DefaultIfEmpty(0).Max();
    internal static double Noise(int seed, int id) { unchecked { var h = (uint)(seed * 73856093) ^ (uint)(id * 19349663); h ^= h >> 13; h *= 0x5bd1e995; h ^= h >> 15; return h % 10000 / 10000.0; } }

    public static double Fit(ShopItem f, Mood mood, Pace pace)
    {
        var s = Best(f, mood.Tags()) + 0.8 * Best(f, pace.Tags());
        if (mood == Mood.Relaxed) s -= 0.6 * Best(f, [4026, 1667, 29482]);
        if (pace == Pace.Short) s -= 0.3 * Best(f, Pace.Long.Tags());
        return s;
    }

    public static Pick? Score(ShopItem f, Taste t, int day)
    {
        var why = t.Genres.Select(g => (Text: g.Reason(), Amount: Math.Max(Share(f, g.Tags()[0]), 0.8 * Best(f, g.Tags().Skip(1))))).OrderByDescending(w => w.Amount).ToList();
        var fine = t.Tags.Select(x => (Text: Named(x), Amount: 0.9 * Share(f, x))).OrderByDescending(w => w.Amount).ToList();
        // The best match counts in full, a second word nearly as much: space AND base building.
        var s = why.Select(w => w.Amount).FirstOrDefault() + 0.2 * Math.Min(1, why.Skip(1).Sum(w => w.Amount))
            + fine.Select(w => w.Amount).FirstOrDefault() + 0.6 * fine.Skip(1).Select(w => w.Amount).FirstOrDefault() + 0.2 * Math.Min(1, fine.Skip(2).Sum(w => w.Amount));
        if (why.Concat(fine).OrderByDescending(w => w.Amount).FirstOrDefault() is not { Amount: >= 0.25 } best) return null;
        s += 0.4 * Best(f, t.Mood.Tags()) + 0.2 * Best(f, t.Pace.Tags());
        if (t.Mood == Mood.Relaxed) s -= 0.3 * Best(f, [4026, 1667, 29482]);
        // 1 multiplayer, 2 alone, 9 and 38 together, 39 at one screen.
        bool together = f.Players.Intersect([1, 9, 24, 38, 39]).Any(), coop = f.Players.Intersect([9, 38, 39]).Any();
        if (t.Company == Company.Friends) s += coop ? 0.35 : together ? 0.15 : -0.4;
        if (t.Company == Company.Alone && f.Players.Length > 0 && !f.Players.Contains(2)) s -= 0.8;
        s += 0.2 * (f.Positive - 70) / 30.0 + 0.03 * Math.Min(6, Math.Log10(Math.Max(1, f.Reviews))) + 0.12 * Noise(day, f.Id);
        return new(f, best.Text, s);
        static string Named(int id) => TasteWords.Groups.SelectMany(g => g.Tags).FirstOrDefault(x => x.Id == id).Name is { } n ? L($"Passt zu: {n}", $"Fits: {n}") : "";
    }

    /// <summary>From best to last, but not ten times for the same reason in a row.</summary>
    public static List<Pick> Choose(IEnumerable<ShopItem> all, Taste t, int day, int count = 24)
    {
        var left = all.DistinctBy(i => i.Id).Select(i => Score(i, t, day)).OfType<Pick>().OrderByDescending(p => p.Score).Take(150).ToList();
        var used = new Dictionary<string, int>(); var chosen = new List<Pick>();
        while (chosen.Count < count && left.Count > 0)
        {
            var next = left.MaxBy(p => p.Score - 0.06 * used.GetValueOrDefault(p.Why))!;
            left.Remove(next); chosen.Add(next); used[next.Why] = used.GetValueOrDefault(next.Why) + 1;
        }
        return chosen;
    }

    /// <summary>null = Steam does not answer.</summary>
    public static async Task<List<Pick>?> ForYou()
    {
        var t = Settings.Now.Taste; var day = (int)(DateTime.Today - DateTime.UnixEpoch).TotalDays;
        if (t.Empty) return [];
        var words = t.Genres.OrderBy(g => Noise(day, (int)g)).Take(4).Select(g => g.Tags()[0]).Concat(t.Tags.OrderBy(x => Noise(day, x)).Take(3)).Distinct();
        var found = await Task.WhenAll(words.Select(w => SteamShop.Tagged([w])));
        if (found.All(f => f is null)) return null;
        return Choose(found.OfType<ShopItem[]>().SelectMany(f => f).Where(i => !Library.Now.Has(i.Id)), t, day);
    }

    public sealed record Row(string Title, List<ShopItem> Items);
    /// <summary>The shop's page "For You": the suggestions, what of them is cheap right now, and more of each favourite kind. Rows with fewer than three games are left out.</summary>
    public static List<Row> Rows(IReadOnlyList<ShopItem> picks, IReadOnlyList<Row> kinds, ShopQuery q, int cheap, string cheapTitle, Func<ShopItem, bool> has)
    {
        var first = picks.Select(i => i.Id).ToHashSet();
        // By turns, so that no kind fills a row alone.
        var pool = Enumerable.Range(0, kinds.Select(k => k.Items.Count).DefaultIfEmpty(0).Max()).SelectMany(n => kinds.Where(k => n < k.Items.Count).Select(k => k.Items[n])).Where(i => !first.Contains(i.Id)).DistinctBy(i => i.Id).ToList();
        IEnumerable<Row> all =
        [
            new(L("Für dich", "For You"), [.. picks]),
            new(L("Für dich im Angebot", "For You on Sale"), [.. picks.Concat(pool).Where(i => i.Price?.Discount > 0).OrderByDescending(i => i.Price!.Discount)]),
            new(cheapTitle, [.. pool.Where(i => i.Price is { Cents: > 0 } p && p.Cents <= cheap * 100L)]),
            new(L("Verborgene Schätze", "Hidden Gems"), [.. pool.Where(i => i.Positive >= 90 && i.Reviews is >= 100 and < 6000)]),
            new(L("Zusammen spielen", "Play Together"), [.. pool.Where(i => i.Players.Intersect([9, 38, 39]).Any())]),
            new(L("Für kurze Runden", "For Short Sessions"), [.. pool.Where(i => Best(i, Pace.Short.Tags()) >= 0.4)]),
            .. kinds
        ];
        return [.. all.Select(r => r with { Items = [.. q.Sorted(r.Items.Where(i => i.Shown && !i.Soon && !has(i) && q.Lets(i))).Take(24)] }).Where(r => r.Items.Count >= 3)];
    }
    /// <summary>The user's kinds of games, the ones they named first in front.</summary>
    public static async Task<List<Row>?> Kinds()
    {
        var t = Settings.Now.Taste;
        var words = t.Genres.Select(g => (Tag: g.Tags()[0], Name: g.Title())).Concat(t.Tags.Select(x => (Tag: x, Name: TasteWords.Groups.SelectMany(g => g.Tags).FirstOrDefault(w => w.Id == x).Name))).Where(w => w.Name is not null).DistinctBy(w => w.Tag).Take(6).ToList();
        var found = await Task.WhenAll(words.Select(w => SteamShop.Tagged([w.Tag])));
        if (words.Count > 0 && found.All(f => f is null)) return null;
        return [.. words.Zip(found).Where(p => p.Second is not null).Select(p => new Row(L($"Mehr aus: {p.First.Name}", $"More in {p.First.Name}"), [.. p.Second!]))];
    }

    /// <summary>The user's own games for right now, from best to last.</summary>
    public static List<Game> Tonight(IEnumerable<Game> games, IReadOnlyDictionary<int, ShopItem> facts, Mood mood, Pace pace, int seed, DateTime now, Func<Game, Stage?>? stage = null) =>
    [.. games.Where(g => stage?.Invoke(g) != Stage.Finished).Select(g =>
        {
            var f = g.SteamId is { } id ? facts.GetValueOrDefault(id) : null;
            var s = f is null ? -0.1 : Fit(f, mood, pace) + 0.15 * (f.Positive - 70) / 30.0;
            if (g.Installed) s += 0.45;   // can start at once
            if (g.Minutes == 0) s += 0.1;
            if (g.LastPlayed is { } t && now - t < TimeSpan.FromDays(2)) s -= 0.35;   // that one is no surprise
            s += stage?.Invoke(g) switch { Stage.Playing => 0.35, Stage.Later => 0.25, _ => 0 };
            return (g, s: s + 0.3 * Noise(seed, StableId(g.Id)));
        }).OrderByDescending(x => x.s).Select(x => x.g)];
    private static int StableId(string s) { var h = 17; foreach (var c in s) unchecked { h = h * 31 + c; } return h; }
}

/// <summary>The lowest price a game ever had, from CheapShark's open archive: dollars, all shops it watches. Only the game's Steam number is sent.</summary>
public sealed record LowestPrice(double Dollars, double Regular, DateTime Date, string? Offer)
{
    public enum Verdict { Best, Good, Wait, Rare }
    /// <summary>As a part of the regular price it can be compared in every currency.</summary>
    public double Share => Regular > 0 ? Math.Min(Dollars / Regular, 1) : 1;
    public Verdict Say(double now) => Share > 0.85 ? now < Share + 0.03 && now < 1 ? Verdict.Best : Verdict.Rare : now <= Share + 0.05 ? Verdict.Best : now <= 0.5 || now - Share <= 0.15 ? Verdict.Good : Verdict.Wait;

    private static readonly System.Collections.Concurrent.ConcurrentDictionary<int, LowestPrice> known = new();
    public static async Task<LowestPrice?> Of(int steam)
    {
        if (known.TryGetValue(steam, out var k)) return k;
        var list = await Web.Json($"https://www.cheapshark.com/api/1.0/games?steamAppID={steam}", 12).ConfigureAwait(false);
        if (list.List().FirstOrDefault(g => g.At("steamAppID").Str() == $"{steam}").At("gameID").Int() is not { } id) return null;
        if (Parse(await Web.Json($"https://www.cheapshark.com/api/1.0/games?id={id}", 12).ConfigureAwait(false)) is not { } low) return null;
        return known[steam] = low;
    }
    public static LowestPrice? Parse(JsonNode? r)
    {
        if (r.At("cheapestPriceEver", "price").Num() is not { } price || r.At("cheapestPriceEver", "date").Int() is not (> 0 and < 253402300799 and var at)) return null;
        var deals = r.At("deals").List().ToList();
        // Steam's own regular price where it is listed, else the highest.
        var full = deals.FirstOrDefault(d => d.At("storeID").Str() == "1").At("retailPrice").Num() ?? deals.Select(d => d.At("retailPrice").Num()).Max();
        if (full is not > 0) return null;
        var id = deals.Where(d => d.At("price").Num() is not null).MinBy(d => d.At("price").Num()).At("dealID").Str();
        // Using its links is the archive's one condition.
        var ok = id is { Length: > 0 } && id.All(c => char.IsAsciiLetterOrDigit(c) || "%-._~".Contains(c));
        return new(price, full.Value, DateTimeOffset.FromUnixTimeSeconds(at).LocalDateTime, ok ? "https://www.cheapshark.com/redirect?dealID=" + id : null);
    }
}

/// <summary>How long each game ran on each day, counted by Medium while it runs. Steam only knows totals.</summary>
public sealed class PlayLog(string file)
{
    public static PlayLog Now { get; } = new(Paths.File("playtime.json"));
    /// <summary>Day → game → seconds.</summary>
    private readonly Dictionary<string, Dictionary<string, int>> days = Paths.Load<Dictionary<string, Dictionary<string, int>>>(file) ?? [];
    private static string Key(DateTime d) => d.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
    public void Add(string game, TimeSpan time, DateTime on)
    {
        var day = days.TryGetValue(Key(on), out var d) ? d : days[Key(on)] = [];
        day[game] = day.GetValueOrDefault(game) + (int)time.TotalSeconds;
        foreach (var old in days.Keys.Where(k => string.CompareOrdinal(k, Key(on.AddDays(-400))) < 0).ToList()) days.Remove(old);
        Paths.Save(file, days);
    }
    /// <summary>The last seven days, oldest first.</summary>
    public (DateTime Day, int Minutes)[] Week(DateTime until) => [.. Enumerable.Range(0, 7).Select(i => until.Date.AddDays(i - 6)).Select(d => (d, (days.TryGetValue(Key(d), out var all) ? all.Values.Sum() : 0) / 60))];
}
