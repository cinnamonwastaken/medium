namespace Medium;

/// <summary>Tells when a game on the wish list goes on sale: once per sale, and again only when it gets cheaper still. The same rules as on the Mac (Shop.swift).</summary>
public static class Sales
{
    /// <summary>`Told`: the price the user was last told about. It counts in the money of `Country`.</summary>
    public sealed record Kept(string Country, Dictionary<int, long> Told);
    private static readonly string file = Paths.File("sales.json");

    /// <summary>What is news now. `told` is changed along.</summary>
    public static List<ShopItem> News(IEnumerable<ShopItem> items, Dictionary<int, long> told)
    {
        var news = new List<ShopItem>();
        foreach (var i in items)
        {
            if (i.Price is not { } p) continue;
            if (p.Discount <= 0) told.Remove(i.Id);   // over: the next sale is news again
            else if (!told.TryGetValue(i.Id, out var before) || p.Cents < before) { news.Add(i); told[i.Id] = p.Cents; }
        }
        return news;
    }
    public static (string Title, string Text) Words(IReadOnlyList<ShopItem> news) => news.Count == 1
        ? (Text.L($"{news[0].Name} ist im Angebot", $"{news[0].Name} is on sale"), Text.L($"Jetzt {news[0].PriceText}, {news[0].Price?.Discount} % günstiger.", $"Now {news[0].PriceText}, {news[0].Price?.Discount}% off."))
        : (Text.L($"{news.Count} Spiele deiner Wunschliste sind im Angebot", $"{news.Count} games on your wishlist are on sale"), string.Join(", ", news.Take(3).Select(i => $"{i.Name}: {i.PriceText}")));

    /// <summary>One look at Medium's list and Steam's.</summary>
    public static async Task<List<ShopItem>> Look()
    {
        var steam = await SteamAccount.Wishes().ConfigureAwait(false);
        var ids = Library.Now.Mine.Wishes.ToArray().Concat(steam ?? []).Distinct().Where(i => !Library.Now.Has(i)).Take(200).ToArray();
        if (ids.Length == 0) return [];
        var country = PriceRegion.Country;
        if (await SteamShop.Items(ids).ConfigureAwait(false) is not { } items || country != PriceRegion.Country) return [];
        var kept = Paths.Load<Kept>(file);
        // Other money: the user knows these sales already, only not in it.
        var quiet = kept is not null && kept.Country != country;
        var told = kept is null || quiet ? [] : kept.Told;
        var news = News(items, told);
        // Not kept means told again at every look: then better not at all.
        return Paths.Save(file, new Kept(country, told)) && !quiet ? news : [];
    }
}
