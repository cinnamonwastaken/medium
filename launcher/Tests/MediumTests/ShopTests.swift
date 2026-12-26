import Foundation
import Testing
@testable import Medium

private func json(_ s: String) -> Data { Data(s.utf8) }
private func dict(_ s: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: json(s)) as? [String: Any]) ?? [:] }

@Test func shopListTakesSingleGamesOnce() {
    let html = #"<a data-ds-appid=\"10\"></a><a data-ds-appid=\"20,30\"></a><a data-ds-appid=\"10\"></a><a data-ds-appid=\"40\"></a>"#
    #expect(SteamShop.parseList(json(#"{"success":1,"results_html":""# + html + #""}"#)) == [10, 40])
    #expect(SteamShop.parseList(json("<html>")) == nil)
}

@Test func linuxReportReadsAntiCheatFirst() {
    #expect(SteamShop.parseReport(json(##"{"success":1,"results":{"steamos_resolved_category":3,"resolved_items":[{"loc_token":"#SteamDeckVerified_TestResult_UnsupportedAntiCheatConfiguration"}]}}"##)) == .antiCheat)
    #expect(SteamShop.parseReport(json(#"{"success":1,"results":[]}"#)) == .untested)
    #expect(SteamShop.parseReport(json(#"{"success":2}"#)) == nil)
}

@Test func friendsAndWishlistAreRead() {
    let f = SteamWebAPI.parseFriends(dict(#"{"response":{"players":[{"steamid":"1","personaname":"A","personastate":1,"gameextrainfo":"Hades"},{"steamid":"2","personaname":"B","personastate":0,"avatarfull":"http://x/y.jpg"},{"steamid":"3"}]}}"#))
    #expect(Set(f.map(\.id)) == ["1", "2"])
    #expect(f.first { $0.id == "1" }?.presence == .playing)
    #expect(f.first { $0.id == "2" }?.presence == .offline)
    #expect(f.first { $0.id == "2" }?.avatar == nil)   // no plain http
    #expect(SteamWebAPI.parseWishlist(dict(#"{"response":{"items":[{"appid":5,"priority":0},{"appid":6,"priority":2},{"appid":7,"priority":1}]}}"#)) == [7, 6, 5])
}

@Test func salesAreToldOnce() {
    func item(_ cents: Int, _ discount: Int) -> ShopItem {
        var f = GameFacts(appID: 1); f.name = "X"
        return ShopItem(facts: f, price: .init(text: "\(cents)", cents: cents, before: nil, discount: discount, ends: nil))
    }
    var seen: [Int: Shop.Seen] = [:]
    #expect(Shop.sales([item(1000, 0)], &seen).isEmpty)
    #expect(Shop.sales([item(500, 50)], &seen).count == 1)
    #expect(Shop.sales([item(500, 50)], &seen).isEmpty)
    #expect(Shop.sales([item(400, 60)], &seen).count == 1)   // even cheaper
    #expect(Shop.sales([item(1000, 0)], &seen).isEmpty)
    #expect(Shop.sales([item(500, 50)], &seen).count == 1)   // a new sale
}

@MainActor @Test func ratingTrustsTheSurestSource() {
    func rate(_ change: (inout RunRating.Input) -> Void) -> RunRating.Level {
        var i = RunRating.Input(chip: SystemInfo.chip); change(&i); return RunRating.rate(i).level
    }
    #expect(rate { $0.report = .works; $0.directX = 11 } == .good)
    #expect(rate { $0.report = .antiCheat; $0.directX = 11 } == .no)
    #expect(rate { $0.antiCheat = ["Vanguard"] } == .no)
    #expect(rate { $0.nativeMac = true; $0.report = .fails } == .native)
    #expect(rate { _ in } == .unsure)
    let round = PlaySession(date: .now, seconds: 1500, averageFPS: 60, onePercentLow: 50, stutters: 0, curve: [], settings: nil)
    #expect(rate { $0.report = .fails; $0.sessions = [round] } == .proven)   // it ran here
}

@Test func tuningTriesLowerLimitsAndKeepsTheBest() {
    func round(_ limit: Int, fps: Double, low: Double, stutters: Int, seconds: Double = 300) -> PlaySession {
        PlaySession(date: .now, seconds: seconds, averageFPS: fps, onePercentLow: low, stutters: stutters, curve: [], settings: SessionSettings(fpsLimit: limit))
    }
    let limits = [30, 40, 60, 120]
    #expect(AutoTune.next(limit: 0, sessions: [round(0, fps: 50, low: 20, stutters: 40, seconds: 60)], limits: limits) == .wait)
    #expect(AutoTune.next(limit: 0, sessions: [round(0, fps: 58, low: 55, stutters: 1)], limits: limits) == .keep(0))
    let rough = round(0, fps: 52, low: 20, stutters: 40)
    #expect(AutoTune.next(limit: 0, sessions: [rough], limits: limits) == .tryNext(40))
    #expect(AutoTune.next(limit: 40, sessions: [rough, round(40, fps: 40, low: 38, stutters: 1)], limits: limits) == .keep(40))
    let still = round(40, fps: 39, low: 22, stutters: 20)
    #expect(AutoTune.next(limit: 40, sessions: [rough, still], limits: limits) == .keep(40))   // 30 is too far below 52
    #expect(AutoTune.next(limit: 0, sessions: [round(0, fps: 55, low: 20, stutters: 40)], limits: [30, 60]) == .keep(0))
    #expect(AutoTune.next(limit: 30, sessions: [rough, still, round(30, fps: 30, low: 15, stutters: 60)], limits: limits) == .keep(40))
}

@Test func tuningTakesTheLimitsOfTheGamesScreen() {
    let screens = [(name: "Built-in", hz: 120), (name: "External", hz: 60)]
    #expect(AutoTune.rate(of: "External", among: screens, else: 120) == 60)
    #expect(AutoTune.rate(of: nil, among: screens, else: 120) == 120)
    #expect(AutoTune.rate(of: "Gone", among: screens, else: 120) == 120)
    #expect(Preferences.fpsChoices(hz: 60) == [30, 60])
    #expect(Preferences.fpsChoices(hz: 120) == [30, 40, 60, 120])
    let rough = PlaySession(date: .now, seconds: 300, averageFPS: 50, onePercentLow: 20, stutters: 40, curve: [], settings: SessionSettings(fpsLimit: 0))
    // 40 does not fit into 60 Hz, and 30 is too far below 50.
    #expect(AutoTune.next(limit: 0, sessions: [rough], limits: Preferences.fpsChoices(hz: 60)) == .keep(0))
}

@Test func openingSoundsAreInTheProject() {
    let dir = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/Sounds").standardizedFileURL
    for e in ["opening"] { #expect(FileManager.default.fileExists(atPath: dir.appending(path: "\(e).m4a").path)) }
}

@Test func everyCaseCanBeDrawn() {
    for s in CaseStyle.allCases { #expect(CoverPictures.draw(nil, wide: false, name: "Medium", height: 120, style: s) != nil) }
}

@Test func homeOrderSurvivesUnknownWords() {
    var o = HomeOrder("library -steam nonsense library")
    #expect(o.shown.first == .library)
    #expect(!o.shown.contains(.steam))
    #expect(o.entries.count == HomeSection.allCases.count)
    o.entries.swapAt(0, 1)
    #expect(HomeOrder(o.text) == o)
    #expect(HomeOrder("") == HomeOrder())
}

@Test func breaksAreRemindedOncePerSpan() {
    #expect(PlayReminder.due(minutes: 59, every: 60, told: 0) == nil)
    #expect(PlayReminder.due(minutes: 60, every: 60, told: 0) == 1)
    #expect(PlayReminder.due(minutes: 90, every: 60, told: 1) == nil)
    #expect(PlayReminder.due(minutes: 121, every: 60, told: 1) == 2)
    #expect(PlayReminder.due(minutes: 500, every: 0, told: 0) == nil)
}

@Test func pickForMeFollowsTheMood() {
    func facts(_ id: Int, _ tag: Int) -> GameFacts { var f = GameFacts(appID: id); f.tags = [.init(id: tag, weight: 100)]; f.percentPositive = 90; return f }
    let list = [1, 2, 3].map { PickOne.Choice(appID: $0, minutes: 60, lastPlayed: nil, installed: true) }
    let all = [1: facts(1, 1654), 2: facts(2, 4026), 3: facts(3, 1742)]
    for seed in 0..<20 {
        #expect(PickOne(mood: .relaxed).ranked(list, facts: all, seed: seed).first?.appID == 1)
        #expect(PickOne(mood: .challenge).ranked(list, facts: all, seed: seed).first?.appID == 2)
    }
    #expect(PickOne().ranked(list, facts: [:], seed: 1).isEmpty)
}

@Test func everyDiscCanBePrinted() {
    for s in DiscStyle.allCases { #expect(DiscLayer.printed(art: nil, clean: false, style: s) != nil) }
}

@Test func friendsAndAchievementsComeWithTheQRSignIn() {
    func dict(_ s: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any] }
    #expect(SteamWebAPI.parseFriendIDs(dict(#"{"response":{"friendslist":{"friends":[{"ulfriendid":"11","efriendrelationship":3},{"ulfriendid":"12","efriendrelationship":2}]}}}"#)) == ["11"])
    let f = SteamWebAPI.parseLinkDetails(dict(#"{"response":{"accounts":[{"public_data":{"steamid":"11","persona_name":"A","sha_digest_avatar":"/////////////////////////wA="},"private_data":{"persona_state":1,"game_id":"620","game_extra_info":"Portal 2"}},{"public_data":{"steamid":"12","persona_name":"B"},"private_data":{"last_seen_online":1700000000}},{"public_data":{"steamid":"13"}}]}}"#))
    #expect(f.map(\.presence) == [.playing, .offline] && f[0].gameID == 620 && f[1].lastSeen != nil && f[1].avatar == nil)
    #expect(f[0].avatar?.absoluteString.hasSuffix("/ffffffffffffffffffffffffffffffffffffff00_full.jpg") == true)
    let all = dict(#"{"response":{"achievements":[{"internal_name":"X","internal_key":1},{"internal_name":"Y"}]}}"#)
    let mine = SteamWebAPI.named(dict(#"{"response":{"achievements":[{"internal_key":1,"unlocked":true,"unlock_time":1700000000},{"unlocked":false}]}}"#), in: all)
    let list = SteamWebAPI.parseAchievements(all, mine: mine, appID: 620)
    #expect(list.first?.id == "X" && list.first?.isUnlocked == true && list.last?.isUnlocked == false)
}

@Test func absurdSharkPricesAreLeftOut() {
    let deals = #"[{"storeID":"7","title":"A","dealID":"a","salePrice":"inf","normalPrice":"10"},{"storeID":"25","title":"B","dealID":"b","salePrice":"1e300","normalPrice":"10"}]"#
    #expect(Offers.parseShark(json(deals), currency: "USD", rate: 1) == [])
}

@Test func priceLimitNeedsARateOnlyInOtherMoney() {
    #expect(!Offers.canLimit(20, currency: "COP", rate: nil))
    #expect(Offers.canLimit(20, currency: "USD", rate: nil))
    #expect(Offers.canLimit(0, currency: "COP", rate: nil))
    #expect(Offers.canLimit(nil, currency: "COP", rate: nil))
}
