import AppKit
import SwiftUI

/// Full screen on Macs with a camera housing. macOS keeps the strip beside the camera black in its own full
/// screen; here the window covers the whole display and the art goes up to the edge. Other displays keep
/// macOS's full screen.
@MainActor @Observable
final class FullScreen: NSObject {
    static let shared = FullScreen()
    /// Height of the strip beside the camera while Medium fills the screen itself, else 0.
    private(set) var strip: CGFloat = 0
    private(set) var isOn = false
    @ObservationIgnored private var before: (frame: NSRect, style: NSWindow.StyleMask)?
    @ObservationIgnored private var covered = NSRect.zero
    @ObservationIgnored private(set) weak var window: NSWindow?

    @ObservationIgnored private var held: Task<Void, Never>?
    /// While a page changes: macOS would work out anew, view by view, where the window can be dragged. A fifth of the late frames
    /// when a game's page closed went into that. It does so once the page stands.
    func hold() {
        guard let w = window, !isOn, w.isMovable || held != nil else { return }
        w.isMovable = false
        held?.cancel()
        held = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            held = nil
            if !isOn { w.isMovable = true }
        }
    }

    /// The green button and ⌃⌘F lead here instead of into macOS's full screen, wherever a camera is in the way.
    func watch(_ w: NSWindow) {
        guard window !== w else { return }
        window = w
        NotificationCenter.default.addObserver(self, selector: #selector(adapt), name: NSWindow.didChangeScreenNotification, object: w)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(closed), name: NSWindow.willCloseNotification, object: w)
        NotificationCenter.default.addObserver(self, selector: #selector(away), name: NSWindow.didMiniaturizeNotification, object: w)
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didDeminiaturizeNotification] { NotificationCenter.default.addObserver(self, selector: #selector(back), name: n, object: w) }
        NotificationCenter.default.addObserver(self, selector: #selector(back), name: NSApplication.didBecomeActiveNotification, object: nil)
        adapt()
    }

    @objc private func closed() { away(); Notices.store?.windowClosed() }

    private static let hidden: NSApplication.PresentationOptions = [.autoHideMenuBar, .autoHideDock]
    /// In the Dock or closed while it filled the screen: without the Dock nobody would find it again.
    @objc private func away() { if isOn { NSApp.presentationOptions = [] } }
    /// A moment later: while the window still comes out of the Dock macOS forgets the wish again.
    @objc private func back() {
        guard isOn else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard isOn, let w = window, w.isVisible, !w.isMiniaturized else { return }
            NSApp.presentationOptions = []
            NSApp.presentationOptions = Self.hidden
        }
    }

    @objc private func adapt() {
        guard let w = window, !isOn, let screen = w.screen else { return }
        let own = screen.safeAreaInsets.top > 0
        w.collectionBehavior.remove(own ? .fullScreenPrimary : .fullScreenNone)
        w.collectionBehavior.insert(own ? .fullScreenNone : .fullScreenPrimary)
        guard let b = w.standardWindowButton(.zoomButton) else { return }
        b.target = own ? self : w
        b.action = own ? #selector(press) : #selector(NSWindow.zoom(_:))
    }

    @objc private func press() {
        // As everywhere on the Mac: with Option the button only makes the window larger.
        if NSEvent.modifierFlags.contains(.option) { window?.zoom(nil) } else { toggle() }
    }

    /// Hiding the menu bar counts as a change too: only another display or resolution ends the full screen.
    @objc private func screensChanged() {
        guard isOn else { adapt(); return }
        if let w = window, w.screen?.frame != covered { leave() }
    }

    var isFull: Bool { isOn || window?.styleMask.contains(.fullScreen) == true }

    /// `own`: Medium's full screen on every display. macOS's is a desktop of its own, and any window of Steam's then
    /// moved a television away from Medium.
    func toggle(own: Bool = false) {
        guard let w = window else { return }
        if isOn { leave(); return }
        guard let screen = w.screen, own || screen.safeAreaInsets.top > 0, !w.styleMask.contains(.fullScreen) else { w.toggleFullScreen(nil); return }
        before = (w.frame, w.styleMask)
        covered = screen.frame
        isOn = true; strip = screen.safeAreaInsets.top
        NSApp.presentationOptions = Self.hidden
        w.styleMask = [.borderless, .resizable, .fullSizeContentView, .miniaturizable, .closable]
        w.isMovable = false
        w.setFrame(screen.frame, display: true, animate: !Accessible.lessMotion)
        w.makeKeyAndOrderFront(nil)
    }

    /// For couch mode: the television instead of the desk.
    func move(to screen: NSScreen) {
        guard let w = window, !isFull, w.screen !== screen else { return }
        let f = screen.visibleFrame, s = CGSize(width: min(w.frame.width, f.width), height: min(w.frame.height, f.height))
        w.setFrame(NSRect(x: f.midX - s.width / 2, y: f.midY - s.height / 2, width: s.width, height: s.height), display: true)
        adapt()
    }

    func leave() {
        if window?.styleMask.contains(.fullScreen) == true { window?.toggleFullScreen(nil); return }
        guard isOn, let w = window, let before else { return }
        isOn = false; strip = 0
        NSApp.presentationOptions = []
        w.styleMask = before.style
        w.isMovable = true
        w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
        // The display the window came from may be gone.
        var f = before.frame
        if !NSScreen.screens.contains(where: { let i = $0.visibleFrame.intersection(f); return i.width > 200 && i.height > 200 }), let v = (w.screen ?? .main)?.visibleFrame {
            f.size = CGSize(width: min(f.width, v.width), height: min(f.height, v.height))
            f.origin = CGPoint(x: v.midX - f.width / 2, y: v.midY - f.height / 2)
        }
        w.setFrame(f, display: true, animate: !Accessible.lessMotion)
        w.makeKeyAndOrderFront(nil)
        self.before = nil
        adapt()
    }
}

/// Hands the window over once it exists.
struct WindowWatcher: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Watcher() }
    func updateNSView(_ v: NSView, context: Context) {}
    private final class Watcher: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { Task { @MainActor in FullScreen.shared.watch(window) } }
        }
    }
}
