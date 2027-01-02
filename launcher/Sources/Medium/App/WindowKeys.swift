import AppKit
import SwiftUI

/// ⌘Q, ⌘W and ⌘M do the same everywhere: in the window, in a pop-up over it and in Medium's own full screen.
/// AppKit alone refuses ⌘Q while a pop-up is open, and only beeps at ⌘W there.
@MainActor enum WindowKeys {
    private final class Held { weak var view: NSView?; let loses: () -> Bool, ask: () -> Void
        init(_ v: NSView, _ loses: @escaping () -> Bool, _ ask: @escaping () -> Void) { view = v; self.loses = loses; self.ask = ask } }
    private static var held: [Held] = []

    static func start() {
        let c = NotificationCenter.default
        c.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { n in
            let w = n.object as? NSWindow
            MainActor.assumeIsolated { if let w, w.sheetParent != nil { w.preventsApplicationTerminationWhenModal = false } }
        }
        // A pop-up that opens while Medium is in the back never becomes the key window.
        c.addObserver(forName: NSWindow.willBeginSheetNotification, object: nil, queue: .main) { n in
            let w = n.object as? NSWindow
            DispatchQueue.main.async { MainActor.assumeIsolated { w?.sheets.forEach { $0.preventsApplicationTerminationWhenModal = false } } }
        }
    }

    /// Something in a pop-up would be lost: quitting asks there first.
    static func hold(_ v: NSView, loses: @escaping () -> Bool, ask: @escaping () -> Void) {
        letGo(v); held.append(Held(v, loses, ask))
    }
    static func letGo(_ v: NSView) { held.removeAll { $0.view == nil || $0.view === v } }

    /// true: a pop-up has asked, Medium stays for now.
    static func asksFirst() -> Bool {
        guard let h = held.last(where: { $0.view?.window?.isVisible == true && $0.loses() }) else { return false }
        NSApp.activate()
        h.ask()
        return true
    }

    /// From the key monitor, before anything else sees the key.
    static func takes(_ e: NSEvent) -> Bool {
        guard e.type == .keyDown, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command else { return false }
        let key = e.charactersIgnoringModifiers?.lowercased()
        // A ⌘Q still held after it ended a game must not go on to end Medium.
        if key == "q", e.isARepeat { return true }
        guard let w = e.window ?? NSApp.keyWindow else { return false }
        switch key {
        case "w": return close(w, repeats: e.isARepeat)
        case "m": return minimize(w)
        case "q" where w === QuickMenu.shared.window: QuickMenu.shared.end(); return true
        default: return false
        }
    }

    private static func close(_ w: NSWindow, repeats: Bool) -> Bool {
        let full = FullScreen.shared
        if w === QuickMenu.shared.window { QuickMenu.shared.close(); return true }
        if w.sheetParent != nil {
            guard !repeats else { return true }   // a key held down would close what lies below as well
            if let cancel = KeyInput.event(.keyDown, 53, window: w.windowNumber) { KeyInput.pass(cancel, to: w) }
            return true
        }
        guard full.isOn, w === full.window else { return false }
        if !repeats { full.leave(); w.performClose(nil) }
        return true
    }

    private static func minimize(_ w: NSWindow) -> Bool {
        let full = FullScreen.shared, top = w.sheetParent ?? w
        guard w.sheetParent != nil || full.isOn && w === full.window else { return false }
        top.miniaturize(nil)
        return true
    }
}

extension View {
    /// Quitting Medium asks here first while `loses` is true.
    func holdsQuitting(_ loses: Bool, _ ask: @escaping () -> Void) -> some View { background { QuitHold(loses: loses, ask: ask).accessibilityHidden(true) } }
}

private struct QuitHold: NSViewRepresentable {
    var loses: Bool
    var ask: () -> Void
    final class Holder: NSView {
        var loses = false, ask: () -> Void = {}
        override func viewDidMoveToWindow() {
            if window == nil { WindowKeys.letGo(self) } else { WindowKeys.hold(self, loses: { [weak self] in self?.loses ?? false }, ask: { [weak self] in self?.ask() }) }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Holder { Holder() }
    func updateNSView(_ v: Holder, context: Context) { v.loses = loses; v.ask = ask }
}
