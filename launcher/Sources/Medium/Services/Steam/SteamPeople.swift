import Foundation

// What needs the user's own Steam sign-in: friends, unlocked achievements, the wish list. Read only.

struct SteamFriend: Identifiable, Hashable, Sendable {
    enum Presence: Int, Sendable { case playing, online, away, offline }
    var id: String
    var name: String
    var avatar: URL?
    var presence: Presence
    var game: String?
    var gameID: Int?
    var lastSeen: Date?
    /// The round they are in, when Steam lets others join it.
    var lobby: String?
}

struct SteamAchievement: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var name: String
    var detail: String
    var icon: URL?
    var iconGray: URL?
    var hidden = false
    /// How many players have it, 0...100.
    var share: Double
    var unlocked: Date?
    var isUnlocked = false
}

extension SteamWebAPI {
    static func call(_ method: String, _ cred: Credential?, _ query: [String: String],
                     sites: [String] = ["https://store.steampowered.com/", "https://steamcommunity.com/"]) async throws -> [String: Any] {
        guard var c = URLComponents(string: "https://api.steampowered.com/\(method)/") else { throw SteamError.http(0) }
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        switch cred {
        case .apiKey(let k)?: items.append(.init(name: "key", value: k))
        case .accessToken(let t)?: items.append(.init(name: "access_token", value: t))
        case nil: break
        }
        c.queryItems = items
        guard let url = c.url else { throw SteamError.http(0) }
        // Answers with the token in their address must not reach the disk cache.
        var req = URLRequest(url: url)
        if cred != nil { req.cachePolicy = .reloadIgnoringLocalCacheData }
        let (data, resp) = try await (cred == nil ? session : privateSession).data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        // Refused: once more with the tokens of Steam's shop and its community.
        if [401, 403].contains(status), case .accessToken(let t)? = cred, let site = sites.first {
            let rest = Array(sites.dropFirst())
            if let other = await SteamAuth.siteToken(site), other != t { return try await call(method, .accessToken(other), query, sites: rest) }
            return try await call(method, cred, query, sites: rest)
        }
        guard status == 200 else { throw SteamError.http(status) }
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    static let privateSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    // MARK: Family

    /// What others of the user's Steam family own and lend them; empty without a family.
    static func familyGames(_ cred: Credential, steamID: String) async throws -> (inFamily: Bool, games: [SteamApp]) {
        guard let group = parseFamily(try await call("IFamilyGroupsService/GetFamilyGroupForUser/v1", cred, ["steamid": steamID])) else { return (false, []) }
        return (true, parseFamilyGames(try await call("IFamilyGroupsService/GetSharedLibraryApps/v1", cred,
                                               ["family_groupid": group, "steamid": steamID, "include_own": "false", "include_excluded": "false", "include_non_games": "false",
                                                "language": Preferences.steamLanguage]), me: steamID))
    }
    static func parseFamily(_ root: [String: Any]) -> String? {
        ((root["response"] as? [String: Any])?["family_groupid"] as? String).flatMap(UInt64.init).flatMap { $0 > 0 ? String($0) : nil }
    }
    /// No times: Steam does not say whose they are.
    static func parseFamilyGames(_ root: [String: Any], me: String) -> [SteamApp] {
        ((root["response"] as? [String: Any])?["apps"] as? [[String: Any]] ?? []).compactMap { a in
            guard let id = a["appid"] as? Int, id > 0, let name = a["name"] as? String, !name.isEmpty, (a["exclude_reason"] as? Int ?? 0) == 0,
                  (a["app_type"] as? Int ?? 1) == 1, (a["owner_steamids"] as? [String])?.contains(me) != true else { return nil }
            var app = SteamApp(appID: id, name: name)
            app.isShared = true
            return app
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Friends

    static func friends(_ cred: Credential, steamID: String) async throws -> [SteamFriend] {
        // Steam's older addresses take only a developer key, its newer ones the QR sign-in.
        if case .accessToken = cred { return sorted(try await signedInFriends(cred)) }
        let list = try await call("ISteamUser/GetFriendList/v1", cred, ["steamid": steamID, "relationship": "friend"])
        let ids = ((list["friendslist"] as? [String: Any])?["friends"] as? [[String: Any]] ?? []).compactMap { $0["steamid"] as? String }
        var out: [SteamFriend] = []
        for start in stride(from: 0, to: ids.count, by: 100) {
            let part = ids[start..<min(start + 100, ids.count)].joined(separator: ",")
            out += parseFriends(try await call("ISteamUser/GetPlayerSummaries/v2", cred, ["steamids": part]))
        }
        return sorted(out)
    }

    private static func signedInFriends(_ cred: Credential) async throws -> [SteamFriend] {
        let ids = parseFriendIDs(try await call("IFriendsListService/GetFriendsList/v1", cred, [:]))
        var out: [SteamFriend] = []
        for start in stride(from: 0, to: ids.count, by: 50) {
            let part = ids[start..<min(start + 50, ids.count)].enumerated().map { ("steamids[\($0.offset)]", $0.element) }
            out += parseLinkDetails(try await call("IPlayerService/GetPlayerLinkDetails/v1", cred, Dictionary(uniqueKeysWithValues: part)))
        }
        return out
    }

    /// Relationship 3 is a friend; the others are requests, ignored and blocked people.
    static func parseFriendIDs(_ root: [String: Any]) -> [String] {
        (((root["response"] as? [String: Any])?["friendslist"] as? [String: Any])?["friends"] as? [[String: Any]] ?? [])
            .filter { $0["efriendrelationship"] as? Int == 3 }.compactMap { $0["ulfriendid"] as? String }
    }

    static func parseLinkDetails(_ root: [String: Any]) -> [SteamFriend] {
        ((root["response"] as? [String: Any])?["accounts"] as? [[String: Any]] ?? []).compactMap { a in
            guard let p = a["public_data"] as? [String: Any], let id = p["steamid"] as? String, let name = p["persona_name"] as? String else { return nil }
            let more = a["private_data"] as? [String: Any] ?? [:], state = more["persona_state"] as? Int ?? 0
            // The lower 24 bits are the app; the rest marks mods and games added by hand.
            let app = (more["game_id"] as? String).flatMap(UInt64.init).flatMap { $0 > 0 && $0 < 1 << 24 ? Int($0) : nil }
            let game = (more["game_extra_info"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let hash = (p["sha_digest_avatar"] as? String).flatMap { Data(base64Encoded: $0) }?.map { String(format: "%02x", $0) }.joined() ?? ""
            let hasPicture = hash.count == 40 && hash.contains { $0 != "0" }
            let seen = more["last_seen_online"] as? Double ?? more["last_logoff_time"] as? Double ?? 0
            return SteamFriend(id: id, name: name, avatar: hasPicture ? URL(string: "https://avatars.fastly.steamstatic.com/\(hash)_full.jpg") : nil,
                               presence: game != nil || app != nil ? .playing : state == 0 ? .offline : [3, 4].contains(state) ? .away : .online,
                               game: game, gameID: app, lastSeen: seen > 0 ? Date(timeIntervalSince1970: seen) : nil, lobby: lobby(more["lobby_steam_id"]))
        }
    }

    /// Playing first, then online, then by name; the others by when they were last seen.
    static func sorted(_ list: [SteamFriend]) -> [SteamFriend] {
        list.sorted { a, b in
            if a.presence != b.presence { return a.presence.rawValue < b.presence.rawValue }
            if a.presence == .offline, a.lastSeen != b.lastSeen { return (a.lastSeen ?? .distantPast) > (b.lastSeen ?? .distantPast) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    static func parseFriends(_ root: [String: Any]) -> [SteamFriend] {
        ((root["response"] as? [String: Any])?["players"] as? [[String: Any]] ?? []).compactMap { p in
            guard let id = p["steamid"] as? String, let name = p["personaname"] as? String else { return nil }
            let game = p["gameextrainfo"] as? String, state = p["personastate"] as? Int ?? 0
            return SteamFriend(id: id, name: name,
                               avatar: ((p["avatarfull"] ?? p["avatarmedium"]) as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil },
                               presence: game != nil ? .playing : state == 0 ? .offline : [3, 4].contains(state) ? .away : .online,
                               game: game, gameID: (p["gameid"] as? String).flatMap(Int.init),
                               lastSeen: (p["lastlogoff"] as? Double).map { Date(timeIntervalSince1970: $0) }, lobby: lobby(p["lobbysteamid"]))
        }
    }

    private static func lobby(_ v: Any?) -> String? { (v as? String).flatMap(UInt64.init).flatMap { $0 > 0 ? String($0) : nil } }

    // MARK: Achievements

    /// Every achievement of a game; with a sign-in also which ones the user has. The list itself is public.
    /// `needed`: without the player's own marks the list is worth nothing (a friend's side of a comparison).
    static func achievementList(_ cred: Credential?, steamID: String, appID: Int, needed: Bool = false) async throws -> [SteamAchievement] {
        async let all = call("IPlayerService/GetGameAchievements/v1", nil, ["appid": String(appID), "language": Preferences.steamLanguage])
        var mine: [String: Any]?, failed: (any Error)?
        do {
            mine = switch cred {
            case _ where steamID.isEmpty: nil
            case .apiKey?: try await call("ISteamUserStats/GetPlayerAchievements/v1", cred, ["steamid": steamID, "appid": String(appID)])
            case .accessToken?: try await call("IPlayerService/GetUserAchievements/v1", cred, ["steamid": steamID, "appid": String(appID)])
            case nil: nil
            }
        } catch {
            // A private profile or a game never started is no reason to show nothing. No answer is not "nothing unlocked".
            if needed || SteamAuth.isOffline(error) { failed = error }
        }
        let list = try await all
        let out = parseAchievements(list, mine: mine.map { named($0, in: list) }, appID: appID)
        if let failed, !out.isEmpty { throw failed }
        return out
    }

    /// The newer answer numbers achievements instead of naming them: brought into the older one's form.
    static func named(_ mine: [String: Any], in all: [String: Any]) -> [String: Any] {
        guard let own = (mine["response"] as? [String: Any])?["achievements"] as? [[String: Any]] else { return mine }
        let names = Dictionary(((all["response"] as? [String: Any])?["achievements"] as? [[String: Any]] ?? []).compactMap { a in
            (a["internal_key"] as? Int).flatMap { k in (a["internal_name"] as? String).map { (k, $0) } }
        }, uniquingKeysWith: { a, _ in a })
        return ["playerstats": ["achievements": own.compactMap { a -> [String: Any]? in
            guard let name = names[a["internal_key"] as? Int ?? 0] else { return nil }   // Steam leaves out a zero
            return ["apiname": name, "achieved": a["unlocked"] as? Bool == true ? 1 : 0, "unlocktime": a["unlock_time"] as? Double ?? 0]
        }]]
    }

    /// The user's own first, newest on top; then the ones most players have: those are next in reach.
    static func parseAchievements(_ all: [String: Any], mine: [String: Any]?, appID: Int) -> [SteamAchievement] {
        let own = Dictionary(((mine?["playerstats"] as? [String: Any])?["achievements"] as? [[String: Any]] ?? []).compactMap { a in
            (a["apiname"] as? String).map { ($0, a) }
        }, uniquingKeysWith: { a, _ in a })
        let base = "https://shared.fastly.steamstatic.com/community_assets/images/apps/\(appID)/"
        func icon(_ v: Any?) -> URL? { (v as? String).flatMap { $0.isEmpty ? nil : URL(string: base + $0) } }
        return ((all["response"] as? [String: Any])?["achievements"] as? [[String: Any]] ?? []).compactMap { a in
            guard let id = a["internal_name"] as? String, a["archived"] as? Bool != true else { return nil }
            let m = own[id], at = m?["unlocktime"] as? Double ?? 0
            return SteamAchievement(id: id, name: a["localized_name"] as? String ?? id, detail: a["localized_desc"] as? String ?? "",
                                    icon: icon(a["icon"]), iconGray: icon(a["icon_gray"]), hidden: a["hidden"] as? Bool ?? false,
                                    share: (a["player_percent_unlocked"] as? String).flatMap(Double.init) ?? a["player_percent_unlocked"] as? Double ?? 0,
                                    unlocked: at > 0 ? Date(timeIntervalSince1970: at) : nil, isUnlocked: m?["achieved"] as? Int == 1)
        }
        .sorted { a, b in
            if a.isUnlocked != b.isUnlocked { return a.isUnlocked }
            if a.isUnlocked, a.unlocked != b.unlocked { return (a.unlocked ?? .distantPast) > (b.unlocked ?? .distantPast) }
            return (a.share, b.id) > (b.share, a.id)
        }
    }

    // MARK: Wish list

    /// App numbers in the user's own order. Steam only tells them for a public profile or the user's own sign-in.
    static func wishlist(_ cred: Credential?, steamID: String) async throws -> [Int] {
        parseWishlist(try await call("IWishlistService/GetWishlist/v1", cred, ["steamid": steamID]))
    }

    /// Works only with the QR sign-in. Steam does not document it.
    static func removeWish(_ id: Int, _ cred: Credential) async throws {
        try await post("IWishlistService/RemoveFromWishlist/v1", ["appid": "\(id)"], cred)
    }

    static func parseWishlist(_ root: [String: Any]) -> [Int] {
        ((root["response"] as? [String: Any])?["items"] as? [[String: Any]] ?? [])
            // 0 = never sorted: to the end.
            .map { (id: $0["appid"] as? Int ?? 0, place: ($0["priority"] as? Int).flatMap { $0 > 0 ? $0 : nil } ?? .max) }
            .filter { $0.id > 0 }.sorted { ($0.place, $0.id) < ($1.place, $1.id) }.map(\.id)
    }
}
