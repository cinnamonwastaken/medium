import Foundation

/// What Settings → Statistics shows, worked out once when the library, Steam's list or the sessions change.
/// Steam's own count goes first (it includes what was played through Medium); for all other games only
/// what Medium measured itself is known.
struct PlayStats {
    struct Line: Identifiable {
        var entry: CatalogEntry
        var minutes = 0
        var last: Date?
        /// nil: added by hand, from no store.
        var store: GameStore?
        var id: String { entry.id }
    }
    struct Share: Identifiable {
        var store: GameStore?
        var minutes: Int
        var id: String { store?.rawValue ?? "other" }
    }

    /// Most played first.
    var played: [Line] = []
    /// Last played first.
    var recent: [Line] = []
    /// Games with no trace of ever having run.
    var unplayed: [CatalogEntry] = []
    /// Largest first.
    var shares: [Share] = []
    var minutes = 0

    init(games: [Game], steam: [SteamApp], sessions: [Game.ID: [PlaySession]], counted: [String: Int] = [:]) {
        // An account that hides its playtime reports 0 for everything: that says nothing about single games.
        let steamCounts = steam.contains { $0.playtimeMinutes > 0 }
        let apps = Dictionary(steam.map { ($0.appID, $0) }, uniquingKeysWith: { a, _ in a })
        var seen: Set<Int> = []
        var lines: [Line] = []

        for g in games {
            if let id = g.steamAppID, !seen.insert(id).inserted { continue }
            let app = g.steamAppID.flatMap { apps[$0] }, own = sessions[g.id] ?? []
            let line = Line(entry: CatalogEntry(g, detail: ""),
                            minutes: max(app?.playtimeMinutes ?? 0, Int(own.reduce(0) { $0 + $1.seconds } / 60), counted[CatalogEntry(g, detail: "").playKey] ?? 0),
                            last: ([g.lastPlayed, app?.lastPlayed] + own.map(\.date)).compactMap { $0 }.max(),
                            store: g.steamAppID != nil ? .steam : nil)
            lines.append(line)
            if line.minutes == 0, line.last == nil, g.steamAppID == nil || (app != nil && steamCounts) { unplayed.append(line.entry) }
        }
        for a in steam where !seen.contains(a.appID) {
            let line = Line(entry: CatalogEntry(a, detail: "", installed: false), minutes: a.playtimeMinutes, last: a.lastPlayed, store: .steam)
            lines.append(line)
            if line.minutes == 0, line.last == nil, steamCounts { unplayed.append(line.entry) }
        }

        played = lines.filter { $0.minutes > 0 }.sorted { $0.minutes > $1.minutes }
        recent = lines.filter { $0.last != nil }.sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }
        minutes = played.reduce(0) { $0 + $1.minutes }
        shares = Dictionary(grouping: played, by: \.store)
            .map { Share(store: $0.key, minutes: $0.value.reduce(0) { $0 + $1.minutes }) }
            .sorted { $0.minutes > $1.minutes }
    }
}
