import AppKit
import SwiftUI
import Testing
@testable import Medium

@MainActor @Test func backFindsTheWay() {
    let nav = Navigation()
    #expect(!nav.canGoBack)
    nav.go(.allGames); nav.open(steam: 1); nav.open(settings: .runtime)
    nav.open(settings: .taste)          // another section is no step
    nav.back()
    #expect(nav.item == .steam && nav.steamAppID == 1 && nav.showsPage)
    nav.back(); #expect(nav.item == .allGames && !nav.showsPage)
    nav.back(); #expect(nav.item == .home && !nav.canGoBack)
    nav.back(); #expect(nav.item == .home)
}

@MainActor @Test func homeForgetsTheWayAndSearchClosesFirst() {
    let nav = Navigation()
    nav.go(.downloads); nav.go(.allGames); nav.home()
    #expect(!nav.canGoBack)
    nav.go(.downloads); nav.search()
    nav.back(); #expect(!nav.searching && nav.item == .downloads)
    nav.search(); nav.open(steam: 5)
    #expect(!nav.searching && nav.showsPage)
    nav.back(); #expect(nav.item == .downloads)
}

@Test func lettersAreArrowsUnlessTyping() {
    var keys = ArrowKeys()
    #expect(keys.press(13, plain: true, repeats: false, typing: { false }) == ArrowKeys.up)
    #expect(keys.press(13, plain: true, repeats: true, typing: { true }) == ArrowKeys.up)   // still held
    #expect(keys.release(13) == ArrowKeys.up && keys.release(13) == nil)
    #expect(keys.press(1, plain: true, repeats: false, typing: { true }) == nil)
    #expect(keys.press(1, plain: true, repeats: true, typing: { false }) == nil)            // began as a letter
    #expect(keys.press(0, plain: false, repeats: false, typing: { false }) == nil)          // ⌘A
    #expect(keys.press(12, plain: true, repeats: false, typing: { false }) == nil)
}

@Test func pageGlideArrivesAndStaysInside() {
    var g = PageGlide()
    g.press(1); g.advance(1 / 60, in: 0...500); g.release(step: 90)
    for _ in 0..<120 { g.advance(1 / 60, in: 0...500) }
    #expect(g.resting && g.position == 90)
    g.press(1)
    var last = g.position
    for _ in 0..<120 { g.advance(1 / 60, in: 0...500); #expect(g.position >= last && g.position <= 500.01); last = g.position }
    g.release(step: 90)
    for _ in 0..<60 { g.advance(1 / 60, in: 0...500) }
    #expect(g.resting && g.position == 500)
}

@Test func arrowsStayInTheGrid() {
    #expect(arrowTarget(.rightArrow, from: nil, columns: 4, count: 6) == 0)
    #expect(arrowTarget(.rightArrow, from: 3, columns: 4, count: 6) == nil)
    #expect(arrowTarget(.downArrow, from: 3, columns: 4, count: 6) == 5)   // shorter last row
    #expect(arrowTarget(.downArrow, from: 5, columns: 4, count: 6) == nil)
    #expect(arrowTarget(.upArrow, from: 1, columns: 4, count: 6) == nil)
    #expect(arrowTarget(.leftArrow, from: 0, columns: 0, count: 0) == nil)
}

// MARK: - Search

private func rank(_ typed: String, _ name: String) -> SearchRank? { SearchName(typed).rank(in: SearchName(name)) }

@Test func searchUnderstandsHowPeopleType() {
    #expect(rank("portal 2", "Portal 2") == .exact)
    #expect(rank("witcher 3", "The Witcher® 3: Wild Hunt") == .wordPrefix)
    #expect(rank("civ 6", "Sid Meier’s Civilization VI") == .wordPrefix)
    #expect(rank("left4dead", "Left 4 Dead 2") == .prefix)
    #expect(rank("gta v", "Grand Theft Auto V") == .initials)
    #expect(rank("stalker", "S.T.A.L.K.E.R.: Shadow of Chernobyl") == .prefix)
    #expect(rank("gotter", "Götterdämmerung") == .prefix && rank("goetter", "Götterdämmerung") == .prefix)
    #expect(rank("terarria", "Terraria") == .fuzzy)
    #expect(rank("hades", "Portal") == nil && rank("  ", "Portal") == nil)
}

@Test func searchPutsInstalledGamesFirst() {
    let index = SearchIndex<Int>([.init(item: 1, title: "Half-Life"), .init(item: 2, title: "Half-Life 2", installed: true),
                                  .init(item: 3, title: "Halo"), .init(item: 4, title: "Einstellungen", also: ["Akku"])])
    #expect(index.find(SearchName("hal")) == [2, 1, 3])
    #expect(index.find(SearchName("half life")).first == 1)   // the exact name wins
    #expect(index.find(SearchName("akku")) == [4])
    #expect(index.find(SearchName("hal"), limit: 1) == [2])
}

@Test func searchHistoryHoldsNoDoubles() {
    #expect(SearchHistory.adding(" Portal ", to: ["hades", "portal"]) == ["Portal", "hades"])
    #expect(SearchHistory.adding("x", to: ["a"]) == ["a"])
    #expect(SearchHistory.adding("neu", to: (1...9).map { "Spiel \($0)" }).count == SearchHistory.limit)
}

@Test func steamSearchSendsOnlyTheWords() throws {
    let url = try #require(SteamStoreSearch.url("a+b & c", language: "english", region: "150"))
    #expect(url.absoluteString == "https://store.steampowered.com/api/storesearch/?term=a%2Bb%20%26%20c&l=english&cc=US")
    let json = #"{"items":[{"type":"app","name":"A","id":1,"tiny_image":"http://x/y.jpg","platforms":{"windows":true}},{"type":"app","name":"A Soundtrack","id":2},{"type":"sub","name":"B","id":3},{"type":"app","name":"M","id":4,"platforms":{"windows":false}},{"type":"app","name":"A","id":1}]}"#
    let hits = SteamStoreSearch.parse(Data(json.utf8))
    #expect(hits.compactMap(\.entry.appID) == [1] && hits.first?.thumbnail == nil)
}

// MARK: - Taste

@Test func tasteSurvivesOddFiles() throws {
    let odd = #"{"genres":["puzzle","hologram"],"company":"aliens","name":"Sam","liked":[620]}"#
    let t = try JSONDecoder().decode(Taste.self, from: Data(odd.utf8))
    #expect(t.genres == [.puzzle] && t.company == Taste().company && t.name == "Sam" && t.liked == [620])
    #expect(try JSONDecoder().decode(Taste.self, from: JSONEncoder().encode(t)) == t)
    let d = try #require(UserDefaults(suiteName: "medium.test.taste"))
    defer { d.removePersistentDomain(forName: "medium.test.taste") }
    t.save(to: d); #expect(Taste.load(from: d) == t)
    Taste().save(to: d); #expect(d.data(forKey: Taste.defaultsKey) == nil)
}

@Test func suggestionsFollowTheAnswers() {
    func facts(_ id: Int, _ tags: [Int]) -> GameFacts {
        var f = GameFacts(appID: id)
        f.name = "Spiel \(id)"
        f.tags = tags.enumerated().map { .init(id: $1, weight: 100 - Double($0) * 10) }
        f.reviews = 5000; f.percentPositive = 90; f.players = [2]
        return f
    }
    var taste = Taste()
    taste.genres = [.puzzle]
    let puzzle = Taste.Genre.puzzle.tags[0], racing = Taste.Genre.racing.tags[0]
    let all = (1...6).map { PickEngine.Candidate(facts: facts($0, [puzzle]), owned: $0 % 2 == 0) } + (7...9).map { PickEngine.Candidate(facts: facts($0, [racing]), owned: false) }
    let picks = PickEngine.choose(all, taste: taste, sources: [], facts: [:], day: 1)
    #expect(Set(picks.map(\.appID)) == Set(1...6))
    #expect(picks.allSatisfy { $0.reason == Taste.Genre.puzzle.reason })
    #expect(picks == PickEngine.choose(all.reversed(), taste: taste, sources: [], facts: [:], day: 1))   // same day, same list
    taste.liked = [2]
    #expect(!PickEngine.choose(all, taste: taste, sources: [], facts: [:], day: 1).contains { $0.appID == 2 })
}


@Test func keysGoToWhatLiesInTheirDirection() {
    // Two rows of buttons, the lower one with a single wide one, and a switch far right.
    let play = NSRect(x: 300, y: 300, width: 100, height: 40), star = NSRect(x: 410, y: 303, width: 34, height: 34), more = NSRect(x: 460, y: 303, width: 90, height: 34)
    let why = NSRect(x: 180, y: 390, width: 60, height: 26), right = NSRect(x: 900, y: 392, width: 42, height: 25)
    let all = [play, star, more, why, right]
    #expect(KeyStep.right.next(from: play, among: all) == 1)
    #expect(KeyStep.right.next(from: star, among: all) == 2)
    #expect(KeyStep.right.next(from: more, among: all) == nil)
    #expect(KeyStep.left.next(from: play, among: all) == nil)
    #expect(KeyStep.down.next(from: play, among: all) == 3)
    #expect(KeyStep.up.next(from: why, among: all) == 0)
    #expect(KeyStep.up.next(from: right, among: all) == 2)
    #expect(KeyStep.up.next(from: play, among: all) == nil)
}

@MainActor @Test func upAndDownKeepTheColumn() {
    defer { KeyAim.x = nil; KeyAim.entering = false }
    KeyAim.x = KeyAim.middle(of: 3)
    #expect(KeyAim.enter(first: 0, fitting: 8, count: 20) == nil)      // came with a click, not from above
    KeyAim.entering = true
    #expect(KeyAim.enter(first: 0, fitting: 8, count: 20) == 3)
    #expect(!KeyAim.entering)
    KeyAim.entering = true
    #expect(KeyAim.enter(first: 5, fitting: 8, count: 20) == 8)        // a shelf that was scrolled
    KeyAim.entering = true
    #expect(KeyAim.enter(first: 0, fitting: 8, count: 2) == 1)         // a short one: its last cover
    KeyAim.x = nil; KeyAim.entering = true
    #expect(KeyAim.enter(first: 0, fitting: 8, count: 20) == nil)
}
