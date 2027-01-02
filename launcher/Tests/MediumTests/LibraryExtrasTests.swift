import Foundation
import Testing
@testable import Medium

// Made-up and famous games only; answers in the shape of Steam's.

private let answer = #"""
{"response":{"store_items":[
 {"appid":620,"success":1,"type":0,"name":"Portal 2",
  "basic_info":{"franchises":[620,{"name":"Portal"}],"developers":[{"name":"Valve"}],"publishers":[{"name":"Valve"}]},
  "categories":{"feature_categoryids":[67,79,65]},
  "related_items":{"demos":[{"appid":659},{"appid":659}]},
  "release":{"steam_release_date":1303190000,"original_release_date":0,"original_steam_release_date":1303100000},
  "supported_languages":[{"supported":true,"full_audio":true,"subtitles":true},{"elanguage":1,"supported":true,"subtitles":true},{"elanguage":2,"supported":true}]},
 {"appid":7,"success":1,"name":"Nothing Known"}
]}}
"""#

@Test func factsReadWhatTheStoreSays() throws {
    let f = try #require(SteamFacts.parse(Data(answer.utf8)))
    #expect(f[0].franchise == "Portal" && f[0].type == 0 && f[0].demos == [659] && f[0].makers == ["Valve", "Valve"])
    #expect(f[0].firstReleased == Date(timeIntervalSince1970: 1_303_100_000))
    #expect(f[0].voiced == [0] && f[0].subbed == [0, 1] && f[0].menus == [0, 1, 2])
    #expect(f[1].menus == nil && f[1].features == nil && f[1].demos == nil && f[1].franchise == nil)
    // A file from before these fields still loads.
    let old = #"{"appID":5,"name":"Old","tags":[],"reviews":0,"percentPositive":0,"descriptors":[],"players":[],"isGame":true,"vrOnly":false,"controller":false,"failsOnLinux":false,"fetched":0}"#
    #expect(try JSONDecoder().decode(GameFacts.self, from: Data(old.utf8)).features == nil)
}

@Test func comfortSaysOnlyWhatIsTrue() throws {
    let f = try #require(SteamFacts.parse(Data(answer.utf8)))[0]
    #expect(Comfort.features(f.features) == [.saveAnytime, .camera, .subtitles])
    #expect(Comfort.speech(f, language: 0) == .init(voices: true, subtitles: true, menus: true))
    #expect(Comfort.speech(f, language: 1) == .init(subtitles: true, menus: true))
    #expect(Comfort.speech(f, language: 2) == .init(menus: true))
    #expect(Comfort.speech(f, language: 8)?.any == false)
    #expect(Comfort.speech(GameFacts(appID: 1), language: 0) == nil)

    var filter = Comfort.Filter()
    #expect(filter.lets(nil))
    filter.features = [.saveAnytime, .camera]
    #expect(filter.lets(f, language: 1) && !filter.lets(nil) && !filter.lets(GameFacts(appID: 1)))
    filter.features.insert(.noTiming)
    #expect(!filter.lets(f, language: 1))
    filter = .init(tongue: .any)
    #expect(filter.lets(f, language: 2) && !filter.lets(f, language: 8))
    filter.tongue = .voices
    #expect(filter.lets(f, language: 0) && !filter.lets(f, language: 1))
}

@Test func theLanguageIsMediumsOrTheSystems() {
    #expect(Comfort.own(chosen: nil, medium: .de, system: ["fr-FR"]) == 1)
    #expect(Comfort.own(chosen: "", medium: .system, system: ["fr-CH"]) == 2)
    #expect(Comfort.own(chosen: "10", medium: .de, system: []) == 10)
    #expect(Comfort.own(chosen: "999", medium: .en, system: ["de-DE"]) == 0)
    for (code, n) in [("zh-Hans-CN", 6), ("zh-Hant-TW", 7), ("zh-HK", 7), ("pt-BR", 22), ("pt-PT", 11), ("es-ES", 5), ("es-MX", 27), ("nn-NO", 16), ("xx", 0)] {
        #expect(Comfort.number(for: code) == n, "\(code)")
    }
}

private func item(_ id: Int, _ name: String, _ maker: String, franchise: String? = nil, year: Int? = nil, type: Int = 0, soon: Bool = false) -> ShopItem {
    var f = GameFacts(appID: id, name: name)
    f.makers = [maker]; f.franchise = franchise; f.type = type
    f.firstReleased = year.map { Date(timeIntervalSince1970: Double($0 - 1970) * 31_556_952) }
    var i = ShopItem(facts: f)
    i.comingSoon = soon
    i.released = f.firstReleased
    return i
}

@Test func aSeriesHoldsWhatBelongsInOrder() {
    let two = item(620, "Portal 2", "Valve", year: 2011)
    let found = [item(1, "Portal Knights", "Keen Games", year: 2017), item(2, "Bridge Constructor Portal", "ClockStone", year: 2017),
                 item(400, "Portal", "Valve", year: 2007), item(3, "Portal 2 Soundtrack", "Valve", year: 2011, type: 11), two]
    #expect(Series.members(of: two, in: found, owned: []).map(\.appID) == [400, 620])

    let one = item(20900, "The Witcher: Enhanced Edition Director's Cut", "CD PROJEKT RED", year: 2007)
    let witcher = [item(292030, "The Witcher® 3: Wild Hunt", "CD PROJEKT RED", year: 2015), item(20920, "The Witcher 2: Assassins of Kings Enhanced Edition", "CD PROJEKT RED", year: 2011),
                   item(544750, "SOULCALIBUR VI", "BANDAI NAMCO", year: 2018)]
    #expect(Series.members(of: one, in: witcher, owned: []).map(\.appID) == [20900, 20920, 292030])
}

@Test func seriesRules() {
    #expect(Series.stem("Portal 2") == "Portal")
    #expect(Series.stem("Final Fantasy XIV - A Realm") == "Final Fantasy")
    #expect(Series.stem("Dark 2") == nil && Series.stem("FTL") == nil && Series.stem("Star Traders") == "Star Traders")
    #expect(Series.franchise("The Witcher Franchise") == Series.franchise("the witcher®") && Series.franchise("Series") == nil)
    // The franchise holds also where the names differ; announced games stand last.
    let base = item(1, "Lantern Keep", "A", franchise: "Lantern", year: 2018)
    let list = Series.members(of: base, in: [item(2, "Dawn of Embers", "B", franchise: "Lantern Series", soon: true), item(3, "Lantern Keep: Origins", "A", year: 2020)], owned: [])
    #expect(list.map(\.appID) == [1, 3, 2])
    // Two editions of one game: the owned one, else the newer one.
    let editions = [item(10, "Amber Road", "A", year: 2010), item(11, "Amber Road Remastered", "A", year: 2020), item(12, "Amber Road 2", "A", year: 2022)]
    #expect(Series.members(of: editions[2], in: editions, owned: []).map(\.appID) == [11, 12])
    #expect(Series.members(of: editions[2], in: editions, owned: [10]).map(\.appID) == [10, 12])
    #expect(Series.next([1, 2, 3, 4], played: [2]) == 3)
    #expect(Series.next([1, 2, 3, 4], played: [1, 3]) == 4)
    #expect(Series.next([1, 2], played: []) == nil && Series.next([1, 2], played: [2]) == nil)
}

@Test func theRefundClockRunsOnlyForNewGames() throws {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    #expect(Refund.note(nil, owned: [], now: now) == nil)
    let first = try #require(Refund.note(nil, owned: [1, 2], now: now))
    #expect(first == ["1": 0, "2": 0])
    let later = try #require(Refund.note(first, owned: [1, 3], now: now))
    #expect(later["1"] == 0 && later["2"] == 0 && later["3"] == now.timeIntervalSince1970)
    #expect(Refund.clock(seen: 0, played: 0, now: now) == nil && Refund.clock(seen: nil, played: 0, now: now) == nil)
    let seen = now.timeIntervalSince1970
    #expect(Refund.clock(seen: seen, played: 40, now: now) == .init(until: now + 14 * 86_400, left: 80, urgent: false))
    #expect(Refund.clock(seen: seen, played: 95, now: now)?.urgent == true)
    #expect(Refund.clock(seen: seen, played: 0, now: now + 12.5 * 86_400)?.urgent == true)
    #expect(Refund.clock(seen: seen, played: 120, now: now) == nil && Refund.clock(seen: seen, played: 0, now: now + 14 * 86_400) == nil)
}

@Test func almostDoneTakesTheNearlyFinished() {
    func got(_ id: String, _ share: Double, _ mine: Bool, hidden: Bool = false) -> SteamAchievement {
        SteamAchievement(id: id, name: id, detail: "how", hidden: hidden, share: share, isUnlocked: mine)
    }
    let r = AlmostDone.record([got("a", 90, true), got("b", 10, false), got("c", 40, false, hidden: true), got("d", 50, true), got("e", 5, true)], minutes: 100)
    #expect(r.unlocked == 3 && r.total == 5 && r.easiest?.name == "c" && r.easiest?.hidden == true && r.easiest?.detail == "")
    #expect(AlmostDone.qualifies(r))
    #expect(!AlmostDone.qualifies(.init(unlocked: 5, total: 5)) && !AlmostDone.qualifies(.init(unlocked: 59, total: 100)) && !AlmostDone.qualifies(.init()))
    let records = [1: r, 2: AlmostDone.Record(unlocked: 9, total: 10), 3: .init(unlocked: 9, total: 10), 4: .init(unlocked: 99, total: 100)]
    #expect(AlmostDone.list(records, owned: [1, 2, 4]).map(\.appID) == [4, 2, 1])
    #expect(AlmostDone.list(Dictionary(uniqueKeysWithValues: (1...30).map { ($0, AlmostDone.Record(unlocked: 9, total: 10)) }), owned: Set(1...30)).count == 20)

    let now = Date.now, played = [(appID: 1, minutes: 10), (appID: 2, minutes: 500), (appID: 3, minutes: 0), (appID: 4, minutes: 50)]
    let known = [2: AlmostDone.Record(fetched: now - 3600, minutes: 400), 4: .init(fetched: now - 40 * 86_400, minutes: 50)]
    #expect(AlmostDone.due(played: played, records: known, today: 0, now: now) == [4, 1])
    #expect(AlmostDone.due(played: played, records: known, today: 39, now: now) == [4])
    #expect(AlmostDone.due(played: played, records: known, today: 40, now: now).isEmpty)
}

@Test func theSecondChanceStaysForItsWeek() throws {
    let utc = ISO8601DateFormatter()
    #expect(SecondChance.week(try #require(utc.date(from: "2027-01-01T12:00:00Z"))) == 202653)
    #expect(SecondChance.week(try #require(utc.date(from: "2027-01-04T12:00:00Z"))) == 202701)
    let now = Date.now
    #expect(SecondChance.eligible(minutes: 0, lastPlayed: nil, staged: false, disliked: false, percentPositive: 75, now: now))
    #expect(!SecondChance.eligible(minutes: 90, lastPlayed: nil, staged: false, disliked: false, percentPositive: 90, now: now))
    #expect(!SecondChance.eligible(minutes: 10, lastPlayed: now - 59 * 86_400, staged: false, disliked: false, percentPositive: 90, now: now))
    #expect(!SecondChance.eligible(minutes: 10, lastPlayed: nil, staged: true, disliked: false, percentPositive: 90, now: now))
    #expect(!SecondChance.eligible(minutes: 10, lastPlayed: nil, staged: false, disliked: true, percentPositive: 90, now: now))
    #expect(!SecondChance.eligible(minutes: 10, lastPlayed: nil, staged: false, disliked: false, percentPositive: 74, now: now))

    let ranked = [(appID: 1, reason: "one"), (appID: 2, reason: "two"), (appID: 3, reason: "three")]
    var s = SecondChance.choose(.init(), ranked: ranked, week: 5)
    #expect(s.appID == 1 && s.reason == "one")
    #expect(SecondChance.choose(s, ranked: ranked.reversed(), week: 5).appID == 1)
    s.skipped.insert(1)
    s = SecondChance.choose(s, ranked: ranked, week: 5)
    #expect(s.appID == 2)
    #expect(SecondChance.choose(s, ranked: ranked, week: 5, gone: [2]).appID == 3)
    #expect(SecondChance.choose(s, ranked: ranked, week: 6).appID == 1)
    #expect(SecondChance.choose(.init(), ranked: [], week: 5).appID == nil)
}

@Test func stagesSurviveUnknownWords() throws {
    let text = #"{"games":[],"bottles":[],"stages":{"steam/620":"finished","steam/400":"someday"}}"#
    let snap = try JSONDecoder().decode(LibrarySnapshot.self, from: Data(text.utf8))
    #expect(snap.stages == ["steam/620": "finished", "steam/400": "someday"] && snap.skipped == 0)
    let again = try JSONDecoder().decode(LibrarySnapshot.self, from: JSONEncoder().encode(snap))
    #expect(again.stages == snap.stages)
    #expect(Stage(rawValue: "someday") == nil)
    #expect(try JSONDecoder().decode(LibrarySnapshot.self, from: Data(#"{"games":[]}"#.utf8)).stages == nil)
}

@Test func finishedGamesNeverComeUp() {
    var facts: [Int: GameFacts] = [:]
    for id in 1...4 { facts[id] = GameFacts(appID: id, name: "G\(id)", tags: [.init(id: 1664, weight: 1)], reviews: 900, percentPositive: 90) }
    let choices = (1...4).map { PickOne.Choice(appID: $0, minutes: 0, installed: false) }
    let ranked = PickOne().ranked(choices, facts: facts, seed: 1, stages: [1: .finished, 2: .playing, 3: .later]).map(\.appID)
    #expect(ranked == [2, 3, 4])
    var taste = Taste()
    taste.genres = [.puzzle]
    let candidates = (1...4).map { PickEngine.Candidate(facts: facts[$0]!, owned: true) }
    let chosen = PickEngine.choose(candidates, taste: taste, sources: [], facts: facts, day: 1, stages: [1: .finished, 4: .playing])
    #expect(chosen.first?.appID == 4 && !chosen.contains { $0.appID == 1 })
}

@Test func newHomeRowsStandWhereTheyBelong() {
    #expect(HomeOrder().shown.prefix(3) == [.playing, .secondChance, .picks])
    let old = HomeOrder("picks favorites collections library morePicks mostPlayed -steam").entries.map(\.section)
    #expect(old == [.playing, .secondChance, .picks, .favorites, .later, .almost, .collections, .library, .morePicks, .mostPlayed, .steam])
}

@Test func addOnsAreOrderedAndOnlyKnownOnesAreTheUsers() {
    var music = item(2, "Music", "A"); music.facts.type = 11
    var map = item(3, "Map Pack", "A"); map.facts.type = 4
    #expect(AddOnsPart.ordered([music, map]).map(\.appID) == [3, 2])
    let manifest = """
    "AppState"
    {
        "appid" "10"
        "InstalledDepots"
        {
            "11" { "manifest" "1" }
            "12" { "manifest" "2" "dlcappid" "99" }
        }
    }
    """
    #expect(AddOnsPart.installed(manifest) == [99])
}
