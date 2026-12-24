import Foundation

/// The stores Medium knows. Games come from Steam only; the others appear in the shop with their free games and prices.
enum GameStore: String, Codable, CaseIterable, Identifiable {
    case steam, epic, gog, itch
    var id: String { rawValue }

    /// The names are the stores' own, the same in every language.
    var title: String {
        switch self { case .steam: "Steam"; case .epic: "Epic Games"; case .gog: "GOG"; case .itch: "itch.io" }
    }
}

extension LibraryStore {
    /// Everything the user has, each game once.
    var allEntries: [CatalogEntry] {
        let known = Set(games.compactMap(\.steamAppID))
        return games.map(entry) + steamEntries.filter { $0.appID.map { !known.contains($0) } ?? true }
    }
}
