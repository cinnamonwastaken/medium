import AppKit
import Testing
@testable import Medium

/// Covers at rest load nothing. Twice they could go on without end: two rows of different sizes threw out each other's pictures, and a
/// picture that macOS had no shared memory for was asked for again at once, while every cover stayed blurred.
@Suite(.serialized) @MainActor struct CoverStageTests {
    private let list = (0..<40).map { CatalogEntry(Game(name: "Game \($0)", exePath: "/\($0).exe", bottleID: UUID()), detail: "") }

    private func row(_ height: CGFloat) -> (CoverStageView, NSWindow) {
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1470, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        let v = CoverStageView(frame: CGRect(x: 0, y: 0, width: 1470, height: 700)); w.contentView = v
        v.show(list, selected: list[20].id, coverHeight: height)
        return (v, w)
    }
    /// Lets them load until a while has passed without a new picture; how many came after that.
    private func settled(_ rows: [CoverStageView]) async -> Int {
        func wait(_ n: Int) async { for _ in 0..<n { rows.forEach { $0.layout() }; try? await Task.sleep(for: .milliseconds(8)) } }
        let pictures = CoverPictures.shared
        for _ in 0..<60 { let before = pictures.made; await wait(12); if pictures.made == before { break } }
        let before = pictures.made
        await wait(40)
        return pictures.made - before
    }
    private func isSharp(_ height: Int) -> Bool { CoverPictures.shared[CoverPictures.key(list[20], height)] != nil }

    @Test func twoRowsKeepTheirPictures() async {
        CoverPictures.shared.clear()
        let (a, w1) = row(330), (b, w2) = row(110)
        #expect(await settled([a, b]) == 0)
        #expect(isSharp(360) && isSharp(120))
        w1.contentView = nil; w2.contentView = nil
    }

    @Test func coversGetSharpWithoutSharedMemory() async {
        CoverPictures.shared.clear()
        SharedPixels.refused = true; defer { SharedPixels.refused = false }
        let (a, w) = row(330)
        #expect(await settled([a]) == 0)
        #expect(isSharp(360))
        w.contentView = nil
    }
}
