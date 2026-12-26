import Foundation

extension Calendar {
    /// For what Medium writes down and compares: the user's own calendar may count its years differently (Japan, Thailand).
    static func western(_ zone: TimeZone = .current) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = zone; return c }
}

/// How long each game ran on each day, counted by Medium itself while it runs. Steam only knows totals.
@MainActor @Observable final class PlayLog {
    /// Day → game → seconds.
    private(set) var days: [String: [String: Int]] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let file: URL
    /// What runs since the last count.
    @ObservationIgnored private var counting: (since: SuspendingClock.Instant, keys: [String])?

    init(file: URL = Paths.support.appending(path: "playtime.json")) {
        self.file = file
        if let d = try? Data(contentsOf: file), let v = try? JSONDecoder().decode([String: [String: Int]].self, from: d) { days = v }
        else { Paths.keepCopy(of: file) }
    }

    nonisolated static func day(_ date: Date, _ calendar: Calendar = .current) -> String {
        let c = Calendar.western(calendar.timeZone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func add(_ seconds: Int, to keys: [String], on date: Date = .now) {
        for k in keys { days[Self.day(date), default: [:]][k, default: 0] += seconds }
    }

    /// Adds what has passed since the last count to the games that ran then. The clock stands still while the Mac sleeps.
    func count(next keys: [String]?, now: SuspendingClock.Instant = .now) {
        var from = now
        if let c = counting {
            let n = Int(c.since.duration(to: now) / .seconds(1))
            add(min(n, 90), to: c.keys)
            if n < 90 { from = c.since + .seconds(n) }   // the rest of a second is not lost, however often this is called
        }
        counting = keys.map { (from, $0) }
    }

    /// The day's play time.
    func minutes(on date: Date) -> Int { (days[Self.day(date)]?.values.reduce(0, +) ?? 0) / 60 }

    /// The last days, oldest first, in minutes; for one game or for all.
    func week(_ key: String? = nil, until now: Date = .now, days n: Int = 7) -> [(date: Date, minutes: Int)] {
        (0..<n).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }.map { d in
            let day = days[Self.day(d)] ?? [:]
            return (d, (key.map { day[$0] ?? 0 } ?? day.values.reduce(0, +)) / 60)
        }
    }

    /// Games of the last days with their minutes, most played first.
    func games(days n: Int = 7, until now: Date = .now) -> [(key: String, minutes: Int)] {
        let first = Calendar.current.date(byAdding: .day, value: 1 - n, to: now).map { Self.day($0) } ?? ""
        var sum: [String: Int] = [:]
        for (d, g) in days where d >= first { sum.merge(g) { $0 + $1 } }
        return sum.map { ($0.key, $0.value / 60) }.filter { $0.1 > 0 }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }
    }

    /// Counts while something runs; every start and end calls this.
    func update(_ store: LibraryStore) {
        guard store.anyGameRunning else { count(next: nil); task?.cancel(); task = nil; save(); return }
        count(next: Self.keys(store))   // one more game, or one less
        guard task == nil else { return }
        task = Task { [weak self, weak store] in
            var round = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60), tolerance: .seconds(10)) } catch { return }
                guard let self, let store else { return }
                count(next: Self.keys(store)); round += 1
                let games = store.games.filter { store.isRunning($0.id) && !store.paused.contains($0.id) }
                if round % 5 == 0 { save() }
                if await store.family.timePasses(played: minutes(on: .now)) { for g in games { store.stop(g.id) } }
                else { for g in games { let e = store.entry(g); if await store.family.permissionPasses(e, lock: store.lock(e)) { store.stop(g.id) } } }
            }
        }
    }

    private static func keys(_ store: LibraryStore) -> [String] {
        store.games.filter { store.isRunning($0.id) && !store.paused.contains($0.id) }.map { store.entry($0).playKey }
    }

    func save() {
        let keep = Calendar.current.date(byAdding: .day, value: -500, to: .now).map { Self.day($0) } ?? ""
        let out = days.filter { $0.key >= keep }
        guard !out.isEmpty else { return }
        try? JSONEncoder().encode(out).write(to: file, options: .atomic)
    }
}
