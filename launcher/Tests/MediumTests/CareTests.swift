import Foundation
import Testing
@testable import Medium

struct CareTests {
    @Test func heatLowersAndRaisesAgain() {
        var h = HeatGuard()
        let t = Date(timeIntervalSince1970: 1_000_000)
        func step(_ s: ProcessInfo.ThermalState, _ after: Double) -> Bool { h.step(s, base: 120, limits: [30, 60, 120], now: t + after) }
        let calm = step(.nominal, 0), hot = step(.serious, 0), first = h.limit
        #expect(!calm && hot && first == 60)
        let soon = step(.serious, 20), worst = step(.critical, 30), low = h.limit, early = step(.nominal, 40)
        #expect(!soon && worst && low == 30 && !early)
        for n in 1...40 { _ = step(.nominal, 40 + Double(n) * 200) }
        let end = h.limit
        #expect(end == nil)
    }

    @Test func aLongCoolStretchForgetsEarlierHeat() {
        var h = HeatGuard()
        let t = Date(timeIntervalSince1970: 1_000_000)
        func step(_ s: ProcessInfo.ThermalState, _ after: Double) -> Bool { h.step(s, base: 0, limits: [60, 120], now: t + after) }
        _ = step(.serious, 0); let back = step(.nominal, 181)          // three minutes the first time
        _ = step(.serious, 300); let early = step(.nominal, 500), later = step(.nominal, 1400)
        _ = step(.serious, 4000); let again = step(.nominal, 4181)     // cool for long: three minutes again
        #expect(back && !early && later && again)
    }

    @Test func heatTakesNothingBelowSixtyUntilItIsCritical() {
        var h = HeatGuard()
        let t = Date(timeIntervalSince1970: 1_000_000)
        let first = h.step(.serious, base: 60, limits: [30, 60], now: t), second = h.step(.serious, base: 60, limits: [30, 60], now: t + 600), untouched = h.limit
        let worst = h.step(.critical, base: 60, limits: [30, 60], now: t + 700), low = h.limit
        #expect(!first && !second && untouched == nil && worst && low == 30)
    }

    @Test func allowingForGoodLiftsALock() {
        var r = Family.Rules()
        r.blocked["a"] = "A"; r.asks = [.init(key: "a", name: "A", date: .now)]
        r.allow("a", "A", .today); #expect(r.blocked["a"] != nil && r.asks.isEmpty)
        r.allow("a", "A", .forever); #expect(r.blocked["a"] == nil && r.grants["a"] != nil)
    }

    @Test @MainActor func lowestLimitWins() {
        let p = PowerState(onBattery: false, lowPowerMode: false, displayMaxFPS: 120)
        #expect(PlayCare.target(base: 120, heat: 60, power: p, screen: nil) == 60)
        #expect(PlayCare.target(base: 30, heat: 60, power: p, screen: nil) == 0)
        #expect(PlayCare.target(base: 0, heat: nil, power: p, screen: nil) == 0)
    }

    @Test func screensKeepTheirSettings() {
        var g = Game(name: "a", exePath: "/a.exe", bottleID: UUID())
        g.fit(screen: "Built-in"); g.profile.fpsLimit = 60; g.profile.retina = true
        g.fit(screen: "TV"); g.profile.fpsLimit = 30; g.profile.retina = false
        g.fit(screen: "Built-in"); #expect(g.profile.fpsLimit == 60 && g.profile.retina)
        g.fit(screen: "TV"); #expect(g.profile.fpsLimit == 30 && !g.profile.retina)
        g.fit(screen: ""); #expect(g.screen == "TV")
    }
}

struct OfferTests {
    private func offer(_ s: GameStore, _ n: String, _ c: Int) -> Offer { Offer(store: s, key: n, name: n, link: URL(string: "https://example.com")!, price: "\(c)", cents: c) }

    @Test func cheaperStoreFirst() {
        let m = Offers.merge([offer(.steam, "Portal 2", 999), offer(.steam, "B", 100)], [offer(.gog, "PORTAL® 2", 499)], cheapest: false)
        #expect(m.count == 2 && m[0].store == .gog && m[0].also.first?.store == .steam)
        #expect(Offers.merge([offer(.steam, "B", 500), offer(.steam, "C", 100)], [], cheapest: true).map(\.name) == ["C", "B"])
    }

    @Test func cheapSharkGiftsAndPrices() throws {
        func deal(_ store: String, _ n: String, _ price: String, _ full: String, _ at: Int, id: String = "abc%2B1%3D") -> String {
            #"{"storeID":"\#(store)","title":"\#(n)","gameID":"\#(n)","dealID":"\#(id)","salePrice":"\#(price)","normalPrice":"\#(full)","steamAppID":null,"lastChange":\#(at),"thumb":"https://x.example/a.jpg"}"#
        }
        let now = Date(timeIntervalSince1970: 2_000_000), json = Data("[\([deal("25", "gift", "0.00", "9.99", 1_900_000), deal("25", "always", "0.00", "9.99", 1_000_000), deal("7", "sale", "2.50", "10.00", 1_900_000), deal("25", "sale", "2.00", "10.00", 1_900_000), deal("3", "other", "0.00", "5.00", 1_900_000), deal("7", "bad", "0.00", "5.00", 1_900_000, id: "x&y")].joined(separator: ","))]".utf8)
        #expect(try #require(Offers.parseShark(json, freeSince: 8, now: now, currency: "USD", rate: nil)).map(\.name) == ["gift"])
        let all = try #require(Offers.parseShark(json, now: now, currency: "USD", rate: nil)), sale = try #require(all.first { $0.name == "sale" })
        #expect(all.map(\.name) == ["gift", "always", "sale"] && sale.store == .epic && sale.discount == 80 && sale.price == "$2.00")
        #expect(sale.link.absoluteString == "https://www.cheapshark.com/redirect?dealID=abc%2B1%3D")
        #expect(Offers.parseShark(Data("{}".utf8)) == nil)
        // In euros it counts in cents of its own money and stands beside Steam's; without a rate it stays dollars.
        let euro = try #require(Offers.parseShark(json, now: now, currency: "EUR", rate: 0.5)?.first { $0.name == "sale" })
        #expect(euro.cents == 100 && euro.price.hasPrefix("≈") && euro.money == "€" && euro.discount == 80)
        #expect(try #require(Offers.parseShark(json, now: now, currency: "UAH", rate: nil)?.first { $0.name == "sale" }).price == "$2.00")
    }

    @Test func ratesAndCountries() throws {
        let r = try #require(Rates.parse(Data("<Cube currency='USD' rate='1.25'/><Cube currency='GBP' rate='0.8'/><Cube currency='X' rate='1'/>".utf8)))
        #expect(r.count == 2 && Rates.perDollar("EUR", r) == 0.8 && Rates.perDollar("GBP", r) == 0.64 && Rates.perDollar("UAH", r) == nil)
        #expect(Rates.parse(Data("<html>".utf8)) == nil)
        #expect(PriceRegion.money(dollars: 10, currency: "EUR", rate: 0.8).replacing("\u{a0}", with: " ") == "≈ 8,00 €" && PriceRegion.money(dollars: 10, currency: "GBP", rate: 0.64) == "≈ £6.40")
        #expect(PriceRegion.money(dollars: 10, currency: "EUR", rate: nil) == "$10.00" && PriceRegion.money(dollars: 10, currency: "USD", rate: 1) == "$10.00")
        #expect(PriceRegion.currencies["SE"] == "EUR" && PriceRegion.currencies["PL"] == "PLN" && PriceRegion.choices.count == PriceRegion.currencies.count)
    }

    @Test func tellsOnlyOnce() {
        #expect(FreeGames.news([offer(.epic, "x", 0)], told: []).map(\.name) == ["x"])
        #expect(FreeGames.news([offer(.epic, "x", 0)], told: ["epic/x"]).isEmpty)
    }
}

struct ModTests {
    @Test func findsThePlace() {
        #expect(ModFolder.place(["Cool Mod/BepInEx/core/a.dll", "Cool Mod/winhttp.dll"], folders: ["Game_Data"], exeFolder: "") == (1, ""))
        #expect(ModFolder.place(["x/y.pak"], folders: ["Proj", "Proj/Content", "Proj/Content/Paks"], exeFolder: "Proj/Binaries/Win64") == (1, "Proj/Content/Paks/~mods"))
        #expect(ModFolder.place(["a.dll"], folders: ["BepInEx", "BepInEx/plugins"], exeFolder: "") == (0, "BepInEx/plugins"))
        #expect(ModFolder.place(["Data/a.txt"], folders: ["Data"], exeFolder: "bin") == (0, ""))
        #expect(ModFolder.place(["w/a.asi"], folders: [], exeFolder: "bin") == (1, "bin"))
    }

    @Test func backToOriginal() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appending(path: "mods-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: root) }
        let game = root.appending(path: "game", directoryHint: .isDirectory), drop = root.appending(path: "My Mod", directoryHint: .isDirectory)
        func put(_ t: String, _ u: URL) throws { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(t.utf8).write(to: u) }
        func text(_ p: String) -> String? { try? String(contentsOf: game.appending(path: p), encoding: .utf8) }
        try put("old", game.appending(path: "Data/a.txt"))
        try put("new", drop.appending(path: "Data/a.txt")); try put("more", drop.appending(path: "Data/deep/b.txt"))
        let f = ModFolder(game: game, home: root.appending(path: "home", directoryHint: .isDirectory), exeFolder: "")
        var m = try f.add(drop)
        #expect(m.files == ["Data/a.txt", "Data/deep/b.txt"])
        try f.turnOn(m, others: []); m.isOn = true
        #expect(text("Data/a.txt") == "new" && text("Data/deep/b.txt") == "more")
        var other = m; other.id = UUID(); other.isOn = false
        #expect(throws: ModError.self) { try f.turnOn(other, others: [m]) }
        try put("changed", game.appending(path: "Data/deep/b.txt"))   // the mod's own settings
        try f.turnOff(m)
        #expect(text("Data/a.txt") == "old" && text("Data/deep/b.txt") == nil)
        #expect(!fm.fileExists(atPath: game.appending(path: "Data/deep").path))
        try f.turnOn(m, others: []); #expect(text("Data/deep/b.txt") == "changed")
        try put("updated game", game.appending(path: "Data/a.txt"))
        try f.turnOff(m, updated: true); #expect(text("Data/a.txt") == "updated game")
        try f.turnOn(m, others: [])
        try put("saved by the game", game.appending(path: "Data/a.txt"))   // no update: the game's own file comes back
        try f.turnOff(m); #expect(text("Data/a.txt") == "updated game")
        // Medium ended between the files and its list: turning it off a second time must not take the game's file.
        try f.turnOn(m, others: []); try f.turnOff(m)
        try f.turnOff(m); #expect(text("Data/a.txt") == "updated game")
        try f.turnOn(m, others: []); try f.turnOn(m, others: []); try f.turnOff(m)
        #expect(text("Data/a.txt") == "updated game")
        // Medium's copy was cleaned away by hand: the mod still comes out, and it can be removed.
        do {
            let far = ModFolder(game: game, home: root.appending(path: "second", directoryHint: .isDirectory), exeFolder: "")
            let before = [text("Data/a.txt"), text("Data/deep/b.txt")]
            var lost = try far.add(drop)
            try far.turnOn(lost, others: []); lost.isOn = true
            for d in try fm.contentsOfDirectory(at: root.appending(path: "second"), includingPropertiesForKeys: nil) where d.lastPathComponent.contains(lost.id.uuidString) && d.hasDirectoryPath { try fm.removeItem(at: d) }
            try far.turnOff(lost)
            #expect([text("Data/a.txt"), text("Data/deep/b.txt")] == before)
        }
        try f.turnOn(m, others: []); m.isOn = true; try f.save([m])
        try f.putBack(comesBack: true); #expect(text("Data/a.txt") == "updated game" && f.read()[0].isOn == false)
        try f.comeBack(); #expect(text("Data/a.txt") == "saved by the game" && f.read()[0].isOn)
    }

    /// A mod that fails half way used to take the game's own files with it.
    @Test func failureLeavesTheGameAlone() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appending(path: "mods-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: root) }
        let game = root.appending(path: "game", directoryHint: .isDirectory), drop = root.appending(path: "M", directoryHint: .isDirectory)
        func put(_ t: String, _ u: URL) throws { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(t.utf8).write(to: u) }
        func text(_ p: String) -> String? { try? String(contentsOf: game.appending(path: p), encoding: .utf8) }
        for n in ["a", "b", "c"] { try put("old \(n)", game.appending(path: "Data/\(n).txt")) }
        try put("new", drop.appending(path: "Data/a.txt"))
        let f = ModFolder(game: game, home: root.appending(path: "home", directoryHint: .isDirectory), exeFolder: "")
        var m = try f.add(drop)
        m.files += ["Data/b.txt", "Data/c.txt"]   // not in Medium's copy: the second file fails, the third is never reached
        #expect(throws: (any Error).self) { try f.turnOn(m, others: []) }
        #expect(["a", "b", "c"].map { text("Data/\($0).txt") } == ["old a", "old b", "old c"])
        m.files = ["Data/a.txt"]
        try f.turnOn(m, others: []); m.isOn = true; try f.save([m])
        #expect(text("Data/a.txt") == "new")
        try f.putBack()
        #expect(text("Data/a.txt") == "old a" && f.read().map(\.isOn) == [false])
    }

    @Test func linksAreRefused() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appending(path: "mods-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: root.appending(path: "x"), withDestinationURL: URL(filePath: "/etc/hosts"))
        #expect(throws: ModError.self) { try ModFolder.files(in: root) }
    }

    @Test func pricesLookAlike() {
        #expect(SteamShop.spaced("27,99€") == "27,99\u{a0}€")
        #expect(SteamShop.spaced("27,99 €") == "27,99 €" && SteamShop.spaced("$9.99") == "$9.99" && SteamShop.spaced(nil) == nil)
    }

    @Test func easiestAchievements() {
        func a(_ i: String, _ s: Double, _ done: Bool = false, _ hidden: Bool = false) -> SteamAchievement { .init(id: i, name: i, detail: "", hidden: hidden, share: s, isUnlocked: done) }
        #expect(SteamAchievement.easiest([a("a", 5), a("b", 80, true), a("c", 40), a("d", 60, false, true), a("e", 50)], count: 2).map(\.id) == ["e", "c"])
    }
}
