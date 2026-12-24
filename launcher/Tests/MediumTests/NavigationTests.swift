import Observation
import Testing
@testable import Medium

@MainActor struct NavigationTests {
    /// Reads like SwiftUI at its worst: at once when a change is announced, before the new value is there.
    private final class Eager: @unchecked Sendable {
        var seen = ""
        func look(_ read: @escaping @MainActor () -> String) {
            MainActor.assumeIsolated { seen = withObservationTracking { read() } onChange: { self.look(read) } }
        }
    }

    @Test func nobodyKeepsAnOldPage() {
        let nav = Navigation(), page = Eager(), bar = Eager()
        page.look { "\(nav.steamAppID ?? 0) \(nav.showsPage)" }
        bar.look { "\(nav.item == .home)" }
        nav.open(steam: 620)
        #expect(page.seen == "620 true"); #expect(bar.seen == "false")
        nav.back()
        #expect(page.seen.hasSuffix("false")); #expect(bar.seen == "true")
        nav.go(.shop)
        #expect(bar.seen == "false")
        nav.home()
        #expect(bar.seen == "true")
    }
}
