import Foundation

/// "Pick for me": one game the user has, for the time and the mood of right now.
struct PickOne: Equatable {
    enum Span: String, CaseIterable, Identifiable { case any, short, long; var id: Self { self } }
    var span = Span.any
    var mood = Taste.Mood.any
    /// Games all of them have; nil: the user plays alone.
    var shared: Set<Int>?

    struct Choice: Equatable {
        var appID: Int
        var minutes: Int
        var lastPlayed: Date?
        var installed: Bool
    }

    /// From best to last. Games that fit equally well come in a new order for every `seed`.
    func ranked(_ list: [Choice], facts: [Int: GameFacts], seed: Int, stages: [Int: Stage] = [:], now: Date = .now) -> [Choice] {
        let pace: Taste.Pace = switch span { case .any: .any; case .short: .short; case .long: .long }
        return list.compactMap { c -> (Choice, Double)? in
            guard let f = facts[c.appID], f.isGame, !f.isAdult, !f.vrOnly, stages[c.appID] != .finished else { return nil }
            // 1 multiplayer, 9 co-op, 36 and 49 against others, 38 co-op online.
            if let shared, !shared.contains(c.appID) || Set(f.players).isDisjoint(with: [1, 9, 36, 38, 49]) { return nil }
            var s = PickEngine.fit(f, mood: mood, pace: pace) + (stages[c.appID]?.bonus ?? 0)
            if c.installed { s += 0.45 }             // can start at once
            if c.minutes == 0 { s += 0.1 }           // a first time
            if let d = c.lastPlayed, now.timeIntervalSince(d) < 2 * 86_400 { s -= 0.35 }   // that one is no surprise
            s += 0.15 * Double(f.percentPositive - 70) / 30
            return (c, s + 0.3 * PickEngine.noise(seed, c.appID))
        }
        .sorted { ($0.1, $1.0.appID) > ($1.1, $0.0.appID) }.map(\.0)
    }
}

extension PickOne.Span {
    var title: String {
        switch self { case .any: L("Egal"); case .short: L("Kurz"); case .long: L("Ganzer Abend") }
    }
}

extension Taste.Mood {
    /// One word for the buttons.
    var word: String {
        switch self { case .any: L("Egal"); case .relaxed: L("Ruhig"); case .story: L("Eine Geschichte"); case .challenge: L("Fordernd") }
    }
}

extension LibraryStore {
    /// Everything with a Steam number that Medium could start or install.
    var pickChoices: [PickOne.Choice] {
        steamCatalog.map { a in
            PickOne.Choice(appID: a.appID, minutes: a.playtimeMinutes, lastPlayed: a.lastPlayed, installed: steamInstalled[a.appID] != nil)
        }
    }

    /// Steam's facts for the games above, asked once per launch in packs that run side by side.
    func pickFacts() async -> [Int: GameFacts] {
        let ids = steamCatalog.map(\.appID).filter { ownFacts[$0] == nil }
        guard !ids.isEmpty else { return ownFacts }
        let packs = stride(from: 0, to: ids.count, by: SteamFacts.batchSize).map { Array(ids[$0..<min($0 + SteamFacts.batchSize, ids.count)]) }
        await withTaskGroup(of: [GameFacts]?.self) { g in
            for p in packs.prefix(12) { g.addTask { await SteamFacts.items(p) } }
            for await list in g { for f in list ?? [] { ownFacts[f.appID] = f } }
        }
        return ownFacts
    }
}
