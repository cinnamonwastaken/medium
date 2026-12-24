import Foundation
import simd
import Testing
@testable import Medium

struct CouchTests {
    @Test func calibratesAWornStick() {
        var t = StickTest()
        for i in 0..<80 { let calm = t.resting(SIMD2(0.08 + Float(i % 3) * 0.004, -0.05)); #expect(calm) }
        #expect(!t.isRound)
        for i in 0..<360 { let a = Float(i) * .pi / 180; t.turning(SIMD2(0.084 + sin(a) * 0.86, -0.05 + cos(a) * 0.86)) }
        #expect(t.isRound)
        let r = t.result
        #expect(abs(r.x - 0.084) < 0.005 && abs(r.y + 0.05) < 0.001 && r.dead < 0.1 && abs(r.reach - 0.834) < 0.01)
        #expect(r.fix(SIMD2(0.09, -0.04)) == .zero)
        #expect(r.fix(SIMD2(0.94, -0.05)).x > 0.99)
    }

    @Test func heldStickStartsOver() {
        var t = StickTest()
        _ = t.resting(.zero); _ = t.resting(.zero)
        let calm = t.resting(SIMD2(0.8, 0))
        #expect(!calm)
        #expect(t.rest.isEmpty)
        #expect(t.result.reach == 1 && t.result.dead < 0.1)   // never turned: nothing invented
    }

    @Test func partsGoClockwiseFromTheTop() {
        #expect(StickTest.part(SIMD2(0, 1)) == 0 && StickTest.part(SIMD2(1, 0)) == 4 && StickTest.part(SIMD2(0, -1)) == 8 && StickTest.part(SIMD2(-1, 0)) == 12)
    }

    @Test func judgesPrices() {
        let low = LowestPrice(dollars: 1, regular: 10, date: .now)
        #expect(low.verdict(now: 0.1) == .best && low.verdict(now: 0.2) == .good && low.verdict(now: 1) == .wait && low.verdict(now: 0.75) == .wait)
        let never = LowestPrice(dollars: 9.5, regular: 10, date: .now)
        #expect(never.verdict(now: 1) == .rare && never.verdict(now: 0.9) == .best)
    }

    @Test func readsTheArchive() {
        let j = #"{"cheapestPriceEver":{"price":"0.99","date":1561485700},"deals":[{"storeID":"7","dealID":"X8sebHhbc1Ga%2B4","price":"4.99","retailPrice":"19.99"},{"storeID":"1","retailPrice":"9.99"}]}"#
        let p = LowestPrice.parse(Data(j.utf8))
        #expect(p?.dollars == 0.99 && p?.regular == 9.99)
        #expect(p?.offer?.absoluteString == "https://www.cheapshark.com/redirect?dealID=X8sebHhbc1Ga%2B4" && LowestPrice.link("a&b=/c") == nil)
        #expect(LowestPrice.parse(Data("{}".utf8)) == nil)
    }

    @Test func lobbies() {
        func f(_ l: String) -> String? { SteamWebAPI.parseFriends(["response": ["players": [["steamid": "1", "personaname": "a", "lobbysteamid": l]]]]).first?.lobby }
        #expect(f("109775241234567890") == "109775241234567890" && f("0") == nil && f("x/y") == nil)
        #expect(GameFacts(appID: 1, players: [2, 9]).isForSeveral && !GameFacts(appID: 1, players: [2]).isForSeveral)
    }
}

@Test func whatWasPlayedLastStandsFirst() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let list = [("never", Date.distantPast), ("old", now - 900), ("new", now), ("mid", now - 5)]
    #expect(LibraryStore.latest(list, \.1).map(\.0) == ["new", "mid", "old"])
    #expect(LibraryStore.latest(list, \.1, most: 1).map(\.0) == ["new"])
}

@MainActor @Test func pointerIsSlowNearTheMiddle() {
    #expect(PadPointer.step(SIMD2(0.1, 0), seconds: 1) == .zero)
    let slow = PadPointer.step(SIMD2(0.4, 0), seconds: 1).dx, quick = PadPointer.step(SIMD2(1, 0), seconds: 1).dx
    #expect(slow > 0 && slow < quick / 4)
    #expect(abs(quick - 1100) < 1)
    #expect(PadPointer.step(SIMD2(0, -1), seconds: 1).dy < 0)
}

@Test func installOrderIsWhatSteamReads() throws {
    let o = try #require(SteamLocal.order(620, name: "Portal™ 2: \"The \\ Game\"."))
    #expect(o.folder == "Portal 2 The Game")
    let app = try #require(VDF.parse(o.text)["AppState"])
    #expect(app["appid"]?.string == "620" && app["StateFlags"]?.string == "1026" && app["installdir"]?.string == o.folder)
    #expect(SteamLocal.order(7, name: "東方")?.folder == "app7")
    #expect(SteamLocal.order(7, name: "../../x")?.folder.contains("/") == false)
    #expect(SteamLocal.order(0, name: "x") == nil)
}
