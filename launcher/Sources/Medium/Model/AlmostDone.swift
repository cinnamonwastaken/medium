import Foundation

/// Games that are nearly finished: 60 % of the achievements or more, and at least one missing.
enum AlmostDone {
    static let perDay = 40, most = 20

    struct Easiest: Codable, Hashable, Sendable {
        var name: String
        var detail: String
        /// Percent of all players who have it.
        var share: Double
        var hidden: Bool
        var icon: URL?
    }
    struct Record: Codable, Hashable, Sendable {
        var unlocked = 0
        var total = 0
        var easiest: Easiest?
        var fetched = Date.distantPast
        /// Playtime then: only a game played since is asked for again soon.
        var minutes = 0
    }
    struct Entry: Identifiable, Equatable, Sendable {
        var appID: Int
        var record: Record
        var id: Int { appID }
    }

    static func record(_ list: [SteamAchievement], minutes: Int, now: Date = .now) -> Record {
        let open = list.filter { !$0.isUnlocked }.max { $0.share < $1.share }
        return Record(unlocked: list.count { $0.isUnlocked }, total: list.count,
                      easiest: open.map { Easiest(name: $0.name, detail: $0.hidden ? "" : $0.detail, share: $0.share, hidden: $0.hidden, icon: $0.iconGray ?? $0.icon) },
                      fetched: now, minutes: minutes)
    }

    static func qualifies(_ r: Record) -> Bool { r.total > 0 && r.unlocked < r.total && r.unlocked * 100 >= 60 * r.total }

    /// Most complete first.
    static func list(_ records: [Int: Record], owned: Set<Int>) -> [Entry] {
        records.filter { owned.contains($0.key) && qualifies($0.value) }.map { Entry(appID: $0.key, record: $0.value) }
            .sorted {
                let a = Double($0.record.unlocked) / Double($0.record.total), b = Double($1.record.unlocked) / Double($1.record.total)
                return (a, $1.record.total - $1.record.unlocked, $1.appID) > (b, $0.record.total - $0.record.unlocked, $0.appID)
            }
            .prefix(most).map { $0 }
    }

    /// What to ask for now, most played first: never asked, played since, or a month old. `today`: asked already.
    static func due(played: [(appID: Int, minutes: Int)], records: [Int: Record], today: Int, now: Date = .now) -> [Int] {
        guard today < perDay else { return [] }
        return played.filter { $0.minutes > 0 }.sorted { ($0.minutes, $1.appID) > ($1.minutes, $0.appID) }.filter { p in
            guard let r = records[p.appID] else { return true }
            let age = now.timeIntervalSince(r.fetched)
            return age > 30 * 86_400 || (r.minutes != p.minutes && age > 20 * 3600)
        }.prefix(perDay - today).map(\.appID)
    }
}

extension LibraryStore {
    private nonisolated static var almostFile: URL { Paths.support.appending(path: "almost-done.json") }
    private struct AlmostKept: Codable { var records: [Int: AlmostDone.Record] = [:]; var day = ""; var count = 0 }

    func loadAlmostDone() {
        guard almostRecords == nil else { return showAlmostDone() }
        let kept = (try? Data(contentsOf: Self.almostFile)).flatMap { try? JSONDecoder().decode(AlmostKept.self, from: $0) } ?? AlmostKept()
        almostRecords = kept.records
        almostAsked = (kept.day, kept.count)
        showAlmostDone()
    }

    private func showAlmostDone() {
        let now = AlmostDone.list(almostRecords ?? [:], owned: Set(steamOwned.map(\.appID)))
        if now != almostDone { almostDone = now }
    }

    func forgetAlmostDone() {
        almostRecords = [:]; almostDone = []; almostAsked = ("", 0)
        try? FileManager.default.removeItem(at: Self.almostFile)
    }

    private func saveAlmostDone() {
        let kept = AlmostKept(records: almostRecords ?? [:], day: almostAsked.day, count: almostAsked.count)
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            try? JSONEncoder().encode(kept).write(to: Self.almostFile, options: .atomic)
        }
    }

    /// After the list of games came in, and well after the start.
    func fetchAlmostDoneLater() {
        showAlmostDone()
        Task(priority: .utility) { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            await self?.fetchAlmostDone()
        }
    }

    /// Two at a time with a pause between, never while a game runs or starts.
    func fetchAlmostDone() async {
        guard !almostBusy, !family.isOn, hasSteamSignIn else { return }
        almostBusy = true
        defer { almostBusy = false; showAlmostDone() }
        loadAlmostDone()
        let today = Date.now.formatted(.iso8601.year().month().day())
        if almostAsked.day != today { almostAsked = (today, 0) }
        let began = steamStamp, minutes = Dictionary(steamOwned.map { ($0.appID, $0.playtimeMinutes) }, uniquingKeysWith: max)
        var todo = AlmostDone.due(played: steamOwned.map { (appID: $0.appID, minutes: $0.playtimeMinutes) }, records: almostRecords ?? [:], today: almostAsked.count)
        while !todo.isEmpty {
            guard !anyGameRunning, launching.isEmpty, let cred = await steamCredential(), began == steamStamp else { return }
            let pair = Array(todo.prefix(2)), id = steamID
            todo.removeFirst(pair.count)
            let answers = await withTaskGroup(of: (Int, [SteamAchievement]?).self) { group in
                for app in pair { group.addTask { (app, try? await SteamWebAPI.achievementList(cred, steamID: id, appID: app)) } }
                var out: [(Int, [SteamAchievement]?)] = []
                for await answer in group { out.append(answer) }
                return out
            }
            guard began == steamStamp else { return }
            almostAsked.count += pair.count
            for (app, list) in answers { if let list { almostRecords?[app] = AlmostDone.record(list, minutes: minutes[app] ?? 0) } }
            saveAlmostDone()
            // Neither answered: offline, or Steam wants a rest.
            if answers.allSatisfy({ $0.1 == nil }) { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }
}
