using System.Net;
using System.Text.Json.Nodes;

namespace Medium;

/// <summary>
/// Steam's sign-in by QR code: Medium shows a code, the user approves it in Steam's own mobile app.
/// No password ever passes through Medium; the tokens are kept encrypted by Windows.
/// </summary>
public static class SteamAccount
{
    public sealed record Session(string Client, string Request, string Challenge, double Interval);
    public enum State { Waiting, Scanned, NewCode, Approved, Expired, Offline, Refused, NotKept }
    private const string Service = "https://api.steampowered.com/IAuthenticationService/";

    /// <summary>A file Windows cannot open again (copied from another PC, damaged) is no sign-in: Medium offers a new one.</summary>
    public static bool SignedIn => Secrets.Read("steam-refresh") is not null;
    /// <summary>Also without a sign-in: the account Steam uses on this PC.</summary>
    public static string? User => Settings.Now.SteamId is { Length: > 0 } s ? s : null;

    private static async Task<(JsonNode? Answer, State Failed)> Call(string method, Dictionary<string, string> form)
    {
        var (status, body, raw) = await Web.Post(Service + method + "/v1/", form).ConfigureAwait(false);
        using var _ = raw;
        if (status is null || (int)status >= 500 || status == HttpStatusCode.TooManyRequests) return (null, State.Offline);
        var result = raw!.Headers.TryGetValues("x-eresult", out var v) ? v.First() : "1";
        if (result is "9" or "27") return (null, State.Expired);
        return status == HttpStatusCode.OK && result == "1" ? (body.At("response"), State.Waiting) : (null, State.Refused);
    }

    public static async Task<(Session? Session, State Failed)> Begin()
    {
        var (r, failed) = await Call("BeginAuthSessionViaQR", new() { ["device_friendly_name"] = "Medium (Windows)", ["platform_type"] = "2" }).ConfigureAwait(false);
        return r.At("client_id").Str() is { } c && r.At("request_id").Str() is { } q && r.At("challenge_url").Str() is { } u
            ? (new(c, q, u, r.At("interval").Num() ?? 5), State.Waiting) : (null, failed == State.Waiting ? State.Refused : failed);
    }

    public static async Task<(State State, string? Code, string? Client)> Poll(Session s)
    {
        var (r, failed) = await Call("PollAuthSessionStatus", new() { ["client_id"] = s.Client, ["request_id"] = s.Request }).ConfigureAwait(false);
        if (r is null) return (failed == State.Waiting ? State.Waiting : failed, null, null);
        if (r.At("refresh_token").Str() is { Length: > 0 } refresh && r.At("access_token").Str() is { Length: > 0 } access)
        {
            Secrets.Write("steam-refresh", refresh);
            Secrets.Write("steam-access", access);
            if (Secrets.Read("steam-refresh") != refresh) return (State.NotKept, null, null);
            Settings.Now.SteamId = Subject(access) ?? "";
            Settings.Now.SteamAccount = r.At("account_name").Str() ?? "";
            Settings.Save(false);   // not on the window's thread here: the dialog tells the pages
            return (State.Approved, null, null);
        }
        if (r.At("new_challenge_url").Str() is { Length: > 0 } fresh) return (State.NewCode, fresh, r.At("new_client_id").Str());
        return (r.At("had_remote_interaction").Yes() ? State.Scanned : State.Waiting, null, null);
    }

    public static void SignOut()
    {
        spare.Clear();
        Secrets.Write("steam-refresh", null);
        Secrets.Write("steam-access", null);
        Settings.Now.SteamId = Settings.Now.SteamAccount = "";
        DropOwned(); RefundClock.Now.Forget(); AlmostStore.Now.Forget(); WishPage.Forget(); FriendsPage.Forget(); ShopWeb.Forget();
        Settings.Save();
    }

    private static void DropOwned() { try { File.Delete(Paths.File("steam-owned.json")); File.Delete(Paths.File("steam-family.json")); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("steam", e.Message); } }

    private static readonly SemaphoreSlim one = new(1);
    /// <summary>A valid access token, renewed when it is about to end; null without a sign-in or a connection.</summary>
    public static async Task<string?> Token()
    {
        if (!SignedIn) return null;
        await one.WaitAsync().ConfigureAwait(false);
        try
        {
            if (Secrets.Read("steam-access") is { } a && Expiry(a) > DateTime.UtcNow.AddMinutes(5)) return a;
            if (Secrets.Read("steam-refresh") is not { } refresh || Subject(refresh) is not { } id) return null;
            if (Expiry(refresh) is var end && end != DateTime.MinValue && end < DateTime.UtcNow)
            {
                // Run out for good: only a new sign-in helps, so Medium offers one instead of claiming to be connected.
                Log.Write("steam", "the sign-in has run out");
                Secrets.Write("steam-refresh", null); Secrets.Write("steam-access", null); DropOwned();
                return null;
            }
            var (r, _) = await Call("GenerateAccessTokenForApp", new() { ["refresh_token"] = refresh, ["steamid"] = id }).ConfigureAwait(false);
            var token = r.At("access_token").Str() ?? await Renew(refresh, id).ConfigureAwait(false);
            if (Secrets.Read("steam-refresh") != refresh) return null;   // signed out in the meantime
            if (token is not null) Secrets.Write("steam-access", token);
            return token;
        }
        finally { one.Release(); }
    }

    /// <summary>What store.steampowered.com does when its session ends: a one-time ticket becomes a new token. Without the page's name in `Origin` Steam refuses every such question with 403.</summary>
    private static async Task<string?> Renew(string refresh, string id, string site = "https://store.steampowered.com/")
    {
        var (_, r, raw) = await Web.Post("https://login.steampowered.com/jwt/ajaxrefresh", new() { ["redir"] = site }, $"steamRefresh_steam={id}%7C%7C{refresh}", site).ConfigureAwait(false);
        raw?.Dispose();
        var ticket = Refreshed(r);
        if (ticket is null)
        {
            // The way a fresh sign-in on the web ends; it takes the same long-lived token.
            var session = Convert.ToHexStringLower(System.Security.Cryptography.RandomNumberGenerator.GetBytes(12));
            var (_, s, raw2) = await Web.Post("https://login.steampowered.com/jwt/finalizelogin", new() { ["nonce"] = refresh, ["sessionid"] = session, ["redir"] = site }, page: site).ConfigureAwait(false);
            raw2?.Dispose();
            ticket = SignedInAt(s, site);
        }
        if (ticket is not { } go) { Log.Write("steam", "the sign-in could not be renewed"); return null; }
        var (_, _, answer) = await Web.Post(go.Address, go.Form, page: site).ConfigureAwait(false);
        using var __ = answer;
        if (answer is null || !answer.Headers.TryGetValues("Set-Cookie", out var cookies)) return null;
        var token = cookies.FirstOrDefault(c => c.StartsWith("steamLoginSecure="))?.Split(';')[0]["steamLoginSecure=".Length..];
        token = token is null ? null : Uri.UnescapeDataString(token).Split("||").Last();
        return token is not null && Subject(token) == id ? token : null;
    }

    /// <summary>Tickets only go to Steam's own addresses.</summary>
    private static Uri? OfSteam(string? address) => Uri.TryCreate(address, UriKind.Absolute, out var u) && u.Scheme == "https"
        && (u.Host is "steampowered.com" or "steamcommunity.com" || u.Host.EndsWith(".steampowered.com")) ? u : null;
    public static (string Address, Dictionary<string, string> Form)? Refreshed(JsonNode? r) => r.At("success").Yes() && OfSteam(r.At("login_url").Str()) is { } u
        ? (u.AbsoluteUri, new[] { "steamID", "nonce", "redir", "auth" }.Where(k => r.At(k).Str() is not null).ToDictionary(k => k, k => r.At(k).Str()!)) : null;
    public static (string Address, Dictionary<string, string> Form)? SignedInAt(JsonNode? r, string site)
    {
        if (r.At("steamID").Str() is not { } id) return null;
        foreach (var t in r.At("transfer_info").List())
            if (OfSteam(t.At("url").Str()) is { } u && u.Host == new Uri(site).Host && t.At("params", "nonce").Str() is { } nonce)
                return (u.AbsoluteUri, new() { ["steamID"] = id, ["nonce"] = nonce, ["auth"] = t.At("params", "auth").Str() ?? "" });
        return null;
    }

    /// <summary>Tokens of Steam's own pages, for questions Steam does not answer to a program's sign-in. In memory only, asked for once in ten minutes at most.</summary>
    private static readonly System.Collections.Concurrent.ConcurrentDictionary<string, (string? Token, DateTime Asked)> spare = new();
    /// <summary>The short-lived sign-in for one of Steam's own pages; null: not signed in, or Steam says no.</summary>
    public static Task<string?> SiteToken(string site) => Spare(site);
    private static async Task<string?> Spare(string site)
    {
        if (spare.TryGetValue(site, out var had) && (had.Token is { } t ? Expiry(t) > DateTime.UtcNow.AddMinutes(5) : had.Asked > DateTime.UtcNow.AddMinutes(-10))) return had.Token;
        if (Secrets.Read("steam-refresh") is not { } refresh || Subject(refresh) is not { } id) return null;
        var fresh = await Renew(refresh, id, site).ConfigureAwait(false);
        if (Secrets.Read("steam-refresh") != refresh) return null;   // signed out in the meantime
        spare[site] = (fresh, DateTime.UtcNow);
        return fresh;
    }
    /// <summary>Asks Steam with the sign-in; refused, once more with the tokens of its shop and its community. null = no answer.</summary>
    internal static async Task<JsonNode?> Asked(string method, params (string, string)[] items)
    {
#if DEBUG
        if (Shots.Answer?.Invoke(method) is { } made) return made;
#endif
        if (await Token().ConfigureAwait(false) is not { } first) return null;
        async Task<(JsonNode? Body, bool Refused)> With(string token) => await Web.Answer(Web.Query($"https://api.steampowered.com/{method}/v1/", [("access_token", token), .. items]), 40).ConfigureAwait(false);
        var a = await With(first).ConfigureAwait(false);
        foreach (var site in new[] { "https://store.steampowered.com/", "https://steamcommunity.com/" })
        {
            if (!a.Refused) break;
            if (await Spare(site).ConfigureAwait(false) is { } other && other != first) a = await With(other).ConfigureAwait(false);
        }
        if (a.Body is null) Log.Write("steam", $"{method}: {(a.Refused ? "refused" : "no answer")}");
        return a.Body;
    }

    /// <summary>Changes something in the user's account, with the same second tries as a question. true: Steam took it.</summary>
    internal static async Task<bool> Told(string method, Dictionary<string, string> form)
    {
        if (await Token().ConfigureAwait(false) is not { } first) return false;
        async Task<(bool Done, bool Refused)> With(string token)
        {
            var (status, _, raw) = await Web.Post(Web.Query($"https://api.steampowered.com/{method}/v1/", ("access_token", token)), form).ConfigureAwait(false);
            using (raw)
            {
                // Steam says 200 also when it refuses; the result stands in a header.
                var result = raw is not null && raw.Headers.TryGetValues("x-eresult", out var r) ? r.FirstOrDefault() : "1";
                return (status == System.Net.HttpStatusCode.OK && result == "1", status is System.Net.HttpStatusCode.Unauthorized or System.Net.HttpStatusCode.Forbidden);
            }
        }
        var a = await With(first).ConfigureAwait(false);
        foreach (var site in new[] { "https://store.steampowered.com/", "https://steamcommunity.com/" })
        {
            if (!a.Refused) break;
            if (await Spare(site).ConfigureAwait(false) is { } other && other != first) a = await With(other).ConfigureAwait(false);
        }
        if (!a.Done) Log.Write("steam", $"{method}: refused");
        return a.Done;
    }

    // The tokens' own claims; whether they are genuine is Steam's business.
    private static JsonNode? Claims(string token)
    {
        var parts = token.Split('.');
        if (parts.Length < 2) return null;
        var b = parts[1].Replace('-', '+').Replace('_', '/');
        try { return Json.Parse(Convert.FromBase64String(b + new string('=', (4 - b.Length % 4) % 4))); } catch (FormatException) { return null; }
    }
    public static string? Subject(string token) => Claims(token).At("sub").Str();
    public static DateTime Expiry(string token) => Claims(token).At("exp").Int() is { } t ? DateTimeOffset.FromUnixTimeSeconds(t).UtcDateTime : DateTime.MinValue;

    /// <summary>Every game of the account; null = no answer.</summary>
    public static async Task<List<Game>?> Owned()
    {
        if (User is not { } id) return null;
        return ParseOwned(await Asked("IPlayerService/GetOwnedGames", ("steamid", id),
            ("include_appinfo", "1"), ("include_played_free_games", "1"), ("skip_unvetted_apps", "0"), ("format", "json")).ConfigureAwait(false));
    }
    public static List<Game>? ParseOwned(JsonNode? root) => root.At("response", "games") is not JsonArray list ? null
        : [.. list.List().Where(g => g.At("appid").Int() > 0 && g.At("name").Str() is { Length: > 0 }).Select(g => new Game
        {
            Id = $"steam:{g.At("appid").Int()}", SteamId = (int)g.At("appid").Int()!, Name = g.At("name").Str()!, Store = Store.Steam,
            Minutes = (int)(g.At("playtime_forever").Int() ?? 0), Link = $"steam://rungameid/{g.At("appid").Int()}",
            LastPlayed = g.At("rtime_last_played").Int() is > 86400 and < 253402300799 and var s ? DateTimeOffset.FromUnixTimeSeconds(s).LocalDateTime : null
        })];

    /// <summary>What others of the user's Steam family own and lend them; empty without a family, null = no answer.</summary>
    public static async Task<List<Game>?> Family()
    {
        if (User is not { } id) return null;
        var home = await Asked("IFamilyGroupsService/GetFamilyGroupForUser", ("steamid", id)).ConfigureAwait(false);
        if (home.At("response") is null) return null;
        InFamily = ParseFamily(home) is not null;
        if (ParseFamily(home) is not { } group) return [];
        return ParseFamilyGames(await Asked("IFamilyGroupsService/GetSharedLibraryApps", ("family_groupid", group), ("steamid", id),
            ("include_own", "false"), ("include_excluded", "false"), ("include_non_games", "false"), ("language", Text.L("german", "english"))).ConfigureAwait(false), id);
    }
    /// <summary>What Steam said last; null: not asked yet, or no answer.</summary>
    public static bool? InFamily { get; private set; }
    public static string? ParseFamily(JsonNode? root) => ulong.TryParse(root.At("response", "family_groupid").Str(), out var g) && g > 0 ? $"{g}" : null;
    /// <summary>No times: Steam does not say whose they are.</summary>
    public static List<Game>? ParseFamilyGames(JsonNode? root, string me) => root.At("response") is null ? null
        : [.. root.At("response", "apps").List().Where(a => a.At("appid").Int() > 0 && a.At("name").Str() is { Length: > 0 } && (a.At("exclude_reason").Int() ?? 0) == 0 && (a.At("app_type").Int() ?? 1) == 1
            && a.At("owner_steamids").List().All(o => o.Str() != me)).Select(a => new Game
        {
            Id = $"steam:{a.At("appid").Int()}", SteamId = (int)a.At("appid").Int()!, Name = a.At("name").Str()!, Store = Store.Steam, Shared = true, Link = $"steam://rungameid/{a.At("appid").Int()}"
        })];

    /// <summary>State: 0 playing, 1 online, 2 away, 3 offline.</summary>
    public sealed record Friend(string Id, string Name, int State, string? Avatar, string? Game, long? App, long Seen)
    {
        public string Note => State switch
        {
            0 => Game ?? Text.L("Spielt gerade", "Playing"), 1 => "Online", 2 => Text.L("Abwesend", "Away"),
            _ => Seen is > 86400 and < 253402300799 ? Text.Last(DateTimeOffset.FromUnixTimeSeconds(Seen).LocalDateTime, DateTime.Now) : "Offline"
        };
    }
    /// <summary>Who plays first, then who is online, then by when they were last seen.</summary>
    public static async Task<List<Friend>?> Friends()
    {
        var who = User;
        var root = await Asked("IFriendsListService/GetFriendsList").ConfigureAwait(false);
        if (root is null) return null;
        var all = new List<Friend>();
        // Relationship 3 is a friend; the others are requests, ignored and blocked people.
        foreach (var part in root.At("response", "friendslist", "friends").List().Where(f => f.At("efriendrelationship").Int() == 3).Select(f => f.At("ulfriendid").Str()).OfType<string>().Chunk(50))
            all.AddRange(ParseFriends(await Asked("IPlayerService/GetPlayerLinkDetails", [.. part.Select((id, n) => ($"steamids[{n}]", id))]).ConfigureAwait(false)));
        if (!SignedIn || User != who) return null;   // signed out or another account while Steam was answering
        return [.. all.OrderBy(f => f.State).ThenByDescending(f => f.State == 3 ? f.Seen : 0).ThenBy(f => f.Name, StringComparer.CurrentCultureIgnoreCase)];
    }
    public static List<Friend> ParseFriends(JsonNode? root) => [.. root.At("response", "accounts").List().Where(a => a.At("public_data", "steamid").Str() is not null && a.At("public_data", "persona_name").Str() is not null).Select(a =>
    {
        var state = a.At("private_data", "persona_state").Int() ?? 0;
        // The lower 24 bits are the game; the rest marks mods and games added by hand.
        long? app = ulong.TryParse(a.At("private_data", "game_id").Str(), out var g) && g is > 0 and < 1 << 24 ? (long)g : null;
        var name = a.At("private_data", "game_extra_info").Str() is { Length: > 0 } n ? n : null;
        string? avatar = null;
        if (a.At("public_data", "sha_digest_avatar").Str() is { } b) { var d = new byte[20]; if (Convert.TryFromBase64String(b, d, out var got) && got == 20 && d.Any(x => x != 0)) avatar = $"https://avatars.fastly.steamstatic.com/{Convert.ToHexStringLower(d)}_full.jpg"; }
        return new Friend(a.At("public_data", "steamid").Str()!, a.At("public_data", "persona_name").Str()!, name is not null || app is not null ? 0 : state == 0 ? 3 : state is 3 or 4 ? 2 : 1, avatar, name, app,
            a.At("private_data", "last_seen_online").Int() ?? a.At("private_data", "last_logoff_time").Int() ?? 0);
    })];

    public sealed record Played(int Id, string Name, int Minutes, int Recent);
    /// <summary>Games: most played first; null when the friend keeps them to themselves.</summary>
    public sealed record Profile(int? Level, List<Played>? Games);
    public sealed record SharedGame(Game Game, int Mine, int Theirs);
    /// <summary>null: Steam could not be asked, which is not the same as a friend who shows no games.</summary>
    public static async Task<Profile?> ProfileOf(string id)
    {
        var who = User;
        var level = Asked("IPlayerService/GetSteamLevel", ("steamid", id));
        var games = await Asked("IPlayerService/GetOwnedGames", ("steamid", id), ("include_appinfo", "1"), ("include_played_free_games", "1"), ("skip_unvetted_apps", "0"), ("format", "json")).ConfigureAwait(false);
        var up = await level.ConfigureAwait(false);
        return games is null || !SignedIn || User != who ? null : new((int?)up.At("response", "player_level").Int(), ParseGames(games));
    }
    public static List<Played>? ParseGames(JsonNode? root) => root.At("response", "games") is not JsonArray list ? null
        : [.. list.List().Where(g => g.At("appid").Int() > 0).Select(g => new Played((int)g.At("appid").Int()!, g.At("name").Str() ?? $"App {g.At("appid").Int()}", (int)(g.At("playtime_forever").Int() ?? 0), (int)(g.At("playtime_2weeks").Int() ?? 0)))
            .OrderByDescending(g => g.Minutes).ThenBy(g => g.Name, StringComparer.CurrentCultureIgnoreCase)];
    /// <summary>Games both can play, lent ones too, the ones both spent time on first.</summary>
    public static List<SharedGame> Shared(IEnumerable<Game> mine, IEnumerable<Played> theirs)
    {
        var own = mine.Where(g => g is { Store: Store.Steam, Owned: true, SteamId: not null }).GroupBy(g => g.SteamId!.Value).ToDictionary(g => g.Key, g => g.First());
        return [.. theirs.Where(t => own.ContainsKey(t.Id)).Select(t => new SharedGame(own[t.Id], own[t.Id].Minutes, t.Minutes)).OrderByDescending(g => Math.Min(g.Mine, g.Theirs)).ThenByDescending(g => (long)g.Mine + g.Theirs).ThenBy(g => g.Game.Name, StringComparer.CurrentCultureIgnoreCase)];
    }

    /// <summary>The wish list in the user's own order.</summary>
    public static async Task<int[]?> Wishes()
    {
        if (User is not { } id) return null;
        var root = await Asked("IWishlistService/GetWishlist", ("steamid", id)).ConfigureAwait(false);
        return root is null || !SignedIn || User != id ? null : [.. root.At("response", "items").List().OrderBy(i => i.At("priority").Int() is > 0 and var p ? p : long.MaxValue).Select(i => (int)(i.At("appid").Int() ?? 0)).Where(i => i > 0)];
    }
}
