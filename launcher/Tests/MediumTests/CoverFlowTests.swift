import CoreGraphics
import Testing
@testable import Medium

/// The arrows beside the covers came and went on the way to the button.
@Test func arrowsShowOnlyOnTheSideTheMouseIsOn() {
    func at(_ x: CGFloat, _ y: CGFloat) -> Int { CoverFlow.arrow(at: CGPoint(x: x, y: y), width: 1000, height: 400) }
    #expect(at(100, 200) == -1 && at(900, 200) == 1 && at(500, 200) == 0)
    for x in [CGFloat(10), 500, 990] { #expect(at(x, 401) == 0 && at(x, -1) == 0) }
    #expect(at(-5, 200) == 0 && at(1005, 200) == 0)
}

/// macOS keeps a drawing of each letter at each tilt: with free angles Home's name filled 4 MB more with every game.
@Test func lettersTurnInFewSteps() {
    let tilts = Set((0...1000).flatMap { [LetterTurn.tilt(Double($0) / 1000, 0), LetterTurn.tilt(1, Double($0) / 1000)] })
    #expect(tilts.count <= 21)
    #expect(LetterTurn.tilt(1, 0) == 0)
}
