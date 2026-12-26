import AppKit
import ObjectiveC
import SwiftUI

extension View {
    /// Lets the arrow keys, WASD, Space, Page Up/Down and Home/End scroll this ScrollView. For every page that is
    /// longer than the window. Only keys nothing else used arrive here, so no focus is taken from anything.
    func keyScrolls() -> some View { background { KeyScrollAnchor().accessibilityHidden(true) } }
}

private struct KeyScrollAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> KeyScrollAnchorView { KeyScrollAnchorView() }
    func updateNSView(_ v: KeyScrollAnchorView, context: Context) {}
}

/// Marks a page's ScrollView from behind and finds it when a key comes.
final class KeyScrollAnchorView: NSView {
    private weak var found: NSScrollView?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        if let window, window !== new { PageKeys.existing(window)?.remove(self) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { PageKeys.of(window).add(self) }
    }

    /// The scroll view drawn right after this view, over the same place.
    var scrollView: NSScrollView? {
        if let found, found.window != nil, found.window === window { return found }
        let mine = convert(bounds, to: nil)
        var from: NSView = self
        while let parent = from.superview {
            if let i = parent.subviews.firstIndex(of: from) {
                for v in parent.subviews[(i + 1)...] { if let s = Self.search(v, over: mine) { found = s; return s } }
            }
            from = parent
        }
        return nil
    }

    private static func search(_ v: NSView, over place: NSRect) -> NSScrollView? {
        if let s = v as? NSScrollView {
            let shared = s.convert(s.bounds, to: nil).intersection(place)
            return !shared.isNull && shared.width * shared.height > place.width * place.height * 0.6 ? s : nil
        }
        for c in v.subviews { if let s = search(c, over: place) { return s } }
        return nil
    }
}

/// The movement of a page under the keys, without any view, so it can be tested.
struct PageGlide {
    var position: CGFloat = 0
    var velocity: CGFloat = 0
    var target: CGFloat = 0
    /// -1 up, 1 down while a key is held, up to ±1 for the stick.
    private(set) var held: CGFloat = 0
    private var from: CGFloat = 0
    var stick: CGFloat = 0
    var speed: CGFloat = 1200

    var resting: Bool { held == 0 && stick == 0 && position == target && velocity == 0 }

    mutating func press(_ direction: CGFloat) { held = direction; from = target }

    /// A short tap still goes one whole step.
    mutating func release(step: CGFloat) {
        guard held != 0 else { return }
        if abs(target - from) < step { target = from + held * step }
        held = 0
    }

    mutating func shift(by d: CGFloat) { position += d; target += d; from += d }

    /// The goal runs ahead evenly while a key is held; the page follows on a spring, so it neither jerks nor dips.
    mutating func advance(_ dt: CGFloat, in range: ClosedRange<CGFloat>) {
        target = min(max(target + (held + stick * 1.4) * speed * dt, range.lowerBound), range.upperBound)
        let w: CGFloat = 14, e = position - target, c = velocity + w * e, decay = exp(-w * dt)
        position = target + (e + c * dt) * decay
        velocity = (velocity - w * c * dt) * decay
        if abs(position - target) < 0.3, abs(velocity) < 8 { position = target; velocity = 0 }
    }
}

/// Stands behind a window and gets the keys nothing in it used: they scroll the page on top.
@MainActor
final class PageKeys: NSResponder {
    private weak var window: NSWindow?
    private var anchors: [KeyScrollAnchorView] = []
    private var glide = PageGlide()
    private weak var scroll: NSScrollView?
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    /// Where the page stood after the last move of ours; anything else moved it since.
    private var shown: CGFloat = 0
    private var heldKey: UInt16?
    private var toEnd: CGFloat = 0
    private(set) lazy var cursor = KeyCursor(self)

    private static let key = malloc(1)!
    static func existing(_ w: NSWindow) -> PageKeys? { objc_getAssociatedObject(w, key) as? PageKeys }
    static func of(_ w: NSWindow) -> PageKeys {
        if let k = existing(w) { return k }
        let k = PageKeys()
        k.window = w
        objc_setAssociatedObject(w, key, k, .OBJC_ASSOCIATION_RETAIN)
        let center = NotificationCenter.default
        center.addObserver(k, selector: #selector(letGo), name: NSWindow.didResignKeyNotification, object: w)
        center.addObserver(k, selector: #selector(taken), name: NSScrollView.willStartLiveScrollNotification, object: nil)
        k.attach()
        return k
    }

    /// Last in the window's chain of responders. SwiftUI may set the chain anew, so this is checked again.
    func attach() {
        guard let window else { return }
        var r = window.nextResponder
        while let at = r { if at === self { return }; r = at.nextResponder }
        nextResponder = window.nextResponder
        window.nextResponder = self
    }

    func add(_ a: KeyScrollAnchorView) {
        anchors.removeAll { $0 === a }
        anchors.append(a)
        attach()
    }

    func remove(_ a: KeyScrollAnchorView) {
        anchors.removeAll { $0 === a }
        if let scroll, a.scrollView === scroll || scroll.window == nil { stop() }
    }

    var shownWindow: NSWindow? { window }

    // MARK: Keys

    override func keyDown(with e: NSEvent) {
        let flags = e.modifierFlags.intersection([.command, .control, .option, .shift])
        switch (e.keyCode, flags) {
        case (ArrowKeys.up, []): arrow(-1, e)
        case (ArrowKeys.down, []): arrow(1, e)
        case (ArrowKeys.left, []), (ArrowKeys.right, []): sideways(e)
        case (49, []), (121, []): page(1, e.isARepeat)
        case (49, .shift), (116, []): page(-1, e.isARepeat)
        case (115, []), (ArrowKeys.up, .command): end(-1)
        case (119, []), (ArrowKeys.down, .command): end(1)
        default: super.keyDown(with: e)
        }
    }

    /// Any key came up (KeyInput sees them all).
    static func released(_ key: UInt16) {
        for w in NSApp.windows { if let k = existing(w), k.heldKey == key { k.letGo() } }
    }

    /// While the panel lies on a control the keys are its own. Returns whether the key is used up.
    func chosenTakes(_ e: NSEvent) -> Bool {
        guard cursor.isOn, e.type == .keyDown, e.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else { return false }
        switch e.keyCode {
        case 36, 49, 76:
            if !e.isARepeat { cursor.press() }
            return true
        default:
            guard let step = KeyStep(e.keyCode) else { return false }
            if step == .up || step == .down {
                guard !walk(step) else { return true }
                if step == .down, cursor.at?.inPage == true, anchors.contains(where: { $0.scrollView.map { !$0.isHiddenOrHasHiddenAncestor } == true }) {
                    scrollOn(1)
                    // The next shelf may only exist once the page moves.
                    let at = cursor.at
                    for wait in [0.12, 0.26, 0.42] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                            guard let self, let at, self.cursor.at === at else { return }
                            _ = self.walk(.down)
                        }
                    }
                    if glide.resting { at?.bump(step) }
                } else if step == .down, hasOwnKeys, isAboveOwnKeys { cursor.clear() } else { cursor.at?.bump(step) }
            } else if !walk(step) {
                // Back to what had the keys, e.g. the list of settings. Else the panel stays: gone, nobody knows where they are.
                if step == .left, cursor.at?.inPage == true, hasOwnKeys { cursor.clear() } else { cursor.at?.bump(step) }
            }
            return true
        }
    }

    /// The panel stands above that list or those covers, so down leads into them.
    private var isAboveOwnKeys: Bool {
        guard let v = window?.firstResponder as? NSView, let content = window?.contentView, let at = cursor.at?.place else { return true }
        return at.midY < content.fromTop(v.convert(v.bounds, to: nil)).midY
    }

    /// Something in the page moves a choice of its own with the keys: a list, a grid, the covers.
    private var hasOwnKeys: Bool {
        guard let window, let v = window.firstResponder as? NSView, v !== window.contentView, !v.isHiddenOrHasHiddenAncestor else { return false }
        return v.bounds.height > 90 && v.bounds.size != window.contentView?.bounds.size
    }

    /// What had the keys before they went up into the bar.
    private weak var below: KeyStopView?

    // MARK: A new page

    /// Where the keys stood on a page: how far it was scrolled, and the place inside it.
    private struct Spot { var scroll: CGFloat; var place: NSRect }
    private var spots: [String: Spot] = [:]
    /// Taken before each press: once a page goes, what had the keys on it is gone too.
    private var noted: Spot?

    func note() {
        guard let page = shownPage, let doc = page.documentView,
              let at = cursor.at ?? cursor.rows(in: doc).first(where: \.stop.hasFocus)?.stop, at.isDescendant(of: doc) else { noted = nil; return }
        noted = Spot(scroll: page.contentView.bounds.minY, place: at.convert(at.bounds, to: doc))
    }

    private var shownPage: NSScrollView? { anchors.compactMap(\.scrollView).last { !$0.isHiddenOrHasHiddenAncestor } }

    private func stops(in page: NSScrollView) -> [(stop: KeyStopView, place: NSRect)] {
        guard let doc = page.documentView else { return [] }
        return (cursor.places(in: doc, doc) + cursor.rows(in: doc)).filter(\.stop.inPage).map { ($0.stop, $0.stop.convert($0.stop.bounds, to: doc)) }
    }

    /// The window went to another page. With the keys or a controller something is chosen there at once: on the way
    /// back what was chosen before, else the main button.
    func arrive(from old: String, to new: String, back: Bool) {
        spots[old] = noted; noted = nil
        KeyAim.x = nil; below = nil
        if cursor.at?.inPage == true { cursor.clear() }   // on the page that is fading out
        guard KeyInput.shared.leads else { return }
        let spot = back ? spots[new] : nil, presses = KeyInput.shared.presses
        Task {
            for n in 0..<16 {
                try? await Task.sleep(for: .milliseconds(n == 0 ? 240 : 70))   // the old page leaves first
                guard KeyInput.shared.leads, KeyInput.shared.presses == presses, !cursor.isOn, window?.attachedSheet == nil else { return }
                guard !hasOwnKeys, let page = shownPage else { continue }
                if let spot, n < 14 {
                    if begin(), abs(glide.target - spot.scroll) > 1 { jumpQuietly(to: spot.scroll) }
                    guard let hit = stops(in: page).first(where: { abs($0.place.minX - spot.place.minX) < 30 && abs($0.place.minY - spot.place.minY) < 30 }) else { continue }
                    take(hit.stop)
                    // The page may still be growing: until it is tall enough it cannot stand where it was.
                    for _ in 0..<12 where abs(glide.target - spot.scroll) > 1 {
                        try? await Task.sleep(for: .milliseconds(70))
                        guard KeyInput.shared.leads, KeyInput.shared.presses == presses, begin() else { return }
                        jumpQuietly(to: spot.scroll)
                    }
                    return
                }
                let content = page.convert(page.bounds, to: nil)
                let seen = stops(in: page).filter { s in !s.stop.isRow && content.contains(s.stop.convert(s.stop.bounds, to: nil)) }
                    .sorted { ($0.place.minY, $0.place.minX) < ($1.place.minY, $1.place.minX) }
                if let first = seen.first(where: { $0.stop.look == .grow && $0.stop.set == nil }) ?? (n > 9 ? seen.first : nil) { take(first.stop); return }
            }
        }
    }

    private func take(_ s: KeyStopView) { if s.isRow { s.chosen(true) } else { cursor.go(to: s) } }

    private func jumpQuietly(to y: CGFloat) {
        glide.target = min(max(y, range.lowerBound), range.upperBound)
        glide.position = glide.target; glide.velocity = 0
        show()
    }

    /// Moves to the control or shelf in this direction. false: there is none near.
    func walk(_ step: KeyStep) -> Bool {
        if let carried = KeyInput.shared.carried, carried(step) { return true }
        guard let window, let content = window.contentView else { return false }
        let pages = anchors.compactMap(\.scrollView).filter { !$0.isHiddenOrHasHiddenAncestor }
        let focus = window.firstResponder as? NSView
        let page = pages.last { p in cursor.at.map { $0.isDescendant(of: p) } ?? (focus?.isDescendant(of: p) == true) } ?? pages.last
        if let page, page !== scroll { stop(); scroll = page }
        let view = page.map { content.fromTop($0.convert($0.bounds, to: nil)) } ?? NSRect(origin: .zero, size: content.bounds.size)
        let top = page.map { $0.contentInsets.top } ?? 0
        let seen = NSRect(x: view.minX, y: view.minY + max(top, 60), width: view.width, height: view.height - max(top, 60))

        // Shelves and covers keep the keys to themselves; everything else gets the panel.
        let wide = cursor.rows(in: page?.documentView)
        let single = cursor.places(in: page?.documentView, content).filter(\.stop.inPage)
        let fixed = cursor.fixed(content)
        let focused = wide.first(where: \.stop.hasFocus)

        let inBar = cursor.at.map { a in fixed.contains { $0.stop === a } } ?? false
        var from = cursor.at?.place ?? focused?.place
        if from == nil, step == .up, page == nil, let low = (single + fixed).filter({ $0.place.minY > seen.minY - 10 && $0.place.maxY < seen.maxY }).map(\.place.maxY).max() {
            // A list that moves its own choice: up from its first row are the words above it.
            from = NSRect(x: seen.minX + 40, y: low + 1, width: 1, height: 20)
        }
        if from == nil {
            // Nothing chosen yet: the first control in view; up means the bar.
            from = step == .up ? NSRect(x: seen.minX, y: seen.minY - 40, width: 1, height: 1)
                : step == .down ? NSRect(x: seen.minX, y: seen.minY - 40, width: 1, height: 1) : nil
        }
        if from == nil {
            let all = (single + fixed).filter { $0.place.minY > seen.minY - 20 && $0.place.maxY < seen.maxY }
            // The leftmost of the highest row. A chosen control is a little larger, so its row is not exactly level.
            guard step == .right, let top = all.map(\.place.midY).min(), let first = all.filter({ $0.place.midY < top + 14 }).min(by: { $0.place.minX < $1.place.minX }) else { return false }
            show(first.stop, first.place, seen); return true
        }
        guard let from else { return false }

        if step == .left || step == .right {
            if focused != nil, !inBar, cursor.at == nil { return false }
            let row = inBar ? fixed : single + fixed.filter { $0.place.minY > seen.minY - 20 }
            guard let i = step.next(from: from, among: row.map(\.place)) else { return false }
            show(row[i].stop, row[i].place, seen)
            KeyAim.x = inBar ? nil : row[i].place.midX
            return true
        }

        if inBar, step == .down, let back = below, let p = back.place, p.intersects(seen) {
            below = nil
            if back.isRow { cursor.clear(); back.chosen(true) } else { show(back, p, seen) }
            return true
        }
        // Down from the bar starts at the page's first row. Elsewhere the keys stay in their column.
        if !inBar, KeyAim.x == nil, cursor.at != nil || focused != nil { KeyAim.x = from.midX }
        let start = inBar && step == .down ? NSRect(x: seen.minX, y: from.minY, width: 1, height: from.height)
            : KeyAim.x.map { NSRect(x: $0, y: from.minY, width: 1, height: from.height) } ?? from
        let sheet = window.sheetParent != nil
        let controls = single + fixed.filter { sheet || $0.place.minY > seen.minY - 20 }
        let all = controls.map(\.place) + wide.map(\.place)
        if let i = step.next(from: start, among: all) {
            let p = all[i], far = step == .down ? p.minY - seen.maxY : seen.minY - p.maxY
            // Something to read lies between: go on there first.
            if far > seen.height * 0.35 { scrollOn(step == .down ? 1 : -1); return true }
            if i < controls.count { show(controls[i].stop, p, seen) } else {
                cursor.clear()
                KeyAim.entering = true
                wide[i - controls.count].stop.chosen(true)
                reveal(p, seen)
            }
            return true
        }
        guard step == .up, !sheet else { return false }
        if inBar {
            // Words above a list that does not scroll: the bar is one row further up.
            let above = fixed.filter { $0.place.maxY <= from.minY + 1 }
            guard let i = KeyStep.up.next(from: from, among: above.map(\.place)) else { return false }
            cursor.go(to: (above.first { $0.stop.corner == KeyStopView.chosenTab } ?? above[i]).stop)
            return true
        }
        if begin(), glide.target > range.lowerBound + 1 {
            // Something to read is left above; the last bit comes along on the way to the bar.
            if glide.target - range.lowerBound > visibleHeight * 0.45 { scrollOn(-1); return true }
            scrollOn(-2)
        }
        // At the very top: the bar, first the word of the place one is in.
        let bar = fixed.filter { $0.place.maxY <= seen.minY + 20 }
        guard let i = KeyStep.up.next(from: NSRect(x: seen.midX - seen.width * 0.12, y: seen.minY + 20, width: 1, height: 1), among: bar.map(\.place)) else { return false }
        let chosen = bar.first { $0.stop.corner == KeyStopView.chosenTab } ?? bar[i]
        below = cursor.at ?? focused?.stop
        cursor.go(to: chosen.stop)
        return true
    }

    private func show(_ s: KeyStopView, _ place: NSRect, _ seen: NSRect) {
        cursor.go(to: s)
        if s.inPage { reveal(place, seen) }
    }

    /// Brings a place into view with some room around it.
    private func reveal(_ p: NSRect, _ seen: NSRect) {
        guard begin() else { return }
        toEnd = 0
        let pending = glide.target - glide.position   // the page may still be on its way
        let room = min(40, max((seen.height - p.height) / 2, 0))
        var d: CGFloat = 0
        if p.maxY - pending > seen.maxY - room { d = p.maxY - pending - (seen.maxY - room) }
        if p.minY - pending < seen.minY + room { d = p.minY - pending - (seen.minY + room) }
        guard abs(d) > 1 else { return }
        let to = min(max(glide.target + d, range.lowerBound), range.upperBound)
        if reduceMotion { glide.target = to; glide.position = to; glide.velocity = 0; show(); return }
        glide.target = to
        run()
    }

    private func scrollOn(_ d: CGFloat) {
        guard begin() else { return }
        toEnd = 0
        let to = min(max(glide.target + d * visibleHeight * 0.3, range.lowerBound), range.upperBound)
        if reduceMotion { glide.target = to; glide.position = to; glide.velocity = 0; show(); return }
        glide.target = to
        run()
    }

    private func arrow(_ d: CGFloat, _ e: NSEvent) {
        if heldKey == nil, walk(d < 0 ? .up : .down) { return }
        if e.isARepeat, heldKey == e.keyCode, !reduceMotion { return }
        guard begin() else { return }
        toEnd = 0
        guard range.upperBound - range.lowerBound > 1 else { focusNext(d); return }
        if reduceMotion { jump(to: glide.target + d * step); return }
        if heldKey != nil { glide.release(step: 0) }
        heldKey = e.keyCode
        glide.press(d)
        run()
    }

    private func page(_ d: CGFloat, _ again: Bool) {
        guard begin() else { return }
        toEnd = 0
        let way = visibleHeight * 0.88
        if again, abs(glide.target - glide.position) > way / 2 { return }
        move(to: glide.target + d * way)
    }

    private func end(_ d: CGFloat) {
        guard begin() else { return }
        toEnd = d
        move(to: d < 0 ? range.lowerBound : range.upperBound)
    }

    /// Nothing has the focus: the shelf in view gets it, and the key. Otherwise the key had its chance.
    private func sideways(_ e: NSEvent) {
        if let step = KeyStep(e.keyCode), walk(step) { return }
        guard let window, window.firstResponder === window, begin() else { return }
        focusInView()
        if window.firstResponder !== window { window.sendEvent(e) }
    }

    /// The controller's right stick, -1 (up) to 1 (down).
    func push(_ y: CGFloat) {
        if y == 0 { glide.stick = 0; return }
        guard begin() else { return }
        toEnd = 0
        glide.stick = y
        run()
    }

    // MARK: Movement

    private var reduceMotion: Bool { Accessible.lessMotion }
    private var clip: NSClipView? { scroll?.contentView }
    private var visibleHeight: CGFloat {
        guard let scroll else { return 0 }
        return scroll.contentView.bounds.height - scroll.contentInsets.top - scroll.contentInsets.bottom
    }
    private var step: CGFloat { min(max(visibleHeight * 0.16, 100), 220) }

    /// From the first to the last position, the space under the top bar included.
    private var range: ClosedRange<CGFloat> {
        guard let clip else { return 0...0 }
        var r = clip.bounds
        r.origin.y = -1e7
        let low = clip.constrainBoundsRect(r).minY
        r.origin.y = 1e7
        return low...max(low, clip.constrainBoundsRect(r).minY)
    }

    /// Takes up the page the key is meant for: the one around the focus, else the one that came last.
    private func begin() -> Bool {
        let focus = window?.firstResponder as? NSView
        let pages = anchors.compactMap(\.scrollView)
        guard let s = pages.last(where: { focus?.isDescendant(of: $0) == true }) ?? pages.last else { return false }
        if s !== scroll { stop(); scroll = s }
        if link == nil {
            glide = PageGlide()
            glide.position = s.contentView.bounds.minY; glide.target = glide.position
            glide.speed = min(max(visibleHeight * 1.5, 900), 2400)
            shown = glide.position
        }
        return true
    }

    private func move(to y: CGFloat) {
        if reduceMotion { jump(to: y); return }
        glide.target = min(max(y, range.lowerBound), range.upperBound)
        focusInView()
        run()
    }

    private func jump(to y: CGFloat) {
        glide.target = min(max(y, range.lowerBound), range.upperBound)
        glide.position = glide.target; glide.velocity = 0
        show()
        focusInView()
    }

    private func run() {
        guard link == nil, let scroll else { return }
        lastTick = 0
        link = scroll.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    private func stop() {
        link?.invalidate(); link = nil
        heldKey = nil; toEnd = 0
        glide = PageGlide()
    }

    @objc private func tick(_ l: CADisplayLink) {
        guard let clip, clip.window != nil else { stop(); return }
        // Pictures or rows above changed their height, or a wheel turned: go on from there.
        let moved = clip.bounds.minY - shown
        if abs(moved) > 1 { glide.shift(by: moved) }
        let now = l.targetTimestamp
        let dt = lastTick == 0 ? l.duration : min(max(now - lastTick, 0), 0.05)
        lastTick = now
        let range = range
        if toEnd != 0 { glide.target = toEnd < 0 ? range.lowerBound : range.upperBound }   // a lazy page grows on the way
        glide.advance(dt, in: range)
        if reduceMotion { glide.position = glide.target; glide.velocity = 0 }
        show()
        if glide.resting { focusInView(); stop() }
    }

    private func show() {
        guard let scroll, let clip else { return }
        let scale = scroll.window?.backingScaleFactor ?? 2
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: (glide.position * scale).rounded() / scale))
        scroll.reflectScrolledClipView(clip)
        shown = clip.bounds.minY
    }

    /// The key came up, or the window lost the keyboard.
    @objc private func letGo() {
        guard heldKey != nil else { return }
        heldKey = nil
        glide.release(step: step)
        focusInView()
    }

    /// Fingers on the trackpad take over.
    @objc private func taken(_ n: Notification) {
        if let s = n.object as? NSScrollView, s === scroll, link != nil { stop() }
    }

    // MARK: Focus follows the page

    /// Shelves and Cover Flow in the page: as wide as a page and focusable. Buttons, sliders and text fields are not.
    private func stops() -> [(view: NSView, frame: NSRect)] {
        guard let clip else { return [] }
        var list: [(NSView, NSRect)] = []
        func walk(_ v: NSView) {
            for c in v.subviews where !c.isHidden {
                if c.acceptsFirstResponder, !(c is NSControl), !(c is NSText), !(c is NSScrollView) {
                    let f = c.convert(c.bounds, to: clip)
                    if f.width > clip.bounds.width * 0.5, f.height > 90 { list.append((c, f)); continue }
                }
                if !(c is NSScrollView) { walk(c) }
            }
        }
        walk(clip)
        return list.sorted { $0.1.minY < $1.1.minY }
    }

    /// Only from one shelf to another or from nowhere, never away from a control.
    private func current(_ stops: [(view: NSView, frame: NSRect)]) -> (free: Bool, index: Int?) {
        guard let window, window.firstResponder !== window else { return (true, nil) }
        let i = stops.firstIndex { $0.view === window.firstResponder }
        return (i != nil, i)
    }

    /// Left and right go to the shelf you look at. The line that decides wanders from the top of the window
    /// to its bottom as the page goes from start to end, so every shelf gets its turn.
    private func focusInView() {
        let stops = stops(), now = current(stops), range = range
        guard !cursor.isOn, now.free, !stops.isEmpty, let scroll else { return }
        let y = min(max(glide.target, range.lowerBound), range.upperBound)
        let part = range.upperBound - range.lowerBound > 1 ? (y - range.lowerBound) / (range.upperBound - range.lowerBound) : 0
        let line = y + scroll.contentInsets.top + visibleHeight * part
        func away(_ f: NSRect) -> CGFloat { max(f.minY - line, line - f.maxY, 0) }
        guard let best = stops.indices.min(by: { away(stops[$0].frame) < away(stops[$1].frame) }), best != now.index else { return }
        window?.makeFirstResponder(stops[best].view)
    }

    /// A page that fits the window has nothing to scroll: up and down go from shelf to shelf.
    private func focusNext(_ d: CGFloat) {
        let stops = stops(), now = current(stops)
        guard now.free else { return }
        let i = now.index.map { $0 + Int(d) } ?? 0
        if stops.indices.contains(i) { window?.makeFirstResponder(stops[i].view) }
    }
}
