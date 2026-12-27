import AppKit
import SwiftUI

extension View {
    /// A control the arrow keys and WASD can reach. For button styles.
    /// Goes in front of the control's own background, so that the panel covers it.
    /// `rival`: for what is white by itself. True while the white panel lies on another control; it steps back then.
    /// `chosen`: whether the keys are on it.
    func keyStop(corner: CGFloat? = nil, look: KeyLook = .panel, rival: Binding<Bool>? = nil, chosen: Binding<Bool>? = nil) -> some View { modifier(KeyStop(corner: corner, look: look, rival: rival, tells: chosen)) }

    /// One of several choices of which exactly one is set, like radio buttons: the arrow keys change the choice as they move.
    func keyChoice(isSet: Bool, rival: Binding<Bool>? = nil, set: @escaping () -> Void) -> some View { modifier(KeyStop(corner: nil, look: .grow, isSet: isSet, set: set, rival: rival)) }

    /// A shelf, covers, anything that moves its own choice with left and right. Its buttons for the mouse are no stops.
    func keyRow(_ focused: FocusState<Bool>.Binding) -> some View {
        environment(\.inKeyRow, true).background { KeyStopAnchor(corner: nil, look: .panel, enabled: true, isRow: true, hasFocus: focused.wrappedValue) { focused.wrappedValue = $0 }.accessibilityHidden(true) }
    }
}

/// How a control shows that the keys are on it.
enum KeyLook {
    /// A white panel slides under it and what stands on it turns black.
    case panel
    /// For what is white already: it grows a little.
    case grow
    /// A see-through panel around it, for switches, which need their own colours.
    case soft
}

extension EnvironmentValues { @Entry fileprivate var inKeyRow = false }

private struct KeyStop: ViewModifier {
    var corner: CGFloat?
    var look: KeyLook
    var isSet = false
    var set: (() -> Void)?
    var rival: Binding<Bool>?
    var tells: Binding<Bool>?
    @State private var chosen = false
    @Environment(\.lessMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.inKeyRow) private var inRow
    func body(content: Content) -> some View {
        content
            .overlay { if chosen, look == .panel { content.allowsHitTesting(false).accessibilityHidden(true) } }   // dimmed words get stronger
            .brightness(chosen && look == .panel ? -1 : 0)   // white on the panel turns black
            .background { KeyStopAnchor(corner: corner, look: look, enabled: isEnabled && !inRow, isSet: isSet, set: set, rival: rival.map { r in { if r.wrappedValue != $0 { r.wrappedValue = $0 } } }) { chosen = $0; tells?.wrappedValue = $0 }.accessibilityHidden(true) }
            .scaleEffect(chosen && look == .grow ? rival == nil ? 1.09 : 1.05 : 1)   // a main button is wide
            .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: chosen)
    }
}

struct KeyStopAnchor: NSViewRepresentable {
    var corner: CGFloat?
    var look: KeyLook
    var enabled: Bool
    var isRow = false
    var hasFocus = false
    var isSet = false
    var set: (() -> Void)?
    var rival: ((Bool) -> Void)?
    var chosen: (Bool) -> Void
    func makeNSView(context: Context) -> KeyStopView { KeyStopView() }
    func updateNSView(_ v: KeyStopView, context: Context) { v.corner = corner; v.look = look; v.chosen = chosen; v.rival = rival; v.enabled = enabled; v.isRow = isRow; v.hasFocus = hasFocus; v.isSet = isSet; v.set = set }
}

/// Lies behind a control and knows where it is.
final class KeyStopView: NSView {
    var corner: CGFloat?
    var look = KeyLook.panel
    var chosen: (Bool) -> Void = { _ in }
    /// Told while the white panel lies on something else.
    var rival: ((Bool) -> Void)?
    /// Switched off under the keys: they go on to what is beside it.
    var enabled = true { didSet {
        guard oldValue, !enabled, let window, let keys = PageKeys.existing(window), keys.cursor.at === self else { return }
        keys.cursor.lost(self)
    } }
    var isRow = false
    var hasFocus = false
    /// One of several choices (`keyChoice`): whether it is the one set, and how to set it.
    var isSet = false
    var set: (() -> Void)?
    /// The corner of the word in the bar for the place one is in.
    static let chosenTab: CGFloat = 16.5
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        if let window, window !== new { PageKeys.existing(window)?.cursor.remove(self) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { PageKeys.of(window).cursor.add(self) }
    }

    /// Inside a page that scrolls up and down. A line of words that only moves sideways is none.
    var inPage: Bool {
        var out = enclosingScrollView
        while let next = out?.enclosingScrollView { out = next }
        return (out?.frame.height ?? 0) > 60
    }

    // MARK: The panel

    private var panel: CAShapeLayer?

    /// `from`: where the panel lay before, from the window's top left; it slides over from there.
    func choose(_ on: Bool, from: NSRect? = nil, fades: Bool = false) {
        chosen(on)
        guard on else {
            guard let old = panel else { return }
            panel = nil
            guard fades else { old.removeFromSuperlayer(); return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.15)
            CATransaction.setCompletionBlock { old.removeFromSuperlayer() }
            old.opacity = 0
            CATransaction.commit()
            return
        }
        guard look != .grow else { return }
        wantsLayer = true
        clipsToBounds = false
        let l = CAShapeLayer()
        l.fillColor = NSColor.white.withAlphaComponent(look == .soft ? bounds.width > 300 ? 0.17 : 0.26 : 1).cgColor
        l.path = outline(bounds)
        l.actions = ["path": NSNull()]
        layer?.addSublayer(l)
        panel = l
        guard let from, let content = window?.contentView, !Accessible.lessMotion else { return }
        let a = CASpringAnimation(perceptualDuration: 0.24, bounce: 0.12)
        a.keyPath = "path"
        a.fromValue = outline(convert(content.fromTop(from), from: nil))
        l.add(a, forKey: "path")
    }

    private func outline(_ r: NSRect) -> CGPath {
        let r = look == .soft ? r.insetBy(dx: r.width > 300 ? -12 : -6, dy: r.width > 300 ? -8 : -6) : r
        let radius = min(corner ?? r.height / 2, r.height / 2, r.width / 2)
        return CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    override func layout() { super.layout(); panel?.path = outline(bounds) }

    /// Nothing further this way: the panel leans there and comes back.
    func bump(_ step: KeyStep) {
        guard !Accessible.lessMotion, let panel else { return }
        let d: CGFloat = step == .left || step == .down ? -5 : 5
        let a = CAKeyframeAnimation(keyPath: step == .left || step == .right ? "transform.translation.x" : "transform.translation.y")
        a.values = [0, d, 0]; a.keyTimes = [0, 0.35, 1]; a.duration = 0.2
        a.timingFunctions = [.init(name: .easeOut), .init(name: .easeInEaseOut)]
        panel.add(a, forKey: "bump")
    }

    func pulse() {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 0.5; a.toValue = 1; a.duration = 0.25
        panel?.add(a, forKey: "pulse")
    }

    /// From the window's top left; nil while it can't be used.
    var place: NSRect? {
        guard enabled, let content = window?.contentView, !isHiddenOrHasHiddenAncestor, bounds.width > 4 else { return nil }
        return content.fromTop(convert(bounds, to: nil))
    }
}

extension NSView {
    /// A rectangle in window coordinates, counted from the top of the window's content.
    func fromTop(_ r: NSRect) -> NSRect { NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height) }
}

enum KeyStep: Equatable {
    case up, down, left, right

    init?(_ key: UInt16) {
        switch key {
        case ArrowKeys.up: self = .up
        case ArrowKeys.down: self = .down
        case ArrowKeys.left: self = .left
        case ArrowKeys.right: self = .right
        default: return nil
        }
    }

    /// The place in this direction one would expect, or nil. Up and down: the nearest row, in it the one most below
    /// or above. Left and right: the next one in the same row. Places count from the top left.
    func next(from: NSRect, among places: [NSRect]) -> Int? {
        switch self {
        case .left, .right:
            let ahead = places.indices.filter {
                let p = places[$0]
                let sameRow = min(p.maxY, from.maxY) - max(p.minY, from.minY) > min(p.height, from.height) * 0.4
                return sameRow && (self == .right ? p.midX > from.midX + 2 : p.midX < from.midX - 2)
            }
            return ahead.min { abs(places[$0].midX - from.midX) < abs(places[$1].midX - from.midX) }
        case .up, .down:
            let gap = { (p: NSRect) in self == .down ? p.minY - from.maxY : from.minY - p.maxY }
            let ahead = places.indices.filter { gap(places[$0]) > -min(places[$0].height, from.height) * 0.3 }
            guard let near = ahead.map({ gap(places[$0]) }).min() else { return nil }
            let row = ahead.filter { gap(places[$0]) < near + 14 }
            let off = { (p: NSRect) in max(p.minX - from.midX, from.midX - p.maxX, 0) }
            return row.min { (off(places[$0]), abs(places[$0].midX - from.midX)) < (off(places[$1]), abs(places[$1].midX - from.midX)) }
        }
    }
}

/// The panel that shows where the keys stand among a window's buttons, switches and choices. It appears with the
/// first key that means one of them and goes as soon as the mouse is used.
@MainActor
final class KeyCursor {
    unowned let keys: PageKeys
    private var stops: [KeyStopView] = []
    private(set) weak var at: KeyStopView?

    init(_ keys: PageKeys) { self.keys = keys }

    func add(_ v: KeyStopView) {
        stops.removeAll { $0 === v }
        stops.append(v)
        if at != nil { DispatchQueue.main.async { [weak self] in self?.tellRivals() } }
    }
    func remove(_ v: KeyStopView) {
        stops.removeAll { $0 === v }
        if at === v { lost(v) }
    }

    /// The control under the keys went or was switched off, "Install" became "Cancel" for example: what now stands
    /// in its place gets them. Nothing there: they are free, as after a change of page.
    func lost(_ v: KeyStopView) {
        let old = v.window?.contentView.map { $0.fromTop(v.convert(v.bounds, to: nil)) }
        clear()
        guard let old, KeyInput.shared.leads else { return }
        let presses = KeyInput.shared.presses
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, at == nil, KeyInput.shared.presses == presses else { return }
            let near = old.insetBy(dx: -90, dy: -14)
            let found = stops.compactMap { s in s.isRow || s.set != nil ? nil : s.place.map { (s, $0) } }.filter { $0.1.intersects(near) }
            if let next = found.min(by: { abs($0.1.midX - old.midX) < abs($1.1.midX - old.midX) }) { go(to: next.0) }
        }
    }

    /// Only one thing is white at a time: the panel, or the main button when the keys are on it or nowhere.
    private func tellRivals() {
        let white = at.map { $0.look != .grow } ?? false
        for s in stops { s.rival?(white || (at != nil && at !== s)) }
    }

    var isOn: Bool { at != nil }
    var hasStops: Bool { stops.contains { $0.place != nil } }

    func places(in clip: NSView?, _ content: NSView) -> [(stop: KeyStopView, place: NSRect)] {
        stops.compactMap { s in
            guard !s.isRow, clip == nil || s.isDescendant(of: clip!), let p = s.place else { return nil }
            return (s, p)
        }
    }

    /// The page's shelves, covers and the like; without a page that scrolls, those standing free.
    func rows(in clip: NSView?) -> [(stop: KeyStopView, place: NSRect)] {
        stops.compactMap { s in
            guard s.isRow, clip.map(s.isDescendant(of:)) ?? !s.inPage, let p = s.place else { return nil }
            return (s, p)
        }
    }

    /// Those outside every page's scroll view: the bar on top, a sheet's buttons.
    func fixed(_ content: NSView) -> [(stop: KeyStopView, place: NSRect)] {
        stops.compactMap { s in
            guard !s.isRow, !s.inPage, let p = s.place else { return nil }
            return (s, p)
        }
    }

    func go(to v: KeyStopView) {
        guard at !== v else { return }
        // Coming to a group of choices leads to the one that is set; only moving inside the group changes it.
        let inside = v.set != nil && at?.set != nil
        if v.set != nil, !inside, let now = stops.first(where: { $0.isSet && $0.place != nil }), now !== v { return go(to: now) }
        let from = at?.place
        at?.choose(false)
        at = v
        Haptics.tick()
        v.choose(true, from: from)
        KeyInput.shared.onControl = true
        tellRivals()
        if inside { v.set?() }
    }

    func clear() {
        KeyInput.shared.onControl = false   // also when the control itself is gone already
        guard at != nil else { return }
        at?.choose(false, fades: true)
        at = nil
        tellRivals()
    }

    private weak var left: KeyStopView?
    /// The mouse takes over; what was chosen is remembered for the commands below.
    func letGo() { left = at; clear() }
    func again() { if at == nil, let left, left.place != nil { go(to: left) } }

    /// Presses the control like a click in its middle.
    func press() {
        guard let at, let w = at.window, at.place != nil else { return }
        let middle = at.convert(NSPoint(x: at.bounds.midX, y: at.bounds.midY), to: nil)
        at.pulse()
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: middle, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: w.windowNumber, context: nil, eventNumber: Self.ownClick, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                NSApp.postEvent(e, atStart: false)
            }
        }
    }
    /// Marks clicks that come from a key, so they don't hide the panel.
    static let ownClick = 7_301
}
