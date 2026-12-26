import Foundation

/// Favourites and collections also hold games that were never installed. Those have no entry in the library, so they are
/// kept by their key ("steam/620") until they have one.
extension LibraryStore {
    func game(of e: CatalogEntry) -> Game? {
        games.first { $0.id == e.gameID } ?? games.first { g in e.appID != nil && g.steamAppID == e.appID }
    }

    func isFavorite(_ e: CatalogEntry) -> Bool { game(of: e)?.favorite ?? starred.contains(e.playKey) }

    func toggleFavorite(_ e: CatalogEntry) {
        if let g = game(of: e) { modify(g.id) { $0.favorite.toggle() } } else { starred.formSymmetricDifference([e.playKey]); save() }
    }

    func isIn(_ e: CatalogEntry, _ c: GameCollection) -> Bool { game(of: e).map { c.gameIDs.contains($0.id) } ?? c.keys.contains(e.playKey) }

    func toggle(_ e: CatalogEntry, in id: GameCollection.ID) {
        if let c = collections.first(where: { $0.id == id }), c.rule == nil, !isIn(e, c) { Lifts.shared.lift(e.art) }
        if let g = game(of: e) { toggle(g.id, in: id); return }
        guard let i = collections.firstIndex(where: { $0.id == id }), collections[i].rule == nil else { return }
        collections[i].keys.formSymmetricDifference([e.playKey])
        save()
    }

    /// A place's games: those of the library, then the marked ones that were never installed.
    func entries(for place: Place) -> [CatalogEntry] {
        let keys: Set<String> = switch place {
        case .favorites: starred
        case .collection(let id): collections.first { $0.id == id }?.keys ?? []
        default: []
        }
        let mine = games(for: place).map { entry($0) }
        guard !keys.isEmpty else { return mine }
        let known = Set(mine.map(\.playKey))
        let more = keys.subtracting(known).compactMap { entry(playKey: $0) }
        return (mine + more).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Installed now: the marks move over to the game's own entry.
    func settleMarks() {
        var changed = false
        for g in games {
            let key = entry(g).playKey
            guard key.hasPrefix("steam/") else { continue }
            if starred.remove(key) != nil { modify(g.id) { $0.favorite = true }; changed = true }
            for i in collections.indices where collections[i].keys.contains(key) { collections[i].keys.remove(key); collections[i].gameIDs.insert(g.id); changed = true }
        }
        if changed { save() }
    }

    /// Minutes Medium counted itself, by game.
    var countedMinutes: [String: Int] {
        var sum: [String: Int] = [:]
        for d in playLog.days.values { sum.merge(d) { $0 + $1 } }
        return sum.mapValues { $0 / 60 }
    }
}
