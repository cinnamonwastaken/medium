using System.Net;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Medium;

/// <summary>One thing players made for a game, from Steam's Workshop.</summary>
/// <param name="Liked">How players voted, 0...100; null: too few did.</param>
/// <param name="NeedsOthers">It needs others of the Workshop; Steam takes them along.</param>
public sealed record WorkshopItem(string Id, string Title, string Words, string? Picture, long Subscribers, long Bytes, DateTime? Updated, string[] Tags, int? Liked, bool NeedsOthers)
{
    /// <summary>Steam's own page of it: comments, reports, the maker.</summary>
    public string Page => $"https://steamcommunity.com/sharedfiles/filedetails/?id={Id}";
}

/// <summary>
/// Steam's Workshop of one game: look, search, subscribe. Steam itself downloads what is subscribed to. Steam documents
/// the questions but not Subscribe, so that one may stop working. The same rules in launcher/…/Model/Workshop.swift.
/// </summary>
public static partial class Workshop
{
    public enum Order { Popular, New, Best, Mine }
    public const int PerPage = 30;

    public static async Task<(List<WorkshopItem> Items, int Total)?> Page(int app, Order order, string search, int number)
    {
        var q = Asked(app, number, PerPage);
        search = search.Trim();
        // 0 best voted, 1 newest, 3 liked lately, 12 by words.
        q.Add(("query_type", search != "" ? "12" : order == Order.New ? "1" : order == Order.Best ? "0" : "3"));
        if (search != "") q.Add(("search_text", search)); else if (order == Order.Popular) q.Add(("days", "30"));
        for (var i = 0; i < hidden.Length; i++) q.Add(($"excluded_content_descriptors[{i}]", $"{hidden[i]}"));
        return await SteamAccount.Asked("IPublishedFileService/QueryFiles", [.. q]).ConfigureAwait(false) is { } root ? Parse(root) : null;
    }
    /// <summary>What the user subscribed to for this game, up to 500; null: no answer.</summary>
    public static async Task<List<WorkshopItem>?> Mine(int app)
    {
        if (SteamAccount.User is not { } me) return null;
        var all = new List<WorkshopItem>();
        for (var n = 1; n <= 5; n++)
        {
            var q = Asked(app, n, 100); q.Add(("type", "mysubscriptions")); q.Add(("steamid", me));
            if (await SteamAccount.Asked("IPublishedFileService/GetUserFiles", [.. q]).ConfigureAwait(false) is not { } root) return null;
            var (items, total) = Parse(root, true);
            all.AddRange(items);
            if (items.Count == 0 || n * 100 >= total) break;
        }
        return all;
    }
    public static Task<bool> Subscribe(string id, int app, bool on)
    {
        var form = new Dictionary<string, string> { ["publishedfileid"] = id, ["list_type"] = "1", ["appid"] = $"{app}", ["notify_client"] = "1" };
        if (on) form["include_dependencies"] = "1";
        return SteamAccount.Told($"IPublishedFileService/{(on ? "Subscribe" : "Unsubscribe")}", form);
    }

    private static List<(string, string)> Asked(int app, int number, int size) =>
    [
        ("appid", $"{app}"), ("page", $"{number}"), ("numperpage", $"{size}"), ("filetype", "0"), ("return_vote_data", "1"), ("return_tags", "1"), ("return_children", "1"),
        ("return_details", "1"), ("return_short_description", "0"), ("strip_description_bbcode", "1"), ("language", Text.L("1", "0"))
    ];
    /// <summary>Nudity and what is for adults only (1, 3, 4 in Steam's list) stay on Steam's own page, which asks for the age.</summary>
    private static readonly int[] hidden = [1, 3, 4];

    /// <param name="all">Nothing is left out: the user has it already and must be able to end it.</param>
    public static (List<WorkshopItem> Items, int Total) Parse(JsonNode? root, bool all = false)
    {
        var items = new List<WorkshopItem>();
        foreach (var d in root.At("response", "publishedfiledetails").List())
        {
            if (d.At("publishedfileid").Str() is not { } id || !ulong.TryParse(id, out _) || (d.At("result").Int() ?? 1) != 1 || d.At("title").Str() is not { Length: > 0 } title) continue;
            if (!all && (d.At("banned").Yes() || d.At("content_descriptorids").List().Any(c => c.Int() is { } n && hidden.Contains((int)n)))) continue;
            long up = d.At("vote_data", "votes_up").Int() ?? 0, down = d.At("vote_data", "votes_down").Int() ?? 0;
            items.Add(new(id, title, Plain(d.At("file_description").Str() ?? d.At("short_description").Str() ?? ""), Picture(d.At("preview_url").Str()),
                d.At("subscriptions").Int() ?? 0, d.At("file_size").Int() ?? 0,
                d.At("time_updated").Int() is > 0 and < 253402300799 and var t ? DateTimeOffset.FromUnixTimeSeconds(t).LocalDateTime : null,
                [.. d.At("tags").List().Select(x => x.At("display_name").Str() ?? x.At("tag").Str() ?? "").Where(x => x != "")],
                up + down >= 10 ? (int)Math.Round((double)up / (up + down) * 100, MidpointRounding.AwayFromZero) : null, d.At("num_children").Int() > 0));
        }
        return (items, (int)(root.At("response", "total").Int() ?? items.Count));
    }
    /// <summary>Only from Steam's own picture servers, and no larger than a card needs.</summary>
    public static string? Picture(string? address)
    {
        if (!Uri.TryCreate(address, UriKind.Absolute, out var u) || u.Scheme != "https") return null;
        if (u.Host == "steamuserimages-a.akamaihd.net" || u.Host.EndsWith(".steamstatic.com", StringComparison.Ordinal)) return address;
        return u.Host.EndsWith(".steamusercontent.com", StringComparison.Ordinal) ? u.GetLeftPart(UriPartial.Path) + "?imw=640&ima=fit&impolicy=Letterbox&letterbox=false" : null;
    }
    /// <summary>Steam's marks for bold, lists and links that are still in the text go; the words stay.</summary>
    public static string Plain(string s)
    {
        s = Pictures().Replace(s.Replace("\r\n", "\n").Replace('\r', '\n'), "");
        s = Marks().Replace(Ends().Replace(Points().Replace(s, "\n• "), "\n"), "");
        s = Gaps().Replace(Before().Replace(s, "\n•"), "\n\n").Trim();
        return s.Length > 6000 ? s[..6000] : s;
    }
    [GeneratedRegex(@"\[(img|previewyoutube)[^\]]*\].*?\[/(img|previewyoutube)\]", RegexOptions.Singleline | RegexOptions.IgnoreCase)] private static partial Regex Pictures();
    [GeneratedRegex(@"\s*\[\*\]\s*")] private static partial Regex Points();
    [GeneratedRegex(@"\[/(list|olist|h[1-6])\]", RegexOptions.IgnoreCase)] private static partial Regex Ends();
    [GeneratedRegex(@"\[/?[a-zA-Z][a-zA-Z0-9]*(=[^\]]*)?\]")] private static partial Regex Marks();
    [GeneratedRegex(@"\s*\n\s*•")] private static partial Regex Before();
    [GeneratedRegex(@"\n\s*\n\s*\n+")] private static partial Regex Gaps();
}
