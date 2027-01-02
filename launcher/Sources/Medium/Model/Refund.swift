import Foundation

/// Steam's usual rule: back within 14 days of buying and under two hours of play. Medium does not know when a game was
/// bought; it counts from the day it first saw it in the account.
enum Refund {
    static let days = 14, minutes = 120

    /// `seen`: app number as text → when first seen, 0 for what was there at the first look.
    /// nil: no list yet. An empty answer says nothing.
    static func note(_ seen: [String: Double]?, owned: [Int], now: Date) -> [String: Double]? {
        guard !owned.isEmpty else { return seen }
        var out = seen ?? [:]
        for id in owned where out["\(id)"] == nil { out["\(id)"] = seen == nil ? 0 : now.timeIntervalSince1970 }
        return out
    }

    struct Clock: Equatable, Sendable {
        var until: Date
        /// In Medium's language, not the region's.
        var day: String { until.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"))) }
        var left: Int
        var urgent: Bool
    }
    /// nil once either limit is reached, and for what was old at the first look.
    static func clock(seen: Double?, played: Int, now: Date = .now) -> Clock? {
        guard let seen, seen > 0, played < minutes else { return nil }
        let until = Date(timeIntervalSince1970: seen).addingTimeInterval(Double(days) * 86_400)
        guard now < until else { return nil }
        let left = minutes - max(played, 0)
        return Clock(until: until, left: left, urgent: left < 30 || until.timeIntervalSince(now) < 2 * 86_400)
    }

    static func page(_ appID: Int) -> URL { URL(string: "https://help.steampowered.com/wizard/HelpWithGame/?appid=\(appID)")! }
}

extension LibraryStore {
    private static var seenFile: URL { Paths.support.appending(path: "first-seen.json") }

    var seen: [String: Double]? { refundSeen ?? (try? Data(contentsOf: Self.seenFile)).flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } }

    /// Only a list fresh from Steam counts.
    func noteSeen(_ owned: [SteamApp]) {
        let before = seen
        // A file that cannot be read is not a first look: it would start every clock again.
        guard before != nil || !FileManager.default.fileExists(atPath: Self.seenFile.path),
              let new = Refund.note(before, owned: owned.map(\.appID), now: .now) else { return }
        refundSeen = new
        if new != before {
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            try? JSONEncoder().encode(new).write(to: Self.seenFile, options: .atomic)
        }
        watchRefunds()
    }

    func forgetRefunds() {
        refundSeen = nil
        try? FileManager.default.removeItem(at: Self.seenFile)
        UserDefaults.standard.removeObject(forKey: "refundTold")
    }

    /// For a paid game of one's own, while both limits hold. Lent and unknown ones have none.
    func refundClock(_ appID: Int, counted: [String: Int]? = nil, now: Date = .now) -> Refund.Clock? {
        guard !family.isOn, let app = steamByID[appID], app.isShared != true, let first = seen?["\(appID)"], first > 0 else { return nil }
        return Refund.clock(seen: first, played: max(app.playtimeMinutes, (counted ?? countedMinutes)["steam/\(appID)"] ?? 0), now: now)
    }

    /// One message per game when it is nearly over. Medium looks again now and then: playing counts down.
    private func watchRefunds() {
        guard refundWatch == nil else { return }
        refundWatch = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tellRefunds()
                try? await Task.sleep(for: .seconds(1200), tolerance: .seconds(120))
            }
        }
    }

    private func tellRefunds() async {
        let recent = (seen ?? [:]).filter { $0.value > Date.now.timeIntervalSince1970 - Double(Refund.days) * 86_400 }.compactMap { Int($0.key) }
        guard !recent.isEmpty, !anyGameRunning else { return }
        var told = Set(UserDefaults.standard.array(forKey: "refundTold") as? [Int] ?? [])
        let counted = countedMinutes
        for id in recent where !told.contains(id) {
            guard refundClock(id, counted: counted)?.urgent == true, let item = await shop.item(id), !item.isFree,
                  let clock = refundClock(id, counted: counted), let name = steamByID[id]?.name else { continue }
            told.insert(id)
            UserDefaults.standard.set(Array(told), forKey: "refundTold")
            await Notices.send("refund-\(id)", L("\(name): Rückgabe bald vorbei"),
                               L("Normalerweise nur noch bis etwa \(clock.day) und mit weniger als 2 Stunden Spielzeit. Steam entscheidet."), to: .steam(id))
        }
    }
}
