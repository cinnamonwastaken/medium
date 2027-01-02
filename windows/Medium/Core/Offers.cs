using System.Globalization;
using System.Text.Json.Nodes;

namespace Medium;

/// <summary>A paid game that costs nothing for a while.</summary>
public sealed record Offer(Store Store, string Key, string Name, string? Wide, string? Tall, string Link, int? SteamId, string? Before, DateTime? Ends);

/// <summary>What is given away right now: Steam's from Steam, Epic's and GOG's from CheapShark. No account, no key.</summary>
public static class Offers
{
    /// <summary>Dollars: the bank's rates were missing, so some prices could not be turned into the user's money.</summary>
    public sealed record Found(List<Offer> Now, List<Store> Missing, bool Dollars = false);
    private static (DateTime At, Found Value)? kept;

    public static async Task<Found> Free()
    {
        if (kept is { } k && DateTime.UtcNow - k.At < Keep(k.Value) && !(k.Value.Dollars && Rates.PerDollar(PriceRegion.Currency) is not null)) return k.Value;
        return await Unchanged(Ask, () => forgotten).ConfigureAwait(false);
    }
    /// <summary>Asks again while `version` moved during the asking: prices of another country are no answer.</summary>
    internal static async Task<T> Unchanged<T>(Func<Task<T>> ask, Func<int> version)
    {
        while (true)
        {
            var asked = version();
            var answer = await ask().ConfigureAwait(false);
            if (asked == version()) return answer;
        }
    }
    private static async Task<Found> Ask()
    {
        var asked = forgotten;
        await Rates.Refresh().ConfigureAwait(false);
        var steam = Steam();
        var others = Web.Json("https://www.cheapshark.com/api/1.0/deals?storeID=7,25&upperPrice=0&onSale=1&pageSize=60", 10);
        await Task.WhenAll(steam, others).ConfigureAwait(false);
        var o = ParseShark(others.Result, DateTime.UtcNow);
        List<Store> missing = [];
        if (steam.Result is null) missing.Add(Store.Steam);
        if (o is null) missing.AddRange([Store.Epic, Store.Gog]);
        var dollars = o is { Count: > 0 } && PriceRegion.Currency != "USD" && Rates.PerDollar(PriceRegion.Currency) is null;
        var found = new Found([.. o ?? [], .. steam.Result ?? []], missing, dollars);
        if (missing.Count < 3 && asked == forgotten) kept = (DateTime.UtcNow, found);   // another country meanwhile: not kept
        return found;
    }
    /// <summary>With a store or the rates missing Medium soon asks again.</summary>
    public static TimeSpan Keep(Found f) => f.Missing.Count == 0 && !f.Dollars ? TimeSpan.FromHours(1) : TimeSpan.FromMinutes(1);
    private static volatile int forgotten;
    public static void Forget() { forgotten++; kept = null; }

    private static async Task<List<Offer>?> Steam()
    {
        if (await SteamShop.FreeNow().ConfigureAwait(false) is not { } ids) return null;
        if (ids.Length == 0) return [];
        return (await SteamShop.Items(ids).ConfigureAwait(false))?.Where(i => i.Shown && i.Price?.Discount == 100)
            .Select(i => new Offer(Store.Steam, $"{i.Id}", i.Name, i.Header, null, $"https://store.steampowered.com/app/{i.Id}", i.Id, i.Price!.Before, i.Price.Ends)).ToList();
    }

    /// <summary>Epic and GOG as CheapShark sees them. It lets anybody use its list, also for money; its one condition is that people
    /// reach a deal through its link, so Link is never the shop's own address. Some things stay at "100 % off" for good: only
    /// what became free within 8 days is a gift.</summary>
    public static List<Offer>? ParseShark(JsonNode? root, DateTime now)
    {
        if (root is not JsonArray list) return null;
        var found = new List<Offer>();
        foreach (var d in list.List())
        {
            Store? store = d.At("storeID").Str() switch { "7" => Store.Gog, "25" => Store.Epic, _ => null };
            if (store is not { } shop || d.At("title").Str() is not { } name || d.At("dealID").Str() is not { Length: > 0 } id || !id.All(c => char.IsAsciiLetterOrDigit(c) || "%-._~".Contains(c))) continue;
            if (Money(d.At("salePrice").Str()) != 0 || Money(d.At("normalPrice").Str()) is not (> 0) || d.At("lastChange").Num() is not { } at || new DateTimeOffset(now).ToUnixTimeSeconds() - (double)at > 8 * 86400) continue;
            var picture = d.At("thumb").Str();
            found.Add(new(shop, d.At("gameID").Str() ?? id, name, Web.Https(picture) ? picture : null, null, "https://www.cheapshark.com/redirect?dealID=" + id,
                int.TryParse(d.At("steamAppID").Str(), out var steam) ? steam : null, PriceRegion.Money((double)Money(d.At("normalPrice").Str())!.Value), null));
        }
        return [.. found.DistinctBy(o => (o.Store, o.Key))];
    }
    private static decimal? Money(string? s) => decimal.TryParse(s, NumberStyles.Number, CultureInfo.InvariantCulture, out var v) ? v : null;
}
