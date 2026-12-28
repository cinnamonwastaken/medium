import AppKit
import SwiftUI

extension EnvironmentValues {
    /// The page is only built to be ready, not shown: no pictures, no head start for the game.
    @Entry var isRehearsal = false
}

/// Builds a game page once, unseen, while nobody touches the Mac. The first time a page's views are made takes far
/// longer than every later time, and that was a jerk at the first game one opened. Best behind the opening, while its
/// word stands still: afterwards the page showed the pause.
@MainActor enum Rehearsal {
    private static var done = false

    /// When the opening did not leave the time for it: skipped, or not played.
    static func run(_ store: LibraryStore, _ nav: Navigation) async {
        guard !done else { return }
        do {
            guard await Calm.after(3) else { return }
            while NSEvent.pressedMouseButtons != 0 || Calm.untouched < 1.2 { try await Task.sleep(for: .milliseconds(400)) }
        } catch { return }
        now(store, nav)
    }

    static func now(_ store: LibraryStore, _ nav: Navigation) {
        guard !done, !nav.showsPage, !store.anyGameRunning, let game = store.games.first(where: { store.lock(store.entry($0)) == nil }) else { return }
        done = true
        SmallDisc.prepare()
        let page = GameDetailView(gameID: game.id).environment(\.isRehearsal, true)
            .environment(store).environment(nav).environment(WindowBackdrop()).font(.ui(.body)).preferredColorScheme(.dark)
        let host = NSHostingView(rootView: page)
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: PageSize.width, height: PageSize.height)
        host.layoutSubtreeIfNeeded()
    }
}
