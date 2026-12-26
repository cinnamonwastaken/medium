import Foundation
import Testing
@testable import Medium

@MainActor @Test func stickersForAllGamesShowWhereACaseHasNone() {
    let store = UserDefaults(suiteName: "studio-\(UUID())")!, d = Designs(store), e = CatalogEntry(SteamApp(appID: 10, name: "A"), detail: "", installed: false)
    var brings = CaseDesign(); brings.sticker = .star
    d.set(common: [Sticker("star", x: 0, y: 500)]); #expect(d.shown(on: e)?.first?.x == 0 && Designs(store).shown(on: e)?.count == 1)
    d.set(stickers: [], for: "steam:10"); #expect(d.shown(on: e) == [])   // peeled off on purpose
    d.set(stickers: nil, for: "steam:10"); d.set(brings, for: "steam:10"); #expect(d.shown(on: e) == nil)   // its design brings one along
    d.save(as: "A"); d.use(LookTheme.all[0]); #expect(d.commonStickers == nil)
    let again = Designs(store); again.use(again.saved[0]); #expect(again.commonStickers?.count == 1)
}

@Test func gamesOfSteamForMacAreFoundByTheirFolder() {
    let p = MacGames.place("/Users/a/Library/Application Support/Steam/steamapps/common/Bongo Cat/BongoCat.app")
    #expect(p?.library == "/Users/a/Library/Application Support/Steam/steamapps" && p?.folder == "Bongo Cat")
    #expect(MacGames.place("/Applications/Medium.app") == nil && MacGames.place("/b/drive_c/Steam/steamapps/common/X/x.exe") == nil)
}
