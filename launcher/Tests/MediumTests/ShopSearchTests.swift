import Foundation
import Testing
@testable import Medium

@MainActor struct ShopSearchTests {
    private func item(_ id: Int, _ cents: Int?, _ discount: Int = 0, tag: Int = 9, free: Bool = false) -> ShopItem {
        var f = GameFacts(appID: id); f.name = "g\(id)"; f.tags = [.init(id: tag, weight: 10)]
        return ShopItem(facts: f, price: cents.map { .init(text: "\($0)", cents: $0, before: nil, discount: discount, ends: nil) }, isFree: free)
    }

    @Test func filtersAndOrdersWhatIsHere() {
        let all = [item(1, 1999, 10), item(2, 499), item(3, nil, free: true), item(4, 999, 75, tag: 122), item(5, nil)]
        func ids(_ q: Offers.Query) -> [Int] { q.sorted(all.filter(q.lets)).map(\.appID) }
        #expect(ids(.init()) == [1, 2, 3, 4, 5])
        #expect(ids(.init(upTo: 0)) == [3])
        #expect(ids(.init(upTo: 10, order: .cheapest)) == [3, 2, 4])
        #expect(ids(.init(sale: true, order: .discount)) == [4, 1])
        #expect(ids(.init(tag: 122)) == [4])
        #expect(Offers.Query(text: "  ").isEmpty && !Offers.Query(tag: 9).isEmpty && Offers.Query(tag: 9).steamOnly)
    }

    @Test func namesThatFitStandInFront() {
        let all = ["Sportal", "Bridge Constructor Portal", "Portal® 2"].map { Offer(store: .steam, key: $0, name: $0, link: URL(string: "https://x.example")!) }
        #expect(Offers.front(all, "portal").map(\.name) == ["Bridge Constructor Portal", "Portal® 2", "Sportal"])
        #expect(Offers.front(all, "Portal 2").first?.name == "Portal® 2" && Offers.front(all, " ") == all)
    }

    @Test func rowsForTheUser() {
        let picks = (1...4).map { item($0, 5999, $0 == 1 ? 50 : 0) }, kind = (3...12).map { item($0, $0 < 8 ? 500 : 2500, 20) }
        let rows = ForYouPart.rows(picks: picks, more: [("Few", [item(20, 100), item(21, 100)])], kinds: [("Kind", kind)], limit: 10, upTo: "Cheap", good: { _ in true }, sort: { $0 })
        #expect(rows.map(\.title) == [L("Für dich"), L("Für dich im Angebot"), "Cheap", "Kind"])
        #expect(rows[1].items.first?.appID == 1)   // the biggest discount in front
        #expect(rows[2].items.map(\.appID) == [20, 21, 5, 6, 7])   // by turns, without what the first row shows
        #expect(ForYouPart.rows(picks: [], more: [], kinds: [("Kind", kind)], limit: 10, upTo: "", good: { _ in false }, sort: { $0 }).isEmpty)
    }

    @Test func signInForSteamsPages() throws {
        func token(_ end: Double) -> String { "h." + Data(#"{"sub":"76561190000000000","exp":\#(Int(end))}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "") + ".s" }
        let site = ShopSignIn.sites[0], good = token(Date.now.timeIntervalSince1970 + 3600)
        let c = try #require(ShopSignIn.cookie(good, site))
        #expect(c.name == "steamLoginSecure" && c.domain == "store.steampowered.com" && c.isSecure && c.isHTTPOnly && c.value == "76561190000000000%7C%7C" + good)
        #expect(ShopSignIn.holds([c], site) && !ShopSignIn.holds([c], ShopSignIn.sites[1]))
        #expect(!ShopSignIn.holds([try #require(ShopSignIn.cookie(token(Date.now.timeIntervalSince1970 + 60), site))], site))
        #expect(ShopSignIn.cookie("nonsense", site) == nil)
        #expect(ShopSignIn.isSteam(URL(string: "https://store.steampowered.com/app/1")!) && !ShopSignIn.isSteam(URL(string: "https://store.steampowered.com.evil.example/")!))
    }
}
