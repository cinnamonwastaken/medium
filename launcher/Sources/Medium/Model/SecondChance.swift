import Foundation

/// Once a week one owned game that was hardly played gets another chance.
enum SecondChance {
    struct State: Codable, Equatable, Sendable {
        var week = 0
        var appID: Int?
        /// "Not this one", for this week.
        var skipped: Set<Int> = []
        var reason = ""
    }

    /// ISO year and week, as 202701.
    static func week(_ date: Date) -> Int {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = .current
        let p = c.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return (p.yearForWeekOfYear ?? 0) * 100 + (p.weekOfYear ?? 0)
    }

    static func eligible(minutes: Int, lastPlayed: Date?, staged: Bool, disliked: Bool, percentPositive: Int, now: Date = .now) -> Bool {
        minutes < 90 && (lastPlayed.map { now.timeIntervalSince($0) > 60 * 86_400 } ?? true) && !staged && !disliked && percentPositive >= 75
    }

    /// `ranked`: the eligible games, best first. This week's choice stays, unless it was sent away since (`gone`).
    static func choose(_ state: State, ranked: [(appID: Int, reason: String)], week: Int, gone: Set<Int> = []) -> State {
        var s = state.week == week ? state : State(week: week)
        if let id = s.appID, !s.skipped.contains(id), !gone.contains(id) { return s }
        let next = ranked.first { !s.skipped.contains($0.appID) && !gone.contains($0.appID) }
        s.appID = next?.appID
        s.reason = next?.reason ?? ""
        return s
    }
}

extension LibraryStore {
    private static var secondKey: String { "secondChance" }

    private func secondGone(_ appID: Int) -> Bool {
        taste.unwanted.contains(appID) || appStages[appID] != nil || steamByID[appID] == nil
    }

    /// Steam's facts are asked only when a new card is due: once a week, or when one was sent away.
    func lookForSecondChance() async {
        guard !family.isOn, !steamOwned.isEmpty else { return }
        let week = SecondChance.week(.now)
        var state = secondChance.week != 0 ? secondChance
            : UserDefaults.standard.data(forKey: Self.secondKey).flatMap { try? JSONDecoder().decode(SecondChance.State.self, from: $0) } ?? .init()
        if state.week == week, state.appID.map({ !secondGone($0) && !state.skipped.contains($0) }) ?? false {
            if secondChance != state { secondChance = state }
            return
        }
        let facts = await pickFacts(), stages = appStages, now = Date.now
        guard !facts.isEmpty else { return }
        let played = Dictionary(games.compactMap { g in g.steamAppID.flatMap { a in g.lastPlayed.map { (a, $0) } } }, uniquingKeysWith: max)
        let counted = countedMinutes
        var minutes: [Int: Int] = [:]
        let open = steamOwned.filter { a in
            let m = max(a.playtimeMinutes, counted["steam/\(a.appID)"] ?? 0)
            minutes[a.appID] = m
            guard let f = facts[a.appID], f.isGame, !f.isAdult, !f.vrOnly else { return false }
            return SecondChance.eligible(minutes: m, lastPlayed: [a.lastPlayed, played[a.appID]].compactMap { $0 }.max(),
                                         staged: stages[a.appID] != nil, disliked: taste.unwanted.contains(a.appID), percentPositive: f.percentPositive, now: now)
        }
        let sources = PickEngine.sources(played: steamOwned, liked: taste.liked, names: facts.mapValues(\.name).filter { !$0.value.isEmpty }, now: now)
        let ranked = PickEngine.ranked(open.compactMap { facts[$0.appID] }, taste: taste, sources: sources, facts: facts, week: week)
            .map { r in (appID: r.appID, reason: r.reason ?? Self.praise(facts[r.appID]?.percentPositive ?? 0, minutes: minutes[r.appID] ?? 0)) }
        state = SecondChance.choose(state, ranked: ranked, week: week, gone: Set(ranked.map(\.appID).filter(secondGone)))
        keep(state)
    }

    private static func praise(_ percent: Int, minutes: Int) -> String {
        minutes > 0 ? L("\(percent) % mögen es, und du hast \(playtimeText(minutes)) gespielt") : L("\(percent) % mögen es, und du hast es noch nie gespielt")
    }

    private func keep(_ state: SecondChance.State) {
        secondChance = state
        UserDefaults.standard.set(try? JSONEncoder().encode(state), forKey: Self.secondKey)
    }

    /// "Not this one": the next best for this week.
    func skipSecondChance() {
        guard let id = secondChance.appID else { return }
        var s = secondChance
        s.skipped.insert(id); s.appID = nil
        keep(s)
        Task { await lookForSecondChance() }
    }

    /// "Never again": the same as anywhere else.
    func neverSecondChance() {
        guard let id = secondChance.appID else { return }
        var s = secondChance
        s.appID = nil
        keep(s)
        dislike(id)
        Task { await lookForSecondChance() }
    }
}
