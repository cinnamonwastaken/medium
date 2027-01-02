using System.Collections.Concurrent;
using System.Globalization;
using System.Net;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Medium;

/// <summary>All of Medium's requests. Only https, no cookies, nothing about the user but language and country.</summary>
public static class Web
{
    private static readonly HttpClient client = Make(true);
    private static readonly HttpClient plain = Make(false);
    private static readonly SemaphoreSlim room = new(8), gallery = new(8);   // slow pictures must not hold up everything else
    private static HttpClient Make(bool follow)
    {
        var c = new HttpClient(new SocketsHttpHandler { UseCookies = false, AllowAutoRedirect = follow, AutomaticDecompression = DecompressionMethods.All, PooledConnectionLifetime = TimeSpan.FromMinutes(10), ConnectTimeout = TimeSpan.FromSeconds(10) }) { Timeout = TimeSpan.FromSeconds(25), MaxResponseContentBufferSize = 32 << 20 };
        c.DefaultRequestHeaders.UserAgent.ParseAdd("Medium/1.0 (Windows)");
        return c;
    }

    /// <summary>Windows' own country; prices may be shown for another one (PriceRegion).</summary>
    public static string Country => RegionInfo.CurrentRegion.TwoLetterISORegionName is { Length: 2 } c && c.All(char.IsAsciiLetterUpper) && c != "IV" ? c : "US";
    public static bool Https(string? address) => address is not null && Uri.TryCreate(address, UriKind.Absolute, out var u) && u.Scheme == "https";

    /// <summary>null = no answer.</summary>
    public static async Task<byte[]?> Get(string address, int seconds = 20, CancellationToken stop = default) => (await Ask(address, seconds, room, stop).ConfigureAwait(false)).Data;
    /// <summary>`Missing`: the server says there is no such picture, so asking again soon is no use.</summary>
    public static async Task<(byte[]? Data, bool Missing)> Picture(string address)
    {
        var (data, status) = await Ask(address, 25, gallery, default).ConfigureAwait(false);
        return (data, status is HttpStatusCode.NotFound or HttpStatusCode.Forbidden or HttpStatusCode.Gone);
    }
    private static async Task<(byte[]? Data, HttpStatusCode? Status)> Ask(string address, int seconds, SemaphoreSlim places, CancellationToken stop)
    {
        if (!Https(address)) return default;
        await places.WaitAsync(stop).ConfigureAwait(false);
        try
        {
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(stop);
            limit.CancelAfter(TimeSpan.FromSeconds(seconds));
            using var q = new HttpRequestMessage(HttpMethod.Get, address);
            // Wikipedia wants to know which program asks.
            if (q.RequestUri!.Host is var h && (h.EndsWith("wikipedia.org", StringComparison.Ordinal) || h.EndsWith("wikimedia.org", StringComparison.Ordinal))) { q.Headers.UserAgent.Clear(); q.Headers.TryAddWithoutValidation("User-Agent", "Medium/1 (https://github.com/cinnamonwastaken/medium)"); }
            using var r = await client.SendAsync(q, limit.Token).ConfigureAwait(false);
            return (r.IsSuccessStatusCode ? await r.Content.ReadAsByteArrayAsync(limit.Token).ConfigureAwait(false) : null, r.StatusCode);
        }
        catch (Exception e) when (e is HttpRequestException or IOException or InvalidDataException || e is OperationCanceledException && !stop.IsCancellationRequested) { return default; }
        finally { places.Release(); }
    }
    /// <summary>Like Json, and whether the server refused: another sign-in may then be let in.</summary>
    public static async Task<(JsonNode? Body, bool Refused)> Answer(string address, int seconds = 20)
    {
        var (data, status) = await Ask(address, seconds, room, default).ConfigureAwait(false);
        return (Medium.Json.Parse(data), status is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden);
    }
    public static async Task<JsonNode?> Json(string address, int seconds = 20, CancellationToken stop = default) => Medium.Json.Parse(await Get(address, seconds, stop).ConfigureAwait(false));

    public static async Task<(HttpStatusCode? Status, JsonNode? Body, HttpResponseMessage? Raw)> Post(string address, Dictionary<string, string> form, string? cookie = null, string? page = null)
    {
        try
        {
            using var q = new HttpRequestMessage(HttpMethod.Post, address) { Content = new FormUrlEncodedContent(form) };
            if (page is not null) { q.Headers.TryAddWithoutValidation("Origin", page.TrimEnd('/')); q.Headers.TryAddWithoutValidation("Referer", page); }
            if (cookie is not null) q.Headers.TryAddWithoutValidation("Cookie", cookie);
            var r = await plain.SendAsync(q).ConfigureAwait(false);
            return (r.StatusCode, Medium.Json.Parse(await r.Content.ReadAsByteArrayAsync().ConfigureAwait(false)), r);
        }
        catch (Exception e) when (e is HttpRequestException or IOException or InvalidDataException or OperationCanceledException) { return (null, null, null); }
    }
    public static string Query(string address, params (string, string)[] items) =>
        address + "?" + string.Join("&", items.Select(i => $"{i.Item1}={Uri.EscapeDataString(i.Item2)}"));
}

public sealed record Price(string Text, long Cents, string? Before, int Discount, DateTime? Ends);

/// <summary>A game as Steam's shop shows it.</summary>
public sealed record ShopItem
{
    public required int Id { get; init; }
    public required string Name { get; init; }
    public Price? Price { get; init; }
    public bool Free { get; init; }
    public bool Soon { get; init; }
    public DateTime? Released { get; init; }
    public string Rating { get; init; } = "";
    public int Positive { get; init; }
    public long Reviews { get; init; }
    public string Summary { get; init; } = "";
    public string Developer { get; init; } = "";
    public bool Shown { get; init; }
    /// <summary>What players call the game, the most used word first, and how often.</summary>
    public int[] Tags { get; init; } = [];
    public double[] Weights { get; init; } = [];
    /// <summary>Steam's numbers for playing alone, together, against each other.</summary>
    public int[] Players { get; init; } = [];
    public string? Header { get; init; }
    /// <summary>Steam's kind: 0 game, 1 demo, 4 add-on, 11 soundtrack.</summary>
    public int Type { get; init; }
    public bool Adult { get; init; }
    /// <summary>Feature numbers and languages as the developer told Steam; null: no list.</summary>
    public int[]? Features { get; init; }
    public int[]? Menus { get; init; }
    public int[]? Voiced { get; init; }
    public int[]? Subbed { get; init; }
    public string? Franchise { get; init; }
    /// <summary>Developers and publishers.</summary>
    public string[] Makers { get; init; } = [];
    public int[] Demos { get; init; } = [];
    /// <summary>The first time it came out anywhere.</summary>
    public DateTime? First { get; init; }
    public string PriceText => Price?.Text ?? (Free ? Text.L("Kostenlos", "Free") : Soon ? Text.L("Erscheint bald", "Coming soon") : "");
    public Game Game => new() { Id = $"steam:{Id}", Name = Name, Store = Store.Steam, SteamId = Id, Owned = false, Link = $"steam://rungameid/{Id}" };
}

public sealed record Details(string About, string[] Genres, (string Small, string Full)[] Shots, string Released, string[] Developers, bool Workshop = false, int[]? Dlc = null);
public sealed record NewsItem(string Id, string Title, DateTime Date, bool Patch, string Text, string Link);
public sealed record Achievement(string Name, string Detail, string? Icon, double Share, bool Unlocked, DateTime? When, bool Hidden = false);

/// <summary>Steam's public shop: lists, prices, pictures, news.</summary>
public static partial class SteamShop
{
    public enum List { Top, Deals, New, Soon }
    private static readonly ConcurrentDictionary<string, (DateTime At, object Value)> kept = new();

    /// <summary>Asks once in half an hour; a missing answer is not kept.</summary>
    private static async Task<T?> Kept<T>(string key, Func<Task<T?>> ask) where T : class
    {
        if (kept.TryGetValue(key, out var hit) && DateTime.UtcNow - hit.At < TimeSpan.FromMinutes(30)) return (T)hit.Value;
        var asked = forgotten;
        var fresh = await ask().ConfigureAwait(false);
        if (asked != forgotten) return fresh;   // another country or language meanwhile: not kept
        if (kept.Count > 300) foreach (var (old, _) in kept.Where(k => DateTime.UtcNow - k.Value.At > TimeSpan.FromMinutes(30)).ToList()) kept.TryRemove(old, out _);
        if (fresh is not null) kept[key] = (DateTime.UtcNow, fresh);
        return fresh ?? (hit.Value as T);
    }
    private static volatile int forgotten;
    public static void Forget() { forgotten++; kept.Clear(); }

    private static string Results(params (string, string)[] more) => Web.Query("https://store.steampowered.com/search/results/",
        [("start", "0"), ("count", "50"), ("category1", "998"), ("infinite", "1"), ("cc", PriceRegion.Country), ("l", Text.Steam), .. more]);

    public static Task<ShopItem[]?> Of(List list) => Kept($"list {list} {Text.Steam}", async () =>
    {
        var ids = Ids(await Twice(Results(list switch
        {
            List.Top => [("filter", "topsellers")], List.Deals => [("specials", "1")],
            List.New => [("filter", "popularnew"), ("sort_by", "Released_DESC")], _ => [("filter", "popularcomingsoon")]
        })).ConfigureAwait(false));
        return ids is null ? null : (await Items(ids).ConfigureAwait(false))?.Where(i => i.Shown).ToArray();
    });

    public static Task<ShopItem[]?> Search(string term, CancellationToken stop) => Kept($"search {term} {Text.Steam}", async () =>
        Ids(await Web.Json(Results(("term", term)), 12, stop).ConfigureAwait(false)) is { } ids ? (await Items([.. ids.Take(24)]).ConfigureAwait(false))?.Where(i => i.Shown).ToArray() : null);

    /// <summary>The shop's search with its filters. null = no answer.</summary>
    public static Task<ShopItem[]?> Search(ShopQuery q, CancellationToken stop) => Kept($"query {q with { Text = q.Text.Trim() }} {Text.Steam}", async () =>
    {
        List<(string, string)> more = [];
        if (q.Text.Trim() is { Length: > 0 } term) more.Add(("term", term));
        if (q.UpTo is { } m) more.Add(("maxprice", m == 0 ? "free" : $"{m}"));
        if (q.Sale) more.Add(("specials", "1"));
        if (q.Order == ShopOrder.Cheapest) more.Add(("sort_by", "Price_ASC"));
        if (q.Tag is { } t) more.Add(("tags", $"{t}"));
        if (Ids(await Web.Json(Results([.. more]), 12, stop).ConfigureAwait(false)) is not { } ids) return null;
        return ids.Length == 0 ? [] : (await Items(ids).ConfigureAwait(false))?.Where(i => i.Shown && !i.Soon).ToArray();
    });

    public static async Task<int[]?> FreeNow() => Ids(await Twice(Results(("maxprice", "free"), ("specials", "1"))).ConfigureAwait(false));

    /// <summary>Steam turns some requests away when many come at once; a moment later it answers.</summary>
    private static async Task<JsonNode?> Twice(string address)
    {
        if (await Web.Json(address, 10).ConfigureAwait(false) is { } first) return first;
        await Task.Delay(1500).ConfigureAwait(false);
        return await Web.Json(address, 10).ConfigureAwait(false);
    }

    [GeneratedRegex("data-ds-appid=\"(\\d{1,9})\"")] private static partial Regex Appid();
    /// <summary>A bundle carries several numbers and is no single game: the pattern skips it.</summary>
    public static int[]? Ids(JsonNode? page) => page.At("results_html").Str() is not { } html ? null
        : [.. Appid().Matches(html).Select(m => int.Parse(m.Groups[1].Value)).Distinct()];

    private static string Common => $"\"context\":{{\"language\":\"{Text.Steam}\",\"country_code\":\"{PriceRegion.Country}\",\"steam_realm\":1}},"
        + "\"data_request\":{\"include_tag_count\":12,\"include_basic_info\":true,\"include_reviews\":true,\"include_platforms\":true,\"include_release\":true,\"include_assets\":true,\"include_all_purchase_options\":true,\"include_supported_languages\":true}";

    public static async Task<ShopItem[]?> Items(int[] ids)
    {
        var all = new List<ShopItem>();
        foreach (var part in ids.Chunk(50))
        {
            var root = await Web.Json(Web.Query("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/",
                ("input_json", $"{{\"ids\":[{string.Join(",", part.Select(i => $"{{\"appid\":{i}}}"))}],{Common}}}"))).ConfigureAwait(false);
            // Steam also says "not now" with an empty answer.
            if (root.At("response", "store_items") is not JsonArray) return all.Count == 0 && ids.Length > 0 ? null : Sorted();
            SteamArt.Remember(root);
            all.AddRange(Parse(root));
        }
        return Sorted();
        ShopItem[] Sorted() => [.. all.OrderBy(i => Array.IndexOf(ids, i.Id))];
    }
    public static Task<ShopItem[]?> One(int id) => Kept($"item {id} {Text.Steam}", () => Items([id]));

    /// <summary>Popular released games that carry every one of the tags.</summary>
    public static Task<ShopItem[]?> Tagged(int[] tags) => Kept($"tags {string.Join(",", tags)} {Text.Steam}", async () =>
    {
        var must = string.Join(",", tags.Select(t => $"{{\"tagids\":[\"{t}\"]}}"));
        var root = await Web.Json(Web.Query("https://api.steampowered.com/IStoreQueryService/Query/v1/",
            ("input_json", $"{{\"query\":{{\"start\":0,\"count\":50,\"sort\":12,\"filters\":{{\"released_only\":true,\"type_filters\":{{\"include_games\":true}},\"tagids_must_match\":[{must}]}}}},{Common}}}"))).ConfigureAwait(false);
        if (root.At("response", "store_items") is not JsonArray) return null;
        SteamArt.Remember(root);
        return Parse(root).Where(i => i.Shown).ToArray();
    });

    private static DateTime? Time(long? unix) => unix is > 0 and < 253402300799 ? DateTimeOffset.FromUnixTimeSeconds(unix.Value).LocalDateTime : null;
    [GeneratedRegex(@"(\d)€")] private static partial Regex Euro();
    /// <summary>"27,99€" as every other store writes it: "27,99 €".</summary>
    private static string? Spaced(string? price) => price is null ? null : Euro().Replace(price, "$1\u00a0€");

    private static int[] Numbers(JsonNode? list) => [.. list.List().Select(n => (int)(n.Int() ?? 0)).Where(n => n > 0).Distinct()];
    public static List<ShopItem> Parse(JsonNode? root)
    {
        var found = new List<ShopItem>();
        foreach (var r in root.At("response", "store_items").List())
        {
            if (r.At("appid").Int() is not { } id || r.At("name").Str() is not { Length: > 0 } name) continue;
            var best = r.At("best_purchase_option");
            var price = Spaced(best.At("formatted_final_price").Str()) is { } text
                ? new Price(text, best.At("final_price_in_cents").Int() ?? 0, Spaced(best.At("formatted_original_price").Str()), (int)(best.At("discount_pct").Int() ?? 0),
                    Time(best.At("active_discounts").List().Select(d => d.At("discount_end_date").Int()).Where(d => d is not null).Min()))
                : null;
            var review = r.At("reviews", "summary_filtered");
            // 3 and 4: Steam's "adult only" kinds. They are never shown without being asked for.
            var adult = r.At("content_descriptorids").List().Any(d => d.Int() is 3 or 4);
            var words = r.At("tags").List().Select(t => (Id: (int)(t.At("tagid").Int() ?? 0), Weight: t.At("weight").Num() ?? 1)).Where(t => t.Id > 0).OrderByDescending(t => t.Weight).ToArray();
            found.Add(new ShopItem
            {
                Id = (int)id, Name = name, Price = price, Free = r.At("is_free").Yes(), Soon = r.At("release", "is_coming_soon").Yes(),
                Released = Time(r.At("release", "steam_release_date").Int()), Rating = review.At("review_score_label").Str() ?? "",
                Positive = (int)(review.At("percent_positive").Int() ?? 0), Reviews = review.At("review_count").Int() ?? 0,
                Summary = WebUtility.HtmlDecode(r.At("basic_info", "short_description").Str() ?? ""), Developer = r.At("basic_info", "developers").List().FirstOrDefault().At("name").Str() ?? "",
                Shown = (r.At("type").Int() ?? 0) == 0 && !adult && (r.At("platforms", "windows") is not { } w || w.Yes()),
                Tags = words.Length > 0 ? [.. words.Select(t => t.Id)] : [.. r.At("tagids").List().Select(t => (int)(t.Int() ?? 0)).Where(t => t > 0)],
                Weights = [.. words.Select(t => t.Weight)], Players = [.. r.At("categories", "supported_player_categoryids").List().Select(t => (int)(t.Int() ?? 0))],
                Header = SteamArt.Address(r, "header"),
                Type = (int)(r.At("type").Int() ?? 0), Adult = adult,
                Features = r.At("categories", "feature_categoryids") is JsonArray f ? Numbers(f) : null,
                // Steam leaves out a zero and a no: a language without a number is English.
                Menus = Spoken(r, "supported"), Voiced = Spoken(r, "full_audio"), Subbed = Spoken(r, "subtitles"),
                // An entry can be a bare number.
                Franchise = r.At("basic_info", "franchises").List().Select(x => x.At("name").Str()).FirstOrDefault(n => !string.IsNullOrEmpty(n)),
                Makers = [.. r.At("basic_info", "developers").List().Concat(r.At("basic_info", "publishers").List()).Select(x => x.At("name").Str()).OfType<string>().Distinct()],
                Demos = [.. r.At("related_items", "demos").List().Select(d => (int)(d.At("appid").Int() ?? 0)).Where(d => d > 0).Distinct()],
                First = new[] { "original_steam_release_date", "original_release_date", "steam_release_date" }.Select(k => Time(r.At("release", k).Int())).Where(d => d is not null).Min()
            });
        }
        return found;

        static int[]? Spoken(JsonNode item, string what) => item.At("supported_languages") is not JsonArray list ? null
            : [.. list.List().Where(l => l.At(what).Yes()).Select(l => (int)(l.At("elanguage").Int() ?? 0)).Distinct()];
    }

    /// <summary>The numbers of games Steam's search finds for a name.</summary>
    public static Task<int[]?> Named(string term) => Kept($"named {term}", async () => Ids(await Twice(Results(("term", term))).ConfigureAwait(false)));

    // MARK: One game

    [GeneratedRegex("<[^>]+>")] private static partial Regex Markup();
    public static Task<Details?> About(int id) => Kept($"about {id} {Text.Steam}", async () =>
    {
        var root = await Web.Json(Web.Query("https://store.steampowered.com/api/appdetails", ("appids", $"{id}"), ("l", Text.Steam), ("cc", PriceRegion.Country))).ConfigureAwait(false);
        return ParseDetails(root.At($"{id}"));
    });
    public static Details? ParseDetails(JsonNode? entry)
    {
        if (!entry.At("success").Yes() || entry.At("data") is not { } d) return null;
        return new Details(WebUtility.HtmlDecode(Markup().Replace(d.At("short_description").Str() ?? "", "")),
            [.. d.At("genres").List().Select(g => g.At("description").Str() ?? "").Where(g => g != "")],
            [.. d.At("screenshots").List().Select(s => (s.At("path_thumbnail").Str() ?? "", s.At("path_full").Str() ?? "")).Where(s => Web.Https(s.Item1) && Web.Https(s.Item2))],
            d.At("release_date", "date").Str() ?? "", [.. d.At("developers").List().Select(x => x.Str() ?? "")],
            // Steam names it the same in every language.
            d.At("categories").List().Any(c => c.At("description").Str()?.Contains("Workshop", StringComparison.OrdinalIgnoreCase) == true), Numbers(d.At("dlc")));
    }

    public static Task<NewsItem[]?> News(int id) => Kept($"news {id}", async () =>
        ParseNews(await Web.Json($"https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid={id}&count=8&maxlength=0&feeds=steam_community_announcements").ConfigureAwait(false), id));
    [GeneratedRegex(@"\[img[^\]]*\].*?\[/img\]|\[previewyoutube[^\]]*\].*?\[/previewyoutube\]|\[video[^\]]*\].*?\[/video\]|\{STEAM_CLAN_IMAGE\}\S*|\[/?[a-z0-9*]+(?:[=\s][^\]]*)?\]|ː\w+ː", RegexOptions.Singleline | RegexOptions.IgnoreCase)] private static partial Regex Bracket();
    [GeneratedRegex(@"\s+")] private static partial Regex Space();
    public static NewsItem[]? ParseNews(JsonNode? root, int id) => root.At("appnews", "newsitems") is not JsonArray list ? null
        : [.. list.List().Where(i => i.At("gid").Str() is not null && i.At("title").Str() is { Length: > 0 }).Select(i => new NewsItem(i.At("gid").Str()!, i.At("title").Str()!.Trim(), Time(i.At("date").Int()) ?? DateTime.MinValue,
            i.At("tags").List().Any(t => t.Str() == "patchnotes"), Space().Replace(WebUtility.HtmlDecode(Bracket().Replace(Short(i.At("contents").Str() ?? ""), " ")), " ").Trim(),
            $"https://store.steampowered.com/news/app/{id}/view/{i.At("gid").Str()}")).OrderByDescending(n => n.Date)];

    /// <summary>The page shows a few lines: whole posts would only cost time.</summary>
    private static string Short(string s) => s.Length > 8000 ? s[..8000] : s;

    /// <summary>The game of another store on Steam, only with an equal name: a near miss would show a stranger's picture.</summary>
    public static async Task<int?> Twin(string name)
    {
        var root = await Web.Json(Web.Query("https://store.steampowered.com/api/storesearch/", ("term", name), ("l", "english"), ("cc", "US")), 12).ConfigureAwait(false);
        if (root.At("items") is not JsonArray) return null;
        var plain = Text.Plain(name);
        return (int)(root.At("items").List().FirstOrDefault(i => Text.Plain(i.At("name").Str() ?? "") == plain && plain != "").At("id").Int() ?? 0);
    }

    // MARK: Achievements

    /// <summary>`own`: only an answer that tells what the person has counts; Steam keeping that back is no "none".</summary>
    public static async Task<Achievement[]?> Achievements(int id, bool own = false)
    {
        var all = await Web.Json(Web.Query("https://api.steampowered.com/IPlayerService/GetGameAchievements/v1/", ("appid", $"{id}"), ("language", Text.Steam))).ConfigureAwait(false);
        if (all is null) return null;
        JsonNode? mine = null;
        if (await SteamAccount.Token().ConfigureAwait(false) is { } t)
            mine = await SteamAccount.Asked("IPlayerService/GetUserAchievements", ("steamid", Settings.Now.SteamId), ("appid", $"{id}")).ConfigureAwait(false);
        var list = ParseAchievements(all, mine, id);
        return own && mine is null && list.Length > 0 ? null : list;
    }
    public sealed record Compared(Achievement Item, bool Mine, bool Theirs);
    /// <summary>Both players' achievements in one game. null: Steam does not hand them out.</summary>
    public static async Task<Compared[]?> Compare(int id, string friend)
    {
        if (await SteamAccount.Token().ConfigureAwait(false) is not { } t) return null;
        var me = Settings.Now.SteamId;
        Task<JsonNode?> Of(string who) => SteamAccount.Asked("IPlayerService/GetUserAchievements", ("steamid", who), ("appid", $"{id}"));
        var all = Web.Json(Web.Query("https://api.steampowered.com/IPlayerService/GetGameAchievements/v1/", ("appid", $"{id}"), ("language", Text.Steam))); var mine = Of(me); var theirs = Of(friend);
        await Task.WhenAll(all, mine, theirs).ConfigureAwait(false);
        return all.Result is null || mine.Result is null || theirs.Result is null || Settings.Now.SteamId != me ? null : ParseCompared(all.Result, mine.Result, theirs.Result, id);
    }
    /// <summary>First what one of the two is missing, then what both have, then what nobody has yet.</summary>
    public static Compared[] ParseCompared(JsonNode? all, JsonNode? mine, JsonNode? theirs, int id)
    {
        HashSet<long> Has(JsonNode? n) => [.. n.At("response", "achievements").List().Where(a => a.At("unlocked").Yes()).Select(a => a.At("internal_key").Int() ?? 0)];
        HashSet<long> me = Has(mine), them = Has(theirs);
        return [.. all.At("response", "achievements").List().Where(a => !a.At("archived").Yes()).Select(a =>
        {
            var key = a.At("internal_key").Int() ?? 0; bool m = me.Contains(key), o = them.Contains(key); var icon = a.At("icon").Str();
            return new Compared(new Achievement(a.At("localized_name").Str() ?? "", a.At("hidden").Yes() && !m ? Text.L("Geheim", "Secret") : a.At("localized_desc").Str() ?? "",
                string.IsNullOrEmpty(icon) ? null : $"https://shared.fastly.steamstatic.com/community_assets/images/apps/{id}/{icon}", a.At("player_percent_unlocked").Num() ?? 0, m, null), m, o);
        }).OrderBy(c => c.Mine != c.Theirs ? 0 : c.Mine ? 1 : 2).ThenByDescending(c => c.Item.Share)];
    }

    /// <summary>The user's own first, newest on top; then the ones most players have: those are next in reach.</summary>
    public static Achievement[] ParseAchievements(JsonNode? all, JsonNode? mine, int id)
    {
        // Steam leaves out a zero, so a missing key is number 0.
        var own = mine.At("response", "achievements").List().Where(a => a.At("unlocked").Yes()).GroupBy(a => a.At("internal_key").Int() ?? 0).ToDictionary(g => g.Key, g => Time(g.First().At("unlock_time").Int()));
        return [.. all.At("response", "achievements").List().Where(a => !a.At("archived").Yes()).Select(a =>
        {
            var has = own.TryGetValue(a.At("internal_key").Int() ?? 0, out var when);
            var icon = a.At(has || mine is null ? "icon" : "icon_gray").Str();
            return new Achievement(a.At("localized_name").Str() ?? "", a.At("hidden").Yes() && !has ? Text.L("Geheim", "Secret") : a.At("localized_desc").Str() ?? "",
                string.IsNullOrEmpty(icon) ? null : $"https://shared.fastly.steamstatic.com/community_assets/images/apps/{id}/{icon}", a.At("player_percent_unlocked").Num() ?? 0, has, when, a.At("hidden").Yes());
        }).OrderByDescending(a => a.Unlocked).ThenByDescending(a => a.When ?? DateTime.MinValue).ThenByDescending(a => a.Share)];
    }
}

/// <summary>Where a game's pictures are. Newer games keep them under names that only Steam knows, so it is asked, a row at a time.</summary>
public static class SteamArt
{
    public sealed record Links(string? Hero, string? Header, string? Portrait, DateTime At);
    private static readonly ConcurrentDictionary<int, Links> known = new(Paths.Load<Dictionary<int, Links>>(Paths.File("art.json")) ?? []);
    private static readonly Dictionary<int, TaskCompletionSource> waiting = [];
    private static bool saving;

    public static string? Address(JsonNode? item, string key) => item.At("assets", key).Str() is { } file && item.At("assets", "asset_url_format").Str() is { } form
        ? "https://shared.akamai.steamstatic.com/store_item_assets/" + form.Replace("${FILENAME}", file) : null;
    private static string Old(int id, string file) => $"https://cdn.cloudflare.steamstatic.com/steam/apps/{id}/{file}";

    public static void Remember(JsonNode? root)
    {
        foreach (var i in root.At("response", "store_items").List())
            if (i.At("appid").Int() is { } id && i.At("assets") is not null)
                known[(int)id] = new(Address(i, "library_hero"), Address(i, "header"), Address(i, "library_capsule_2x") ?? Address(i, "library_capsule"), DateTime.UtcNow);
        if (saving) return;
        saving = true;
        _ = Task.Delay(4000).ContinueWith(_ => { saving = false; Paths.Save(Paths.File("art.json"), known.ToDictionary()); });
    }
    public static void Forget() => known.Clear();

    private static async Task Know(int id)
    {
        if (known.TryGetValue(id, out var k) && DateTime.UtcNow - k.At < TimeSpan.FromDays(7)) return;
        TaskCompletionSource mine;
        var first = false;
        lock (waiting)
        {
            first = waiting.Count == 0;
            if (!waiting.TryGetValue(id, out mine!)) waiting[id] = mine = new(TaskCreationOptions.RunContinuationsAsynchronously);
        }
        if (first) _ = Task.Run(async () =>
        {
            await Task.Delay(25).ConfigureAwait(false);   // the rest of the row asks too
            Dictionary<int, TaskCompletionSource> batch;
            lock (waiting) { batch = new(waiting); waiting.Clear(); }
            foreach (var part in batch.Keys.Chunk(50))
            {
                try
                {
                    var root = await Web.Json(Web.Query("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/",
                        ("input_json", $"{{\"ids\":[{string.Join(",", part.Select(i => $"{{\"appid\":{i}}}"))}],\"context\":{{\"language\":\"english\",\"country_code\":\"US\"}},\"data_request\":{{\"include_assets\":true}}}}"))).ConfigureAwait(false);
                    if (root.At("response", "store_items") is JsonArray)
                    {
                        Remember(root);
                        // Steam does not list these: what is known stays, and is not asked for again at once.
                        foreach (var i in part) if (!known.TryGetValue(i, out var k) || DateTime.UtcNow - k.At >= TimeSpan.FromDays(7)) known[i] = new(k?.Hero, k?.Header, k?.Portrait, DateTime.UtcNow);
                    }
                }
                catch (Exception e) { Log.Write("art", e.GetType().Name); }
                finally { foreach (var i in part) batch[i].TrySetResult(); }   // nobody may wait for ever
            }
        });
        await mine.Task.ConfigureAwait(false);
    }

    public static async Task<string[]> Portrait(int id) { await Know(id).ConfigureAwait(false); return List(known.GetValueOrDefault(id)?.Portrait, Old(id, "library_600x900_2x.jpg"), Old(id, "library_600x900.jpg")); }
    public static async Task<string[]> Hero(int id) { await Know(id).ConfigureAwait(false); return List(known.GetValueOrDefault(id)?.Hero, Old(id, "library_hero.jpg")); }
    public static async Task<string[]> Header(int id) { await Know(id).ConfigureAwait(false); return List(known.GetValueOrDefault(id)?.Header, Old(id, "header.jpg")); }
    public static string Logo(int id) => Old(id, "logo.png");
    private static string[] List(params string?[] all) => [.. all.OfType<string>().Distinct()];
}
