import Foundation
import Testing
@testable import Medium

@Test func openingsTakeTurns() {
    #expect(OpeningStyle.next(after: nil) == .focus)
    #expect(OpeningStyle.next(after: .focus) == .turn && OpeningStyle.next(after: .turn) == .rise && OpeningStyle.next(after: .rise) == .focus)
    #expect(OpeningStyle.next(after: .fade) == .focus)
}

@Test func lettersArriveInTime() {
    for s in [OpeningStyle.focus, .turn, .rise, .fade] {
        #expect(OpeningLetters.part(s, 0, 0) == 0)
        #expect(OpeningLetters.part(s, 5, OpeningLetters.lasts) == 1)
        let way = stride(from: 0.0, through: 1.2, by: 0.01).map { OpeningLetters.part(s, 0, $0) }
        #expect(way.max()! <= 1.02)                                   // over by 2 % at most
        #expect(OpeningLetters.part(s, 0, 0.3) >= OpeningLetters.part(s, 1, 0.3))
    }
}

@Test func nextHasToBeMeant() {
    var g = NextGuard()
    #expect(!g.takes(at: 100))                                        // no page yet
    g.shows(at: 10)
    #expect(!g.takes(at: 10.5) && g.takes(at: 10.7))
    #expect(!g.takes(at: 12, held: true) && !g.takes(at: 12, clicks: 2))
    g.shows(at: nil)
    #expect(!g.takes(at: 20))
}

@Test func secretCodeNeedsItsOrder() {
    func run(_ keys: [Set<SecretCode.Key>]) -> Int { var c = SecretCode(); return keys.filter { c.press($0) }.count }
    let right: [Set<SecretCode.Key>] = SecretCode.order.map { [$0] }
    #expect(run(right) == 1)
    #expect(run([[.up]] + right) == 1)                                // one more up at the start
    #expect(run(right.dropLast() + [[.left, .a]]) == 1)               // the A key is an arrow too
    #expect(run(right.prefix(5) + [[]] + right.suffix(5)) == 0)       // another key in between
    #expect(run(right.dropLast(2) + [[.a], [.b]]) == 0)
    #expect(run(right + right) == 2)
    var c = SecretCode()
    for k in right.prefix(8) { _ = c.press(k) }
    #expect(c.matched == 8)
    c.forget(); #expect(c.matched == 0)
}

@Test func sevenQuickTaps() {
    var t = QuickTaps()
    let quick = (0..<7).map { t.tap(at: Double($0) * 0.2) }
    #expect(quick == [false, false, false, false, false, false, true])
    let eighth = t.tap(at: 1.4)
    #expect(!eighth)
    var slow = QuickTaps()
    let hits = (0..<20).map { slow.tap(at: Double($0) * 0.7) }
    #expect(!hits.contains(true))
}

@Test func discKeepsTurningAndComesToRest() {
    var d = DiscSpin(perMinute: 300)
    #expect(d.step == "4x")
    d.advance(1)
    #expect(d.perMinute < 300 && d.perMinute > 240 && d.angle > 4)
    for _ in 0..<6000 { d.advance(1.0 / 60) }
    #expect(d.isResting && d.step == nil)
    // Stroked round and round it gets faster until it is too fast.
    var n = 0
    while !d.isTooFast, n < 60 * 30 { if d.push(3.0 / 60, in: 1.0 / 60) == false { d.advance(1.0 / 60) }; n += 1 }
    #expect(d.isTooFast && d.step == "52x")
    var held = DiscSpin(perMinute: 300)
    for _ in 0..<120 { held.advance(1.0 / 60, held: true) }
    #expect(held.perMinute < 5)
    #expect(abs(DiscSpin.way(from: 3.1, to: -3.1)) < 0.02)             // the short way round
}

@MainActor @Test func coversTurnFromTheMiddle() {
    #expect(CoverStageView.turned(0.6, 0) > CoverStageView.turned(0.6, 2))
    #expect(CoverStageView.turned(5, 8) == 1 && CoverStageView.turned(0.1, 0) == 0)
    #expect(CoverStageView.entered(0.5, 9) == 1 && CoverStageView.entered(0.1, 0) > CoverStageView.entered(0.1, 3))
}
