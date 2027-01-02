using System.Globalization;
using System.Text.Json.Nodes;
using static Medium.Text;

namespace Medium;

public enum ShopOrder { Best, Cheapest, Discount }

/// <summary>What is looked for in the shop. The same rules stand in launcher/Sources/Medium/Model/Offers.swift.</summary>
/// <param name="UpTo">In whole units of the user's money; 0 = free, null = any.</param>
/// <param name="Tag">One of Steam's words for a kind of game. The other stores do not know it.</param>
public sealed record ShopQuery(string Text = "", int? UpTo = null, bool Sale = false, ShopOrder Order = ShopOrder.Best, int? Tag = null, int Comfort = 0, global::Medium.Comfort.Tongue Tongue = global::Medium.Comfort.Tongue.Off)
{
    /// <summary>Asks what only Steam tells about a game.</summary>
    public bool Suited => Comfort != 0 || Tongue != global::Medium.Comfort.Tongue.Off;
    public bool Suits(ShopItem i) => global::Medium.Comfort.Lets(GameFacts.Of(i), Comfort, Tongue, global::Medium.Comfort.OwnLanguage);
    public bool Filters => UpTo is not null || Sale || Tag is not null || Suited;
    public bool Empty => string.IsNullOrWhiteSpace(Text) && !Filters;
    private static long Cents(ShopItem i) => i.Free ? 0 : i.Price?.Cents ?? long.MaxValue;
    /// <summary>The same filters for games that are already here.</summary>
    public bool Lets(ShopItem i) => (UpTo is not { } m || Cents(i) <= m * 100L) && (!Sale || i.Price?.Discount > 0) && (Tag is not { } t || i.Tags.Contains(t)) && (!Suited || Suits(i));
    public IEnumerable<ShopItem> Sorted(IEnumerable<ShopItem> all) => Order switch
    {
        ShopOrder.Cheapest => all.OrderBy(Cents), ShopOrder.Discount => all.OrderByDescending(i => i.Price?.Discount ?? 0), _ => all
    };
}

/// <summary>A game with its price in one store, and the same one elsewhere for more.</summary>
public sealed record Deal(Store Store, string Key, string Name, string? Wide, string Link, int? SteamId, string Price, long Cents, string? Before = null, int Discount = 0)
{
    public (Store Store, string Price)? Also { get; init; }
    /// <summary>The sign beside the price: "27,99 €" and "€27.99" are alike, "$27.99" and "CA$27.99" are not. Empty for free games.</summary>
    public string Money => Price.Any(char.IsDigit) ? string.Concat(Price.Where(c => !char.IsDigit(c) && !char.IsWhiteSpace(c) && !".,'’-–≈".Contains(c))).ToUpperInvariant() : "";
}

/// <summary>Prices at Steam, and at Epic Games and GOG as CheapShark knows them. No account, no key.</summary>
public static class ShopSearch
{
    public sealed record Found(List<Deal> Deals, List<Store> Missing);

    /// <summary>CheapShark can take seconds; `early` gets Steam's games meanwhile.</summary>
    public static async Task<Found> Ask(ShopQuery q, CancellationToken stop, Action<List<Deal>>? early = null)
    {
        var steam = SteamShop.Search(q, stop);
        await Rates.Refresh().ConfigureAwait(false);
        var address = Address(q, PriceRegion.Currency == "USD" ? 1 : Rates.PerDollar(PriceRegion.Currency));
        var others = q.Tag is not null || q.Suited || address is null ? Task.FromResult<JsonNode?>(new JsonArray()) : Web.Json(address, 8, stop);
        var limit = q.UpTo * 100L ?? long.MaxValue;
        var a = (await steam.ConfigureAwait(false))?.Where(i => (i.Price is not null || i.Free) && (!q.Suited || q.Suits(i))).Select(Of).Where(d => d.Cents <= limit).ToList();
        if (a is { Count: > 0 } && !others.IsCompleted) early?.Invoke(Front(Merge(a, [], q.Order), q.Text));
        var b = Parse(await others.ConfigureAwait(false), PriceRegion.Currency, PriceRegion.Currency == "USD" ? 1 : Rates.PerDollar(PriceRegion.Currency))?.Where(d => d.Cents <= limit && (!q.Sale || d.Discount > 0)).ToList();
        List<Store> missing = [];
        if (a is null) missing.Add(Store.Steam);
        if (b is null) missing.AddRange([Store.Epic, Store.Gog]);
        return new(Front(Merge(a ?? [], b ?? [], q.Order), q.Text), missing);
    }

    /// <summary>Steam's search also finds what only sounds alike: games whose name has every typed word stand in front.</summary>
    public static List<Deal> Front(List<Deal> all, string text)
    {
        static string[] Words(string s) => string.Concat(s.ToLowerInvariant().Select(c => char.IsLetterOrDigit(c) ? c : ' ')).Split(' ', StringSplitOptions.RemoveEmptyEntries);
        var typed = Words(text);
        return typed.Length == 0 ? all : [.. all.OrderBy(d => { var w = Words(d.Name); return typed.All(t => w.Any(x => x.StartsWith(t, StringComparison.Ordinal))) ? 0 : 1; })];
    }

    /// <summary>CheapShark counts in dollars: a limit in other money needs a rate. null: without one it is not asked.</summary>
    public static string? Address(ShopQuery q, double? rate)
    {
        if (q.UpTo > 0 && rate is null) return null;
        List<(string, string)> items = [("storeID", "7,25"), ("pageSize", "60")];
        if (q.Text.Trim() is { Length: > 0 } term) items.Add(("title", term));
        if (q.UpTo is { } m) items.Add(("upperPrice", (m / (rate ?? 1)).ToString("0.00", CultureInfo.InvariantCulture)));
        if (q.Sale) items.Add(("onSale", "1"));
        if (q.Order != ShopOrder.Best) items.Add(("sortBy", q.Order == ShopOrder.Cheapest ? "Price" : "Savings"));
        return Web.Query("https://www.cheapshark.com/api/1.0/deals", [.. items]);
    }

    public static Deal Of(ShopItem i) => new(Store.Steam, $"{i.Id}", i.Name, i.Header, $"https://store.steampowered.com/app/{i.Id}", i.Id, i.Price?.Text ?? L("Kostenlos", "Free"), i.Price?.Cents ?? 0, i.Price?.Before, i.Price?.Discount ?? 0);

    /// <summary>Its one condition is that people reach a deal through its link, so Link is never the shop's own address.</summary>
    public static List<Deal>? Parse(JsonNode? root, string currency, double? rate)
    {
        if (root is not JsonArray list) return null;
        var found = new List<Deal>();
        foreach (var d in list.List())
        {
            Store? store = d.At("storeID").Str() switch { "7" => Store.Gog, "25" => Store.Epic, _ => null };
            if (store is not { } shop || d.At("title").Str() is not { } name || d.At("dealID").Str() is not { Length: > 0 } id || !id.All(c => char.IsAsciiLetterOrDigit(c) || "%-._~".Contains(c))) continue;
            if (Number(d.At("salePrice").Str()) is not { } price || Number(d.At("normalPrice").Str()) is not { } full || price is < 0 or >= 10_000 || full is <= 0 or >= 10_000) continue;
            var off = price < full ? (int)Math.Round((1 - price / full) * 100) : 0;
            var picture = d.At("thumb").Str();
            var deal = new Deal(shop, d.At("gameID").Str() ?? id, name, Web.Https(picture) ? picture : null, "https://www.cheapshark.com/redirect?dealID=" + id, int.TryParse(d.At("steamAppID").Str(), out var steam) ? steam : null,
                price == 0 ? L("Kostenlos", "Free") : PriceRegion.Money(price, currency, rate), (long)Math.Round(price * (currency == "USD" ? 1 : rate ?? 1) * 100), off > 0 ? PriceRegion.Money(full, currency, rate) : null, off);
            // In both shops: the cheaper one.
            var k = found.FindIndex(o => o.Key == deal.Key);
            if (k < 0) found.Add(deal); else if (deal.Cents < found[k].Cents) found[k] = deal;
        }
        return found;
    }
    private static double? Number(string? s) => double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var v) && double.IsFinite(v) ? v : null;

    /// <summary>One line per game, the cheaper store first; both lists keep their order, taking turns.</summary>
    public static List<Deal> Merge(IReadOnlyList<Deal> a, IReadOnlyList<Deal> b, ShopOrder order)
    {
        List<Deal> all = []; Dictionary<string, int> at = [];
        for (var i = 0; i < Math.Max(a.Count, b.Count); i++)
            foreach (var d in new[] { a, b }.Where(l => i < l.Count).Select(l => l[i]))
            {
                var name = string.Concat(d.Name.ToLowerInvariant().Where(char.IsLetterOrDigit));
                if (name == "" || !at.TryGetValue(name, out var k) || all[k].Store == d.Store || all[k].Also is not null) { at[name] = all.Count; all.Add(d); continue; }
                // In another currency the smaller number says nothing: the first store stays in front.
                var had = all[k]; var alike = d.Money == had.Money || d.Cents == 0 || had.Cents == 0;
                var (best, rest) = alike && d.Cents < had.Cents ? (d, had) : (had, d);
                all[k] = best with { Also = (rest.Store, rest.Price) };
            }
        // Sorted within the currency of the first list; others follow behind.
        var own = all.FirstOrDefault(d => d.Money != "")?.Money ?? "";
        return order switch
        {
            ShopOrder.Cheapest => [.. all.OrderBy(d => d.Money == "" || d.Money == own ? 0 : 1).ThenBy(d => d.Cents)],
            ShopOrder.Discount => [.. all.OrderByDescending(d => d.Discount)], _ => all
        };
    }
}
