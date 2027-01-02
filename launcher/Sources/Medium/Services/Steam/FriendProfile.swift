import Foundation

/// What a friend shows to friends: level, games, playtime. Kept in memory only, never written to disk.
struct FriendProfile: Sendable {
    var level: Int?
    /// Most played first. nil: the friend keeps their games to themselves.
    var games: [SteamApp]?

    struct Shared: Identifiable, Hashable, Sendable {
        var appID: Int
        var name: String
        var mine: Int
        var theirs: Int
        var id: Int { appID }
    }

    /// Games both can play, lent ones too, the ones both spent time on first.
    static func shared(_ mine: [SteamApp], _ theirs: [SteamApp]) -> [Shared] {
        let own = Dictionary(mine.map { ($0.appID, $0) }, uniquingKeysWith: { a, _ in a })
        return theirs.compactMap { t in own[t.appID].map { Shared(appID: t.appID, name: $0.name, mine: $0.playtimeMinutes, theirs: t.playtimeMinutes) } }
            .sorted { (min($0.mine, $0.theirs), $0.mine + $0.theirs, $1.name) > (min($1.mine, $1.theirs), $1.mine + $1.theirs, $0.name) }
    }
}

extension SteamWebAPI {
    /// nil: Steam could not be asked, which is not the same as a friend who shows no games.
    static func profile(_ cred: Credential, of id: String) async -> FriendProfile? {
        async let level = try? call("IPlayerService/GetSteamLevel/v1", cred, ["steamid": id])
        async let games = try? call("IPlayerService/GetOwnedGames/v1", cred, ["steamid": id, "include_appinfo": "1", "include_played_free_games": "1", "skip_unvetted_apps": "0"])
        guard let owned = await games else { return nil }
        return FriendProfile(level: ((await level)?["response"] as? [String: Any])?["player_level"] as? Int, games: parseGames(owned))
    }

    static func parseGames(_ root: [String: Any]) -> [SteamApp]? {
        ((root["response"] as? [String: Any])?["games"] as? [[String: Any]])?.compactMap { g in
            guard let id = g["appid"] as? Int else { return nil }
            let last = g["rtime_last_played"] as? Double ?? 0
            return SteamApp(appID: id, name: g["name"] as? String ?? "App \(id)", playtimeMinutes: g["playtime_forever"] as? Int ?? 0,
                            lastPlayed: last > 0 ? Date(timeIntervalSince1970: last) : nil, recentMinutes: g["playtime_2weeks"] as? Int)
        }
        .sorted { ($0.playtimeMinutes, $1.name) > ($1.playtimeMinutes, $0.name) }
    }
}

extension LibraryStore {
    func profile(of friend: SteamFriend) async -> FriendProfile? {
        if let hit = shop.profiles[friend.id] { return hit }
        let began = steamStamp
        guard let cred = await steamCredential(), let p = await SteamWebAPI.profile(cred, of: friend.id), began == steamStamp else { return nil }
        if p.level != nil || p.games != nil { shop.profiles[friend.id] = p }
        return p
    }

    /// Both players' achievements in one game, by achievement.
    func compareAchievements(_ friend: SteamFriend, appID: Int) async -> [ComparedAchievement]? {
        let key = "\(friend.id) \(appID)"
        if let hit = shop.compared[key] { return hit }
        let began = steamStamp
        guard let cred = await steamCredential() else { return nil }
        async let mine = achievementList(for: appID)
        async let theirs = try? SteamWebAPI.achievementList(cred, steamID: friend.id, appID: appID, needed: true)
        guard let a = await mine, let b = await theirs, began == steamStamp else { return nil }
        shop.compared[key] = ComparedAchievement.merge(a, b)
        return shop.compared[key]
    }
}

struct ComparedAchievement: Identifiable, Hashable, Sendable {
    var item: SteamAchievement
    var mine: Bool
    var theirs: Bool
    var id: String { item.id }

    /// First what one of the two is missing, then what both have, then what nobody has yet.
    static func merge(_ mine: [SteamAchievement], _ theirs: [SteamAchievement]) -> [ComparedAchievement] {
        let has = Set(theirs.filter(\.isUnlocked).map(\.id))
        func rank(_ c: ComparedAchievement) -> Int { c.mine != c.theirs ? 0 : c.mine ? 1 : 2 }
        return mine.map { ComparedAchievement(item: $0, mine: $0.isUnlocked, theirs: has.contains($0.id)) }
            .enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}
