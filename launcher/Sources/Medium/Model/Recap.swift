import Foundation

/// What a round brought, shown once when Medium is in front again (RecapSheet).
struct Recap: Identifiable, Equatable {
    var game: Game.ID
    var ended: Date
    var seconds: TimeInterval
    var achievements: [SteamAchievement] = []
    var session: PlaySession?
    var pictures: [URL] = []
    var id: Date { ended }
    var minutes: Int { Int(seconds / 60) }
    /// Nothing but the time: a smaller card.
    var isSmall: Bool { achievements.isEmpty && session == nil && pictures.isEmpty }

    static let shortest: TimeInterval = 300
    static let oldest: TimeInterval = 12 * 3600

    /// The time played, without the pauses; nil where the round gets no card. `ran` is infinite when its start is unknown.
    static func played(ran: TimeInterval, paused: TimeInterval = 0) -> TimeInterval? {
        guard ran.isFinite, ran - paused >= shortest else { return nil }
        return ran - paused
    }

    func isStale(_ now: Date = .now) -> Bool { now.timeIntervalSince(ended) > Self.oldest }

    /// Newest first. Steam tells the time in whole seconds.
    static func unlocked(_ list: [SteamAchievement], since start: Date) -> [SteamAchievement] {
        let from = Date(timeIntervalSince1970: start.timeIntervalSince1970.rounded(.down))
        return list.filter { $0.isUnlocked && ($0.unlocked ?? .distantPast) >= from }.sorted { ($0.unlocked ?? from) > ($1.unlocked ?? from) }
    }

    /// The newest measured stretch of this round. A Steam game is noticed a little after its first frame.
    static func measured(_ sessions: [PlaySession], since start: Date) -> PlaySession? {
        sessions.filter { $0.date >= start.addingTimeInterval(-60) }.max { $0.date < $1.date }
    }
}

/// How long a round stood still, frozen from the quick menu.
struct Pauses: Equatable {
    var total: TimeInterval = 0
    var since: Date?
    mutating func begin(_ now: Date = .now) { since = since ?? now }
    mutating func end(_ now: Date = .now) { total = length(now); since = nil }
    func length(_ now: Date = .now) -> TimeInterval { total + (since.map { max(now.timeIntervalSince($0), 0) } ?? 0) }
}

extension Preferences {
    static var recap: Bool { UserDefaults.standard.object(forKey: Key.recap) as? Bool ?? true }
}
extension Preferences.Key { static let recap = "recapAfterPlaying" }

extension LibraryStore {
    /// After a round that ended properly.
    func makeRecap(_ id: Game.ID, ran: TimeInterval, paused: TimeInterval, ended: Date, pictures: [URL]) async {
        guard Preferences.recap, !family.isOn, let seconds = Recap.played(ran: ran, paused: paused),
              let game = games.first(where: { $0.id == id }) else { return }
        let start = ended.addingTimeInterval(-ran)
        var card = Recap(game: id, ended: ended, seconds: seconds, pictures: pictures)
        // Read from the disk: another collector may have taken this round's log.
        card.session = Recap.measured(await Task.detached { SessionStore.load(id) }.value, since: start)
        if let app = game.steamAppID {
            let old = achievementLists.removeValue(forKey: app)
            if let list = await achievementList(for: app) { card.achievements = Recap.unlocked(list, since: start) }
            else { achievementLists[app] = old }
        }
        recap = card
    }
}
