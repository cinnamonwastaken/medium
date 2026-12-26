import Foundation
import CoreGraphics
import Testing
@testable import Medium

/// A cover's small and sharp pictures replace each other on screen, so the case must sit in the same place.
@Test func coversSitInTheSamePlaceAtEverySize() throws {
    func edges(_ height: CGFloat) throws -> (top: Double, left: Double) {
        let cg = try #require(CoverPictures.draw(nil, wide: false, name: nil, height: height, design: CaseDesign())?.cg)
        let data = try #require(cg.dataProvider?.data) as Data
        func solid(_ x: Int, _ y: Int) -> Bool { data[y * cg.bytesPerRow + x * 4 + 3] > 200 }
        let top = try #require((0..<cg.height).first { solid(cg.width / 2, $0) })
        let left = try #require((0..<cg.width).first { solid($0, cg.height / 2) })
        return (Double(top) / Double(cg.height), Double(left) / Double(cg.width))
    }
    let sharp = try edges(480)
    for h in [90.0, 240, 360] {
        let e = try edges(h)
        // Within one pixel of the smaller picture.
        #expect(abs(e.top - sharp.top) < 1 / (h * 2.6))
        #expect(abs(e.left - sharp.left) < 1 / (h * 1.7))
    }
}
