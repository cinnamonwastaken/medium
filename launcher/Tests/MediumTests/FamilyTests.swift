import Foundation
import Testing
@testable import Medium

@MainActor struct FamilyTests {
    private var berlin: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Berlin")!; return c }
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { berlin.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }

    @Test func locksByAgeAndByTheParentsWord() {
        var r = Family.Rules(); r.on = true; r.age = 10
        let now = at(23, 12)
        #expect(r.lock(key: "a", rating: AgeRating(age: 6), now: now) == nil)
        #expect(r.lock(key: "a", rating: AgeRating(age: 10), now: now) == nil)
        #expect(r.lock(key: "a", rating: AgeRating(age: 12), now: now) == .age(12))
        #expect(r.lock(key: "a", rating: AgeRating(), now: now) == .unrated)
        #expect(r.lock(key: "a", rating: nil, now: now) == .unrated)
        r.grants["a"] = .init(name: "A", until: at(23, 14))
        #expect(r.lock(key: "a", rating: AgeRating(age: 18), now: now) == nil)
        #expect(r.lock(key: "a", rating: AgeRating(age: 18), now: at(23, 14)) == .age(18))
        r.blocked["b"] = "B"
        #expect(r.lock(key: "b", rating: AgeRating(age: 0), now: now) == .blocked)
    }

    @Test func approvalsEnd() {
        let now = at(23, 21, 30)
        #expect(Family.Span.hour.end(from: now, calendar: berlin) == at(23, 22, 30))
        #expect(Family.Span.today.end(from: now, calendar: berlin) == at(24, 0))
        #expect(Family.Span.forever.end(from: now, calendar: berlin) == .distantFuture)
    }

    @Test func playTimeRunsOut() {
        var r = Family.Rules(); r.weekday = 60; r.weekend = 120
        func left(_ played: Int, _ d: Date) -> Int? { r.left(played: played, now: d, calendar: berlin)?.minutes }
        #expect(left(20, at(23, 12)) == 40)            // Wednesday
        #expect(left(20, at(26, 12)) == 100)           // Saturday
        #expect(left(90, at(23, 12)) == 0)
        r.extra["2026-12-23"] = 45
        #expect(left(90, at(23, 12)) == 15)
        #expect(left(90, at(24, 12)) == 0)             // extra time is for one day
        r.freeUntil = at(24, 4)
        #expect(left(500, at(23, 23)) == nil)
        r = Family.Rules()
        #expect(left(999, at(23, 12)) == nil)          // no limits at all
    }

    @Test func bedtimeCrossesMidnight() {
        var r = Family.Rules(); r.bedtime = true; r.bedFrom = 20 * 60; r.bedTo = 7 * 60
        func left(_ d: Date) -> Int? { r.left(played: 0, now: d, calendar: berlin)?.minutes }
        #expect(left(at(23, 19, 30)) == 30)
        #expect(left(at(23, 20)) == 0)
        #expect(left(at(24, 3)) == 0)
        #expect(left(at(24, 7)) == 13 * 60)
        #expect(r.left(played: 0, now: at(23, 20), calendar: berlin)?.by == .bedtime)
        r.lateUntil = at(23, 20, 30)
        #expect(left(at(23, 20, 10)) == 20)
        #expect(left(at(23, 21)) == 0)
    }

    @Test func pinIsOnlyKeptAsHash() {
        let salt = Data(repeating: 7, count: 16), a = Family.hash("1234", salt: salt)
        #expect(a.count == 32 && a == Family.hash("1234", salt: salt))
        #expect(a != Family.hash("1235", salt: salt))
        #expect(a != Family.hash("1234", salt: Data(repeating: 8, count: 16)))
    }

    @Test func rulesOutliveVersions() throws {
        let r = try JSONDecoder().decode(Family.Rules.self, from: Data(#"{"on":true,"age":8,"somethingNew":1}"#.utf8))
        #expect(r.on && r.age == 8 && r.weekday == 0)
    }

    @Test func readsRatings() throws {
        #expect(AgeRating.years("16") == 16 && AgeRating.years("e10") == 10 && AgeRating.years("m") == 17 && AgeRating.years("0") == 0 && AgeRating.years("rp") == nil)
        let json = #"{"response":{"store_items":[{"appid":1,"game_rating":{"rating":"16","descriptors":["Gewalt; In-Game Käufe (+zufällige Objekte); Chats"]}},{"appid":2},{"appid":3,"game_rating":{"rating":"12"},"content_descriptorids":[3]}]}}"#
        let a = try #require(AgeRating.parse(Data(json.utf8)))
        #expect(a[1]?.age == 16 && a[1]?.reasons.count == 3 && a[1]?.words.count == 4)
        #expect(a[2] != nil && a[2]?.age == nil)
        #expect(a[3]?.age == 18)
        #expect(a[1]?.board == "default" && a[3]?.isRaised == true && a[1]?.why.first?.title == a[1]?.words.first)
        let usk = try #require(AgeRating.parse(Data(#"{"response":{"store_items":[{"appid":7,"game_rating":{"rating":"12","image_url":"public/shared/images/game_ratings/USK/12.png"}}]}}"#.utf8)))
        #expect(usk[7]?.board == "USK" && usk[7]?.isRaised == nil)
    }

    @Test func topicsFollowTheStrongestWords() {
        var f = GameFacts(appID: 1); f.tags = [.init(id: 1664, weight: 90), .init(id: 3968, weight: 80), .init(id: 19, weight: 70)]
        #expect(JuniorTopic.of(f) == [.puzzles, .physics])
        f.name = "Teach Kids Math"
        #expect(JuniorTopic.of(f).first == .maths)
        #expect(JuniorTopic.numbers.fits(name: "Paint By Numbers") && !JuniorTopic.numbers.fits(name: "Discount Hero") && !JuniorTopic.maths.fits(name: "Aftermath"))
    }

    @Test func everyAgeHasItsCategories() {
        #expect(AgeGroup(3) == .small && AgeGroup(9) == .early && AgeGroup(11) == .middle && AgeGroup(13) == .teen && AgeGroup(17) == .young && AgeGroup(0) == .small && AgeGroup(18) == .adult)
        for g in AgeGroup.allCases { #expect(Set(JuniorTopic.list(for: g)).count == JuniorTopic.list(for: g).count && JuniorTopic.list(for: g).count >= 7) }
        #expect(JuniorTopic.list(for: .early).contains(.maths) && !JuniorTopic.list(for: .small).contains(.programming))
    }

    @Test func countsDaysAndGames() {
        let file = FileManager.default.temporaryDirectory.appending(path: "playlog-\(UUID()).json")
        let log = PlayLog(file: file), now = Date.now, before = now.addingTimeInterval(-86400 * 30)
        log.add(600, to: ["a", "b"]); log.add(1200, to: ["a"]); log.add(9000, to: ["c"], on: before)
        #expect(log.minutes(on: now) == 40)
        #expect(log.week("a").count == 7 && log.week("a").last?.minutes == 30)
        #expect(log.games().map(\.key) == ["a", "b"])
        #expect(PlayLog.day(at(3, 12), berlin) == "2026-12-03")
        var japan = Calendar(identifier: .japanese); japan.timeZone = berlin.timeZone
        #expect(PlayLog.day(at(3, 12), japan) == "2026-12-03")
    }

    @Test func countsShortRoundsAndParts() {
        let log = PlayLog(file: FileManager.default.temporaryDirectory.appending(path: "playlog-\(UUID()).json")), t = SuspendingClock.now
        func seconds(_ k: String) -> Int { log.days.values.reduce(0) { $0 + ($1[k] ?? 0) } }
        log.count(next: ["a"], now: t)
        for i in 1...10 { log.count(next: ["a"], now: t + .milliseconds(500 * i)) }   // half seconds add up
        #expect(seconds("a") == 5)
        log.count(next: ["a", "b"], now: t + .seconds(20))
        log.count(next: nil, now: t + .seconds(50))   // over before a whole minute
        #expect(seconds("a") == 50 && seconds("b") == 30)
        log.count(next: ["a"], now: t + .seconds(60)); log.count(next: nil, now: t + .seconds(6000))
        #expect(seconds("a") == 140)   // never more than a round and a half at once
    }
}

struct NewsTests {
    @Test func readsSteamsMarkup() {
        let b = SteamNews.blocks("[h1]Big[/h1]\nHello [b]world[/b]\n[list][*]One[*][p]Two[/p][/list][img]{STEAM_CLAN_IMAGE}/1/a.png[/img] keep [WIP]")
        #expect(b.first == .heading("Big"))
        #expect(b.count { if case .point = $0 { true } else { false } } == 2)
        #expect(b.contains { if case .picture(let u) = $0 { u.absoluteString == "https://clan.fastly.steamstatic.com/images/1/a.png" } else { false } })
        #expect(b.contains { if case .text(let t) = $0 { String(t.characters).contains("[WIP]") } else { false } })
        #expect(SteamNews.blocks("[url=http://x.y]a[/url] [url=javascript:alert(1)]b[/url]").allSatisfy { if case .text(let t) = $0 { t.runs.allSatisfy { $0.link == nil } } else { true } })
    }

    @Test func comparesPlayers() {
        let mine = [SteamApp(appID: 1, name: "A", playtimeMinutes: 100), SteamApp(appID: 2, name: "B", playtimeMinutes: 5)]
        let theirs = [SteamApp(appID: 2, name: "B", playtimeMinutes: 900), SteamApp(appID: 1, name: "A", playtimeMinutes: 50), SteamApp(appID: 3, name: "C")]
        #expect(FriendProfile.shared(mine, theirs).map(\.appID) == [1, 2])
        #expect(SteamWebAPI.parseGames([:]) == nil)   // a private profile, not an empty one
    }

    @Test func picksWhatEveryoneHas() {
        var a = GameFacts(appID: 1, name: "A"); a.players = [2, 9]
        var b = GameFacts(appID: 2, name: "B"); b.players = [2]
        let c = GameFacts(appID: 3, name: "C")
        var w = PickOne(); w.shared = [1, 2]
        let list = [1, 2, 3].map { PickOne.Choice(appID: $0, minutes: 0, installed: true) }
        #expect(w.ranked(list, facts: [1: a, 2: b, 3: c], seed: 1).map(\.appID) == [1])
        w.shared = nil
        #expect(w.ranked(list, facts: [1: a, 2: b, 3: c], seed: 1).count == 3)
    }

    @Test func yearCountsOnlyItsOwnGames() {
        let inYear = Date(timeIntervalSince1970: 1_782_000_000), before = Date(timeIntervalSince1970: 1_700_000_000)   // 2026, 2023
        let s = PlayStats(games: [], steam: [SteamApp(appID: 1, name: "A", playtimeMinutes: 60, lastPlayed: inYear), SteamApp(appID: 2, name: "B", playtimeMinutes: 9000, lastPlayed: before)], sessions: [:])
        let y = YearReview(year: 2026, stats: s, days: ["2026-01-02": ["a": 7200], "2025-01-02": ["a": 7200]])
        #expect(y.games == 1 && y.top.map(\.entry.name) == ["A"] && y.measured == 120)
    }
}
