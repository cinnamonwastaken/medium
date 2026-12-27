import Foundation

/// The games as pages show them: library and Steam entries in one form.
extension LibraryStore {
    func entry(_ g: Game) -> CatalogEntry {
        // Steam may know hours from before Medium.
        let hours = g.steamAppID.flatMap { steamApp($0)?.playtimeMinutes } ?? 0
        return CatalogEntry(g, detail: g.lastPlayed.map(playedText) ?? (hours > 0 ? L("\(playtimeText(hours)) gespielt") : L("Noch nicht gespielt")))
    }

    func entry(_ a: SteamApp) -> CatalogEntry { entry(a, mine: games.first { $0.steamAppID == a.appID }) }

    private func entry(_ a: SteamApp, mine: Game?) -> CatalogEntry {
        var e = CatalogEntry(a, detail: a.playtimeMinutes > 0 ? L("\(playtimeText(a.playtimeMinutes)) gespielt") : a.isShared == true ? L("Aus deiner Steam-Familie") : L("Noch nicht gespielt"),
                             installed: steamInstalled[a.appID] != nil)
        // A game of the library keeps its own page and cover.
        if let g = mine { e.gameID = g.id; e.cover = g.coverURL } else { e.cover = steamCovers["\(a.appID)"].map(CoverStore.url) }
        return e
    }

    /// Last played first.
    var playedGames: [CatalogEntry] {
        games.filter { $0.lastPlayed != nil }.sorted { $0.lastPlayed! > $1.lastPlayed! }.map(entry)
    }

    /// What you play these days, the last one first, wherever Steam or Medium saw it. For Big Picture: from the first
    /// cover to the right it goes back in time, and what was never played is not in the way.
    var recentGames: [CatalogEntry] {
        var list: [(entry: CatalogEntry, at: Date)] = games.map { g in
            (entry(g), max(g.lastPlayed ?? .distantPast, g.steamAppID.flatMap { steamApp($0)?.lastPlayed } ?? .distantPast))
        }
        let known = Set(games.compactMap(\.steamAppID))
        list += steamCatalog.filter { !known.contains($0.appID) && $0.lastPlayed != nil }.map { (entry($0), $0.lastPlayed!) }
        let ranked = Self.latest(list, \.at)
        // Nothing played yet: what there is.
        return ranked.isEmpty ? homeGames : ranked.map(\.entry).filter { lock($0) == nil }
    }

    nonisolated static func latest<T>(_ list: [T], _ at: (T) -> Date, most: Int = 20) -> [T] {
        Array(list.filter { at($0) > .distantPast }.sorted { at($0) > at($1) }.prefix(most))
    }

    /// The start page's covers: the library, last played first, then what Steam has installed,
    /// then the most played ones.
    var homeGames: [CatalogEntry] {
        let library = games.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        let known = Set(games.compactMap(\.steamAppID))
        let rest = steamCatalog.filter { !known.contains($0.appID) }
        let installed = rest.filter { steamInstalled[$0.appID] != nil }
        let most = rest.filter { steamInstalled[$0.appID] == nil && $0.playtimeMinutes > 0 }.sorted { $0.playtimeMinutes > $1.playtimeMinutes }
        let first = library.prefix(30)
        let all = first.map { entry($0) } + (installed + most).prefix(30 - first.count).map { entry($0) }
        guard family.isOn else { return all }
        return all.filter { lock($0) == nil } + all.filter { lock($0) != nil }   // what a child may play stands first
    }

    /// Wishes for the ends of the start page's covers, the ones on sale first.
    var homeWishes: [CatalogEntry] {
        let mine = Set(steamCatalog.map(\.appID))
        let open = shop.wished.filter { !mine.contains($0.appID) }
        return (open.filter { ($0.price?.discount ?? 0) > 0 } + open.filter { ($0.price?.discount ?? 0) == 0 }).prefix(6).map { $0.shopEntry(self) }
    }

    /// Steam's list as pages show it, made anew only when it changes: it has hundreds of games, and
    /// pages ask for it often. What the account has, plus what is installed or loading but missing
    /// from Steam's list (free games never played, shared ones, an old list).
    func updateCatalog() {
        let own = Set(steamOwned.map(\.appID)), shared = steamFamily.filter { !own.contains($0.appID) }
        let known = own.union(shared.map(\.appID))
        var extra: [Int: String] = [:]
        for a in steamInstalled.values where !known.contains(a.appID) { extra[a.appID] = a.name }
        for d in steamDownloads where !known.contains(d.appID) { extra[d.appID] = d.name }
        let all = extra.map { SteamApp(appID: $0.key, name: $0.value) }.sorted { $0.name < $1.name } + steamOwned + shared
        // Only what is really new: while Steam updates a game, its record changes every two seconds, and all pages would be built again.
        if steamCatalog != all { steamCatalog = all }
        let mine = Dictionary(games.compactMap { g in g.steamAppID.map { ($0, g) } }) { a, _ in a }
        let entries = all.map { entry($0, mine: mine[$0.appID]) }
        if steamEntries != entries { steamEntries = entries }
        refreshJunior()
    }

    var installedCount: Int {
        Set(steamInstalled.keys).count + games.count { g in g.steamAppID.map { steamInstalled[$0] == nil } ?? true }
    }

    var steamMinutes: Int { steamOwned.reduce(0) { $0 + $1.playtimeMinutes } }

    /// Starts a game from any list; a Steam game joins the library first.
    func play(_ e: CatalogEntry) {
        if let id = e.gameID { return play(id) }
        guard let id = e.appID, let app = steamApp(id) else { return }
        Task { if let g = await importSteamGame(app) { play(g) } }
    }
}

extension LibraryStore {
    /// The later of what Medium and Steam know.
    func lastPlayed(_ e: CatalogEntry) -> Date? {
        [e.gameID.flatMap { id in games.first { $0.id == id }?.lastPlayed }, e.appID.flatMap { steamApp($0)?.lastPlayed }].compactMap { $0 }.max()
    }
}
