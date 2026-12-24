import AppKit
import SwiftUI

extension EnvironmentValues {
    /// The page is only built to be ready, not shown: no pictures, no head start for the game.
    @Entry var isRehearsal = false
}

/// Builds a game page once, unseen, while nobody touches the Mac. The first time a page's views are made takes far
/// longer than every later time, and that was a jerk at the first game one opened.
@MainActor enum Rehearsal {
    private static var done = false

    static func run(_ store: LibraryStore, _ nav: Navigation) async {
        guard !done, let game = store.games.first(where: { store.lock(store.entry($0)) == nil }) else { return }
        do {
            try await Task.sleep(for: .seconds(2))
            while NSEvent.pressedMouseButtons != 0 || idle < 1.2 { try await Task.sleep(for: .milliseconds(400)) }
        } catch { return }
        guard !done, !nav.showsPage, !store.anyGameRunning else { return }
        done = true
        let page = GameDetailView(gameID: game.id).environment(\.isRehearsal, true)
            .environment(store).environment(nav).environment(WindowBackdrop()).font(.ui(.body)).preferredColorScheme(.dark)
        let host = NSHostingView(rootView: page)
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: PageSize.width, height: PageSize.height)
        host.layoutSubtreeIfNeeded()
    }

    /// Seconds since the last key, click, movement or scroll.
    private static var idle: Double {
        [CGEventType.keyDown, .leftMouseDown, .mouseMoved, .scrollWheel].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }
}
