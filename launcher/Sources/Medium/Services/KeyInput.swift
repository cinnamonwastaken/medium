import AppKit
import SwiftUI
import WebKit

/// Which letter keys act as arrows. By their place on the keyboard, so on a French one it is Z Q S D.
struct ArrowKeys {
    static let up: UInt16 = 126, down: UInt16 = 125, left: UInt16 = 123, right: UInt16 = 124
    /// W A S D → up, left, down, right.
    static let places: [UInt16: UInt16] = [13: up, 0: left, 1: down, 2: right]

    /// Letters that went down as arrows: they stay arrows until they come up, whatever happens in between.
    private var held: Set<UInt16> = []

    /// The arrow a pressed key stands for, or nil when it stays what it is.
    mutating func press(_ key: UInt16, plain: Bool, repeats: Bool, typing: () -> Bool) -> UInt16? {
        guard let arrow = Self.places[key] else { return nil }
        if repeats { return held.contains(key) ? arrow : nil }
        guard plain, !typing() else { held.remove(key); return nil }
        held.insert(key)
        return arrow
    }

    mutating func release(_ key: UInt16) -> UInt16? { held.remove(key) == nil ? nil : Self.places[key] }
}

/// Makes W A S D work like the arrow keys in all of Medium's windows, except while typing.
@MainActor @Observable
final class KeyInput {
    static let shared = KeyInput()
    /// Set while a view waits for a key to assign: it gets the letters as they are.
    @ObservationIgnored var recording = false
    /// Keys or a controller were used last, not the mouse: a new page then starts with something chosen.
    private(set) var leads = false
    /// The panel of the keys lies on a control, not on a list that moves its own choice.
    var onControl = false
    /// Something was picked up with the keys: the arrows move it instead of the choice.
    @ObservationIgnored var carried: ((KeyStep) -> Bool)?
    /// Counts what was pressed, so that nothing chooses for the user after they went on.
    @ObservationIgnored private(set) var presses = 0
    func used() {
        if !leads { leads = true }
        presses += 1
        for w in NSApp.windows where w.isVisible { PageKeys.existing(w)?.note() }
    }
    @ObservationIgnored private var keys = ArrowKeys()
    @ObservationIgnored private var monitor: Any?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .mouseMoved, .scrollWheel]) { event in
            nonisolated(unsafe) let e = event
            if event.type != .keyDown, event.type != .keyUp {
                MainActor.assumeIsolated { KeyInput.shared.mouse(e) }
                return event
            }
            if event.type == .keyDown, MainActor.assumeIsolated({ WindowKeys.takes(e) }) { return nil }
            if event.type == .keyDown { MainActor.assumeIsolated { if !KeyInput.passing { Eggs.shared.key(e) } } }
            guard let arrow = MainActor.assumeIsolated({ KeyInput.shared.arrow(for: e) }) else {
                return MainActor.assumeIsolated { KeyInput.chosenTakes(e) } ? nil : event
            }
            let out = KeyInput.event(event.type, arrow, repeats: event.type == .keyDown && event.isARepeat,
                                     window: event.windowNumber, capsLock: event.modifierFlags.contains(.capsLock), at: event.timestamp) ?? event
            nonisolated(unsafe) let o = out
            return MainActor.assumeIsolated { KeyInput.chosenTakes(o) } ? nil : out
        }
    }

    /// A controller's button as a key. Asked here first and not by the monitor, which only sees the key window's events.
    static func pass(_ e: NSEvent, to w: NSWindow) {
        if chosenTakes(e) { return }
        passing = true
        defer { passing = false }
        if w.isKeyWindow { NSApp.sendEvent(e) } else if e.type != .keyDown || !w.performKeyEquivalent(with: e) { w.sendEvent(e) }
    }
    private static var passing = false

    /// While the keys are on a control they are its own, before anything else.
    static func chosenTakes(_ e: NSEvent) -> Bool {
        if passing { return false }
        if e.type == .keyDown, KeyStep(e.keyCode) != nil || e.keyCode == 36 { shared.used() }
        if PadInput.shared.takes(e) { return true }
        guard e.type == .keyDown, !shared.recording, let w = e.window, !isTyping(in: w) || w.sheetParent != nil && !(w.firstResponder is NSText) else { return false }
        return PageKeys.existing(w)?.chosenTakes(e) ?? false
    }

    private func mouse(_ e: NSEvent) {
        if e.type == .leftMouseDown, e.eventNumber == KeyCursor.ownClick { return }
        if e.type == .mouseMoved, abs(e.deltaX) + abs(e.deltaY) < 2 { return }   // a nudge of the desk
        if leads { leads = false }
        KeyAim.x = nil
        guard let w = e.window, let k = PageKeys.existing(w), k.cursor.isOn else { return }
        k.cursor.letGo()
    }

    private func arrow(for e: NSEvent) -> UInt16? {
        if e.type == .keyUp {
            let arrow = keys.release(e.keyCode)
            // Told directly: with ⌘ held or the focus gone, the window never hears of it.
            PageKeys.released(arrow ?? e.keyCode)
            return arrow
        }
        guard let w = e.window else { return nil }
        PageKeys.existing(w)?.attach()
        let plain = e.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
        return keys.press(e.keyCode, plain: plain, repeats: e.isARepeat) { recording || Self.isTyping(in: w) }
    }

    /// The letters belong to a text field, a web page, a file dialog or an input method.
    static func isTyping(in w: NSWindow) -> Bool {
        if w is NSSavePanel { return true }
        if let c = NSTextInputContext.current?.client, c.hasMarkedText() { return true }
        if let r = w.firstResponder, r is NSText || r is NSTextInputClient && !(r is NSWindow) { return true }
        var v = w.firstResponder as? NSView
        while let at = v { if at is WKWebView { return true }; v = at.superview }
        return w.sheetParent != nil && w.contentView.map(hasTextField) == true
    }

    private static func hasTextField(_ v: NSView) -> Bool {
        if v.isHidden { return false }
        if let f = v as? NSTextField, f.isEditable { return true }
        if let t = v as? NSTextView, t.isEditable { return true }
        return v.subviews.contains(where: hasTextField)
    }

    /// A key event like the ones macOS makes for the keys Medium sends itself.
    nonisolated static func event(_ type: NSEvent.EventType, _ key: UInt16, repeats: Bool = false, window: Int,
                                  capsLock: Bool = false, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NSEvent? {
        let text: String, arrow = (123...126).contains(key)
        switch key {
        case ArrowKeys.up: text = "\u{F700}"
        case ArrowKeys.down: text = "\u{F701}"
        case ArrowKeys.left: text = "\u{F702}"
        case ArrowKeys.right: text = "\u{F703}"
        case 36: text = "\r"
        case 53: text = "\u{1B}"
        default: return nil
        }
        var flags: NSEvent.ModifierFlags = arrow ? [.numericPad, .function] : []
        if capsLock { flags.insert(.capsLock) }
        return .keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: time, windowNumber: window, context: nil,
                         characters: text, charactersIgnoringModifiers: text, isARepeat: repeats, keyCode: key)
    }
}

extension View {
    /// Like `onHover`, but not while keys or a controller lead: a page that moves under a resting pointer
    /// would light up things nobody pointed at.
    func onPointer(_ action: @escaping (Bool) -> Void) -> some View { modifier(PointerInside(action: action)) }
}

private struct PointerInside: ViewModifier {
    var action: (Bool) -> Void
    @State private var inside = false
    func body(content: Content) -> some View {
        content
            .onHover { inside = $0; if !KeyInput.shared.leads || !$0 { action($0) } }
            .onChange(of: KeyInput.shared.leads) { _, leads in if inside { action(!leads) } }
    }
}
