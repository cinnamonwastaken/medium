import CoreGraphics
import Foundation
import Testing
@testable import Medium

/// The same made-up answers stand in windows/Tests/CoverSearchTests.cs.
@Suite struct CoverSearchTests {
    private let wiki = #"{"query": {"pages": [{"index": 2, "title": "Minecraft Legends", "description": "2023 video game", "thumbnail": {"source": "https://upload.wikimedia.org/a.png", "width": 300, "height": 450}}, {"index": 1, "title": "Minecraft", "description": "2011 video game"}, {"index": 3, "title": "Steve (Minecraft)", "description": "Video game character", "thumbnail": {"source": "https://upload.wikimedia.org/b.png", "width": 300}}, {"index": 4, "title": "Minecraft Dungeons (game)", "description": "Video game", "thumbnail": {"source": "https://wikimedia.org.evil.example/c.png", "width": 300}}, {"index": 5, "title": "Sand", "description": "Material", "thumbnail": {"source": "https://upload.wikimedia.org/d.png", "width": 300}}]}}"#
    private let files = #"{"query": {"pages": [{"title": "File:Commons-logo.svg", "imageinfo": [{"mime": "image/svg+xml", "thumburl": "https://upload.wikimedia.org/commons.png"}]}, {"title": "File:Minecraft logo.svg", "imageinfo": [{"mime": "image/svg+xml", "thumburl": "https://upload.wikimedia.org/logo.png"}]}, {"title": "File:Minecraft cover.ogg", "imageinfo": [{"mime": "audio/ogg", "thumburl": "https://upload.wikimedia.org/x.png"}]}]}}"#

    @Test func namesThatFit() {
        #expect(CoverSearch.likeness("Baldur's Gate", "baldurs gate") == 1 && CoverSearch.likeness("The Witcher", "Witcher") == 1 && CoverSearch.likeness("Pokémon", "pokemon") == 1)
        #expect(CoverSearch.likeness("Portal", "Hades") == 0 && CoverSearch.likeness("", "Hades") == 0)
        func f(_ t: String) -> FoundCover { FoundCover(title: t, source: .steam, steamID: t.count) }
        #expect(CoverSearch.rank([f("Portal Reloaded"), f("Sand"), f("Portal"), f("Portal")], for: "Portal").map(\.title) == ["Portal", "Portal Reloaded"])
    }
    @Test func onlyGamesAndOnlyWikimedia() {
        let (found, bare) = CoverSearch.parse(Data(wiki.utf8))
        #expect(found.map(\.title) == ["Minecraft Legends"] && bare == ["Minecraft", "Minecraft Dungeons (game)"])
        #expect(CoverSearch.parseFiles(Data(files.utf8), of: "Minecraft").compactMap(\.picture?.lastPathComponent) == ["logo.png"])
        #expect(CoverSearch.parse(Data("nonsense".utf8)).found.isEmpty)
    }
    private func picture(_ w: Int, _ h: Int, alpha: CGFloat, grey: CGFloat) -> CGImage {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: alpha)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage()!
    }
    @Test func everyPictureFitsTheCase() throws {
        let upright = try #require(CoverSearch.upright(picture(400, 600, alpha: 1, grey: 0.5))); #expect(upright.width == 400 && upright.height == 600)
        let wide = try #require(CoverSearch.upright(picture(600, 200, alpha: 1, grey: 0.5))); #expect(wide.width == 600 && wide.height == 900)
    }
}
