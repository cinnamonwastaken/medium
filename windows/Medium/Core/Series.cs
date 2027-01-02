namespace Medium;

/// <summary>Which games belong together, and in which order. The same rules stand in launcher/Sources/Medium/Model/Series.swift.</summary>
public static class Series
{
    /// <summary>Words too common to name a series by themselves.</summary>
    private static readonly HashSet<string> common = ["the", "dark", "world", "super", "war", "star", "city", "dead", "last", "space", "life", "game", "little", "simulator"];
    private static readonly HashSet<string> romans = ["ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii", "xiii", "xiv", "xv", "xvi", "xvii", "xviii", "xix", "xx"];
    private static readonly string[] editions = ["game of the year edition", "goty edition", "director's cut", "director’s cut", "the final cut",
        "definitive edition", "enhanced edition", "special edition", "complete edition", "deluxe edition",
        "ultimate edition", "legendary edition", "gold edition", "anniversary edition", "farewell edition", "remastered", "goty"];

    private static string Unmarked(string s) => s.Replace("™", "").Replace("®", "").Replace("©", "").Trim();
    /// <summary>The name without trademark signs and "Definitive Edition".</summary>
    public static string ShortName(string name)
    {
        var s = Unmarked(name);
        foreach (var e in editions)
            if (s.EndsWith(" " + e, StringComparison.OrdinalIgnoreCase)) s = s[..^e.Length].Trim(' ', '-', '–', '—', ':');
        return s;
    }

    /// <summary>"The Witcher Franchise" and "the witcher" are one.</summary>
    public static string? Franchise(string? name)
    {
        if (name is null) return null;
        var words = string.Concat(name.ToLowerInvariant().Select(c => char.IsLetterOrDigit(c) ? c : ' ')).Split(' ', StringSplitOptions.RemoveEmptyEntries)
            .Where(w => w is not ("franchise" or "series" or "collection")).ToList();
        return words.Count == 0 ? null : string.Join(' ', words);
    }

    /// <summary>The part of a name that a series shares, as written; null when it is too little to go by.</summary>
    public static string? Stem(string name)
    {
        var s = Unmarked(name);
        foreach (var cut in new[] { ":", " - ", " – " }) if (s.IndexOf(cut, StringComparison.Ordinal) is >= 0 and var at) s = s[..at];
        var before = "";
        while (s != before)
        {
            before = s; s = ShortName(s);
            var words = s.Split(' ', StringSplitOptions.RemoveEmptyEntries).ToList();
            if (words.Count > 0 && (words[^1].All(char.IsDigit) || romans.Contains(words[^1].ToLowerInvariant()))) words.RemoveAt(words.Count - 1);
            s = string.Join(' ', words);
        }
        return s.Count(char.IsLetterOrDigit) >= 4 && !common.Contains(s.ToLowerInvariant()) ? s : null;
    }

    public static bool Belongs(ShopItem f, ShopItem anchor)
    {
        if (f.Id == anchor.Id) return true;
        if (Franchise(anchor.Franchise) is { } a && a == Franchise(f.Franchise)) return true;
        if (Stem(anchor.Name)?.ToLowerInvariant() is not { } stem) return false;
        var name = Unmarked(f.Name).ToLowerInvariant();
        if (Stem(f.Name)?.ToLowerInvariant() != stem && name != stem && !name.StartsWith(stem + " ", StringComparison.Ordinal) && !name.StartsWith(stem + ":", StringComparison.Ordinal)) return false;
        return anchor.Makers.Intersect(f.Makers).Any();
    }

    /// <summary>`items`: what a search found. Games only, released ones by their first release, announced ones at the end.
    /// Of two editions of one game the one that is owned stays, else the newest.</summary>
    public static List<ShopItem> Members(ShopItem anchor, IEnumerable<ShopItem> items, Func<int, bool> owned)
    {
        var seen = new HashSet<int>(); var games = new Dictionary<string, ShopItem>();
        foreach (var i in items.Prepend(anchor))
        {
            if (!seen.Add(i.Id) || i.Id != anchor.Id && !(i.Type == 0 && !i.Adult && Belongs(i, anchor))) continue;
            var key = Text.Plain(ShortName(i.Name)); if (key == "") key = $"{i.Id}";
            if (games.TryGetValue(key, out var old) && !Prefers(i, old)) continue;
            games[key] = i;
        }
        return [.. games.Values.OrderBy(i => i.Soon ? 1 : 0).ThenBy(i => First(i) ?? DateTime.MaxValue).ThenBy(i => i.Id)];

        bool Prefers(ShopItem a, ShopItem b)
        {
            if (a.Id == anchor.Id != (b.Id == anchor.Id)) return a.Id == anchor.Id;
            if (owned(a.Id) != owned(b.Id)) return owned(a.Id);
            return (a.Released ?? DateTime.MinValue) > (b.Released ?? DateTime.MinValue);
        }
    }
    public static DateTime? First(ShopItem i) => i.First ?? i.Released;

    /// <summary>The first game after the last played one that is not played.</summary>
    public static int? Next(IReadOnlyList<int> list, Func<int, bool> played)
    {
        var last = -1;
        for (var i = 0; i < list.Count; i++) if (played(list[i])) last = i;
        if (last < 0) return null;
        for (var i = last + 1; i < list.Count; i++) if (!played(list[i])) return list[i];
        return null;
    }

    /// <summary>The series of a game, asked at Steam by its franchise and by its name. Empty: none; null: no answer.</summary>
    public static async Task<List<ShopItem>?> Find(ShopItem anchor, Func<int, bool> owned)
    {
        var terms = new[] { Franchise(anchor.Franchise) is null ? null : anchor.Franchise, Stem(anchor.Name) }.OfType<string>().Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        if (terms.Count == 0) return [];
        var ids = new List<int>();
        foreach (var t in terms) { if (await SteamShop.Named(t).ConfigureAwait(false) is not { } some) return null; ids.AddRange(some); }
        ids = [.. ids.Distinct().Where(i => i != anchor.Id).Take(100)];
        if (await SteamShop.Items([.. ids]).ConfigureAwait(false) is not { } found) return null;
        var list = Members(anchor, found, owned);
        return list.Count >= 2 ? list : [];
    }
}
