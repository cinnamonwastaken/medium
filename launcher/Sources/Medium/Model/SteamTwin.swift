import Foundation

/// The same game on Steam: other stores tell next to nothing about theirs. Only an equal name counts.
@MainActor enum SteamTwin {
    private static var known: [String: Int?] = [:]

    static func find(_ name: String) async -> Int? {
        let wanted = PickEngine.matchName(name)
        guard wanted.count > 2 else { return nil }
        if let hit = known[wanted] { return hit }
        let hits = await SteamStoreSearch.find(PickEngine.shortName(name))
        let found = hits.first { PickEngine.matchName($0.entry.name) == wanted }?.entry.appID
        if !hits.isEmpty { known[wanted] = found }   // no answer at all: asked again next time
        return found
    }
}
