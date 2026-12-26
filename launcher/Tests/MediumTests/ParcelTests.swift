import Foundation
import Testing
@testable import Medium

/// Texts both editions have to read; windows/Tests/Tests.cs has the same ones.
@Test func parcelsComeBackAsTheyWere() throws {
    let design = CaseDesign(style: .metal, color: 0x17181C, finish: .gloss, sticker: .star, disc: .gold)
    let all = [
        Parcel(kind: .game, from: "Mia", note: "Das musst du spielen! 🎮 „äöü“", games: [.init(id: 620, name: "Portal 2")]),
        Parcel(kind: .list, title: "Für zwei", from: "Mia", games: [.init(id: 620, name: "Portal 2"), .init(name: "Ein eigenes Spiel")]),
        Parcel(kind: .look, title: "Gold | Nacht", design: design, shelf: Shelf(floor: .strong, spacing: .wide, lean: .flat, spin: .still, showsDisc: false)),
        Parcel(kind: .gift, from: "Mia", note: "Alles Gute!", games: [.init(id: 620, name: "Portal 2")], design: design),
    ]
    for p in all {
        let back = try Parcel.read("Schau mal:\n" + p.code + "\nBis später"); #expect(back == p)
        #expect(throws: Parcel.Trouble.broken) { try Parcel.read(String(p.code.dropLast(9))) }
    }
    // The same four, made by the Windows edition.
    let windows = [
        "MEDIUM1-q1bKzsxLUbJSSk/MTVXSUUorys8F8nwzE4GcvPySVCDHJbFYIbe0uLhEIaVUobggMzUnNU9RIabUxcLYGUi6OboqPGqYd3jJ4W2H9zxqmAPUCDKsWMkqulopE2i2mZEB0CyQ+VZKAflFJYk5CkZKtbG1AA",
        "MEDIUM1-q1bKzsxLUbJSysksLlHSUSrJLMlJBXLdDu8pUqgqT80EiqUV5ecChXwzE4Gc9MTc1GIlq+hqpUygNjMjAx2lPKAQUD4gv6gkMUfBSKlWpxom5pqZp5CamZ6al1qsEFyQmZqjVBtbCwA",
        "MEDIUM1-DcuxDsJQCIXhV2mYZbiTxtXBSd/hptBbUgRTSDqo7y7j+XO+D2xiBFdQ9w1OkJLKNe+uNH2nZ5/XrEwcMqz6o+GLsyu2c7u0Gw71CDSPtxhjZN/R+MBRvFisrEupyN1t4CHEuGjPOopqMZKY4fcH",
        "MEDIUM1-FY2xDsIwDER/pXjGEukAqBtiYKrEjhgixY0sEhvFQQxV/x0zvtPduxVeLAkmyLx02MPStDrNHB1EOzlcSiEbbp9OOw8TGWf5dwJW6rFgOIVzuGIuaoai9mYhtB4bCn0xa0k+y7GSwfRYgf3uOB5c75F77trcMoywPbcf"
    ]
    for (p, code) in zip(all, windows) { let back = try Parcel.read(code); #expect(back == p) }
    let made = ProcessInfo.processInfo.environment["PARCELS"]
    if let made { try all.map(\.code).joined(separator: "\n").write(toFile: made, atomically: true, encoding: .utf8) }
}

@Test @MainActor func discsTravelAsLinksAndFiles() throws {
    let p = Parcel(kind: .game, from: "Mia", note: String((0..<40).map { Character(UnicodeScalar(0x3040 + $0 * 7)!) }), games: [.init(id: 620, name: "Portal 2: \"Zwei\"/2")])
    #expect(p.code.wholeMatch(of: /MEDIUM1-[A-Za-z0-9_-]+/) != nil && p.fitsLink && p.message.hasSuffix(Parcel.page + "#" + p.code))
    #expect(!p.fileName.contains(/[:"\/]/) && p.fileName.hasSuffix(".medium"))
    #expect(try Parcel.read(p.message) == p && Parcel.read("medium://open/" + p.code) == p)
    let f = try p.file(); defer { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
    Arrivals.shared.take([f]); #expect(try Parcel.read(#require(Arrivals.shared.text)) == p)
    Arrivals.shared.text = nil; Arrivals.shared.take([URL(string: "medium://pair/x")!, URL(string: "https://example.com/#" + p.code)!]); #expect(Arrivals.shared.text == nil)
    Arrivals.shared.take([URL(string: "medium://open/" + p.code + "/")!]); #expect(try Parcel.read(#require(Arrivals.shared.text)) == p); Arrivals.shared.text = nil
    #expect(!Parcel(kind: .list, title: "x", games: (1...200).map { .init(id: $0 * 7919, name: "Spiel \($0 * 104729 % 9973)") }).fitsLink)
}

@Test func parcelsFromStrangersAreReadWithCare() throws {
    for bad in ["", "Hallo", "MEDIUM2-abc"] { #expect(throws: Parcel.Trouble.nothing) { try Parcel.read(bad) } }
    for bad in ["MEDIUM1-", "MEDIUM1-????", "MEDIUM1-AAAA"] { #expect(throws: Parcel.Trouble.broken) { try Parcel.read(bad) } }
    // Too much of everything, control characters, text that turns around, impossible numbers.
    let much = Parcel(kind: .list, title: String(repeating: "t", count: 500), from: "a\u{202E}b\nc", note: String(repeating: "n", count: 9_000), games: (0..<900).map { .init(id: $0 == 0 ? -5 : $0, name: "Spiel \($0)") })
    let p = try Parcel.read(much.code)
    #expect(p.title.count == Parcel.longName && p.from == "ab c" && p.note.count == Parcel.longNote && p.games.count == Parcel.mostGames && p.games[0].id == nil)
    // A gift without a case is none; a single design's own code is a look.
    #expect(throws: Parcel.Trouble.broken) { try Parcel.read(Parcel(kind: .gift, games: [.init(id: 620, name: "Portal 2")]).code) }
    #expect(try Parcel.read("Hier: M1-metal-17181C-gloss-nospine-star-new-gold").design == CaseDesign(code: "M1-metal-17181C-gloss-nospine-star-new-gold"))
    #expect(much.code.count < 6_000)
}

@Test @MainActor func savedLooksCanBeChangedAndTaken() throws {
    let name = "medium.test.looks", store = try #require(UserDefaults(suiteName: name)); store.removePersistentDomain(forName: name); defer { store.removePersistentDomain(forName: name) }
    let d = Designs(store); d.set(CaseDesign(style: .metal)); d.save(as: "A"); #expect(d.base == "A")
    d.set(CaseDesign(style: .box)); d.save(as: "B")
    d.use(d.saved[0]); d.set(CaseDesign(style: .jewel)); #expect(d.base == "A")
    d.change(d.saved[0]); #expect(d.saved.map(\.title) == ["A", "B"] && d.saved[0].design.style == .jewel)
    d.change(d.saved[0], to: "B"); #expect(d.saved.map(\.title) == ["B 2", "B"] && Designs(store).base == "B 2")   // never over another one
    let got = try #require(d.add("B", CaseDesign(style: .acrylic, finish: .foil), Shelf())); #expect(got.title == "B 3" && d.saved.count == 3)
    #expect(d.add("X", CaseDesign(style: .acrylic, finish: .foil), Shelf()) == got && d.saved.count == 3)
    d.use(got); d.drop(got); #expect(d.base == nil && Designs(store).saved.count == 2)
}

@Test func stickersHaveOneTextOnBothEditions() {
    let text = "trophy:300,250,320,-12;star:720,820,260,15", all = Sticker.read(text)
    #expect(all.count == 2 && all[0] == Sticker("trophy", x: 300, y: 250, size: 320, turn: -12) && Sticker.text(all) == text)
    #expect(Sticker.read("star:9000,-4,5000,370") == [Sticker("star", x: 1000, y: 0, size: 1000, turn: 10)])
    #expect(Sticker.read("star:1,2,3;star:a,b,c,d;:1,2,3,4;star:1,2,300,99999999999").isEmpty)
    #expect(Sticker.read(Array(repeating: "star:1,2,300,0", count: 50).joined(separator: ";")).count == Sticker.most)
    let own = "own-0123456789abcdef:1,2,300,0"
    #expect(Sticker.read(own).count == 1 && Sticker.read(own, own: false).isEmpty && Sticker.read("own-../../0123456789:1,2,300,0").isEmpty)
    #expect(Sticker(CaseSticker.none) == nil)
}

@Test func steamsWindowTitlesAreReadInEveryLanguage() {
    func of(_ t: String) -> String? { SteamHush.title(in: Data(t.utf8)) }
    let key = #""GameAction_LaunchingDialog_Title":"#
    #expect(of(#"{"a":"b","# + key + #""Launching…","c":1}"#) == "Launching…")
    #expect(of(key + #""Wird gestartet\u00a0…""#) == "Wird gestartet\u{A0}…")
    #expect(of(key + #""a \"b\" \\","x":"y""#) == #"a "b" \"#)
    for bad in ["", key, key + "\"open", key + "\"\"", key + "12"] { #expect(of(bad) == nil) }
}


@Test func giftsCarryTheirStickers() throws {
    var p = Parcel(kind: .gift, games: [.init(id: 620, name: "Portal 2")]); p.design = CaseDesign(code: "M1-metal-17181C-gloss-nospine-star-new-gold")
    p.stickers = Sticker.read("trophy:300,250,320,-12;own-0123456789abcdef:1,2,300,0")
    #expect(try Parcel.read(p.code).stickers?.map(\.kind) == ["trophy"])   // own pictures stay where they are
    p.stickers = []; #expect(try Parcel.read(p.code).stickers == [])
}

/// The same code stands in windows/Tests/Tests.cs.
@Test func packagesKeepTheirPaper() throws {
    let p = try Parcel.read("MEDIUM1-FY69CsIwFEZfJdw5kfw0EtPJ4uDiLCIOscY2SBNJo0VK393b8XA-Ps4MrxAfYKFzgwcKz5wGpFNwCDEVj3BJH9K7ryclkZJ_pPRh3KCesnujPgt2aPR-17Deu1xGdk8T2hTRta5YoTU1SlOpOGVC1l1njebUSE4l51Twus1pitZsOVW4EShFhQ9r0gj2OkPAQiEqrXACcS21cHQPtMtt-QM"), w = try #require(p.wrapping)
    #expect(w.code == "W1-DB5A9B-hearts-bow" && w.stickers.map(\.kind) == ["cat", "gg", "crown"] && p.paper == w)
    #expect(try Parcel.read(p.code) == p)
    // The user's own pictures stay where they are.
    var own = p; own.wrapping?.stickers.append(Sticker("own-0123456789abcdef", x: 1, y: 2)); #expect(try Parcel.read(own.code) == p)
    for bad in ["", "W1-DB5A9B-hearts", "W1-DB5A9B-lava-bow", "W1-XYZXYZ-dots-bow", "W2-DB5A9B-dots-bow", "W1-DB5A9B-dots-maybe"] { #expect(Wrapping(code: bad) == nil) }
    for c in Wrapping.colors { for q in Wrapping.Pattern.allCases { #expect(Wrapping(code: Wrapping(color: c, pattern: q, bow: true).code) == Wrapping(color: c, pattern: q, bow: true)) } }
    // Older ones say nothing about their paper.
    let old = Parcel(kind: .game, games: [.init(id: 620, name: "Portal 2")]); #expect(try Parcel.read(old.code).wrapping == nil && old.paper.pattern == .plain && !old.paper.bow)
    let gift = Parcel(kind: .gift, games: [.init(id: 620, name: "Portal 2")], design: CaseDesign(style: .metal, color: 0x2F6BDE)); #expect(gift.paper == Wrapping(color: 0x2F6BDE, pattern: .play, bow: true))
}

@Test func aPackageIsOpenInTheMiddle() throws {
    for q in Wrapping.Pattern.allCases {
        let i = try #require(Sleeve.front(Wrapping(color: 0x2F6BDE, pattern: q), side: 200)).cg, c = try #require(CoverPictures.canvas(200, 200)); c.draw(i, in: CGRect(x: 0, y: 0, width: 200, height: 200))
        let d = try #require(c.data).assumingMemoryBound(to: UInt8.self), row = c.bytesPerRow; func alpha(_ x: Int, _ y: Int) -> UInt8 { d[y * row + x * 4 + 3] }
        // As far from the left as from the right, and from the top as from the bottom.
        let across = (0..<200).filter { alpha($0, 100) < 200 }, down = (0..<200).filter { alpha(100, $0) < 200 }
        #expect(try abs(#require(across.first) + #require(across.last) - 199) <= 1 && abs(#require(down.first) + #require(down.last) - 199) <= 1 && across.count > 100)
    }
    #expect(MailPose.opening(0) == MailPose() && MailPose.opening(MailPose.opens) == MailPose(tied: 0, rise: 1, gone: 1, turn: 1, land: 1))
}
