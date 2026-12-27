import AppKit
import GameController

/// Controller buttons for Medium's own pages: they act like the arrow keys, Return and Esc. macOS sends them only while Medium is in front, so a
/// running game keeps its controller to itself. Held directions repeat, like keys do.
@MainActor
final class PadInput {
    enum Press { case left, right, up, down, confirm, back, extra, mark, previous, next, menu, view, home }

    static let shared = PadInput()
    /// A page that takes the buttons itself (Big Picture).
    var handler: ((Press) -> Void)?
    /// Something in front of every page that takes all buttons (the launch).
    var overlay: ((Press) -> Void)?
    /// The couch welcome: takes the plain buttons before they mean anything.
    var probe: ((Face) -> Void)?
    enum Face { case a, b, x, y, menu }
    /// A sheet that waits for a button of the controller, any of them ("press the button you mean").
    var capture: ((PadButton) -> Void)? { didSet {
        guard capture != nil else { return }
        heldInCapture = GCController.controllers().contains { $0.extendedGamepad.flatMap(PadButton.pressed) != nil }
    } }
    /// The button that opened the question is still down: it is not the answer.
    private var heldInCapture = false
    /// The welcome lies over every page: the pages behind it must not hear the buttons.
    var welcoming = false
    /// A web page in front: the left stick moves a pointer, A clicks.
    weak var pointer: PadPointer?
    /// Controllers whose B confirms.
    private(set) var swapped: Set<String> = []
    private var tunes: [String: PadTune] = [:]
    private var tilted: [ObjectIdentifier: Press] = [:]
    private var held: [Press: Task<Void, Never>] = [:]
    private var started = false
    private weak var nav: Navigation?

    func start(_ nav: Navigation) {
        guard !started else { return }
        started = true
        self.nav = nav
        KeyInput.shared.start()
        PadMenus.shared.start()
        // The side button of a mouse goes back, as in a browser.
        NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { e in
            guard e.buttonNumber == 3 else { return e }
            MainActor.assumeIsolated { PadInput.shared.nav?.back() }
            return nil
        }
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in PadInput.shared.listen() }
            }
        }
        // In the background nobody tells Medium that a button was let go.
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if !QuickMenu.shared.isOpen { PadInput.shared.letGo() } }
        }
        listen()
    }

    private func letGo() {
        held.values.forEach { $0.cancel() }; held = [:]; tilted = [:]
        pointer?.push = .zero; pointer?.scroll = 0
        for w in NSApp.windows { PageKeys.existing(w)?.push(0) }
    }

    /// After calibration.
    func retune() { listen() }

    private func listen() {
        letGo(); small = []; both = false   // a controller that left never lets go
        tunes = PadTune.all
        swapped = Set(tunes.filter(\.value.swapped).keys)
        for c in GCController.controllers() {
            guard let pad = c.extendedGamepad else { continue }
            pad.valueChangedHandler = { g, _ in
                MainActor.assumeIsolated {
                    let me = PadInput.shared
                    guard let ask = me.capture else { return }
                    let b = PadButton.pressed(g)
                    if me.heldInCapture { me.heldInCapture = b != nil; return }
                    if let b { me.heldInCapture = true; ask(b) }
                }
            }
            func button(_ b: GCControllerButtonInput?, _ press: Press, repeats: Bool = false) {
                b?.pressedChangedHandler = { _, _, down in MainActor.assumeIsolated { PadInput.shared.set(press, down, repeats: repeats) } }
            }
            button(pad.dpad.left, .left, repeats: true); button(pad.dpad.right, .right, repeats: true)
            button(pad.dpad.up, .up, repeats: true); button(pad.dpad.down, .down, repeats: true)
            // macOS opens Apple Games with the Home button and takes others for pictures of the screen. In Medium they are Medium's.
            for b in c.physicalInputProfile.allButtons where b === pad.buttonHome || b.isBoundToSystemGesture { b.preferredSystemGestureState = .disabled }
            button(pad.buttonHome, .home)
            let id = ObjectIdentifier(c), tune = tunes[c.vendorName ?? c.productCategory] ?? PadTune()
            pad.leftThumbstick.valueChangedHandler = { _, x, y in MainActor.assumeIsolated {
                let v = tune.left.fix(SIMD2(x, y))
                if let p = PadInput.shared.pointer { PadInput.shared.tilt(id, .zero); p.push = v } else { PadInput.shared.tilt(id, v) }
            } }
            pad.rightThumbstick.valueChangedHandler = { _, x, y in
                MainActor.assumeIsolated {
                    let y = tune.right.fix(SIMD2(x, y)).y
                    // The page that was pushed may lie behind something by now.
                    if abs(y) < 0.15 { for w in NSApp.windows { PageKeys.existing(w)?.push(0) } }
                    if let p = PadInput.shared.pointer { p.scroll = abs(y) < 0.15 ? 0 : y; return }
                    guard PadInput.shared.handler == nil, PadInput.shared.probe == nil, let w = PadInput.front else { return }
                    PageKeys.existing(w)?.push(abs(y) < 0.15 ? 0 : -CGFloat(y))
                }
            }
            func face(_ b: GCControllerButtonInput, _ f: Face, _ press: Press?) {
                b.pressedChangedHandler = { _, _, down in
                    MainActor.assumeIsolated {
                        if let probe = PadInput.shared.probe { if down { probe(f) }; return }
                        if let press { PadInput.shared.set(press, down, repeats: false) }
                    }
                }
            }
            face(pad.buttonA, .a, tune.swapped ? .back : .confirm); face(pad.buttonB, .b, tune.swapped ? .confirm : .back)
            face(pad.buttonX, .x, .mark); face(pad.buttonY, .y, .extra)
            button(pad.leftShoulder, .previous); button(pad.rightShoulder, .next); button(pad.buttonMenu, .menu); button(pad.buttonOptions, .view)
        }
    }

    /// Big Picture gets the keyboard's keys like a controller's buttons, whatever has the focus: covers that come in
    /// take it, and the keys then moved them instead of the row on top.
    func takes(_ e: NSEvent) -> Bool {
        guard let handler, overlay == nil, probe == nil, !QuickMenu.shared.isOpen, e.type == .keyDown, let w = e.window, w.sheetParent == nil, w.attachedSheet == nil,
              e.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else { return false }
        let press: Press
        switch e.keyCode {
        case ArrowKeys.left: press = .left
        case ArrowKeys.right: press = .right
        case ArrowKeys.up: press = .up
        case ArrowKeys.down: press = .down
        case 36, 76: press = .confirm
        case 49: press = .extra
        case 53: press = .back
        default: return false
        }
        if !e.isARepeat || press == .left || press == .right { handler(press) }
        return true
    }

    /// The stronger direction counts; it lets go later than it takes hold, so a shaky thumb moves once.
    private func tilt(_ id: ObjectIdentifier, _ v: SIMD2<Float>) {
        let old = tilted[id], n = max(abs(v.x), abs(v.y))
        // Pushed at a slant: the way it already goes keeps the lead, else it hops between the two.
        let lead: Float = old == .left || old == .right ? 1.5 : old == nil ? 1 : 1 / 1.5
        let sideways = abs(v.x) * lead > abs(v.y)
        let new: Press? = n < (old == nil ? 0.5 : 0.35) ? nil : sideways ? (v.x < 0 ? .left : .right) : (v.y < 0 ? .down : .up)
        guard new != old else { return }
        tilted[id] = new
        if let old { set(old, false, repeats: true) }
        if let new { set(new, true, repeats: true) }
    }

    /// Heard in the background too while a game runs: then only for the quick menu.
    private var small: Set<Press> = []
    /// Both were down together: that is the quick menu, and letting go of Menu means nothing.
    private var both = false
    private func set(_ press: Press, _ down: Bool, repeats: Bool) {
        if !down { held[press]?.cancel(); held[press] = nil }   // whatever is in front by now, letting go ends it
        if capture != nil { return }
        if PadMenus.shared.isOpen {
            held[press]?.cancel(); held[press] = nil
            guard down else { return }
            PadMenus.shared.press(press)
            guard repeats else { return }
            held[press] = Task {
                try? await Task.sleep(for: .milliseconds(360))
                while !Task.isCancelled, PadMenus.shared.isOpen { PadMenus.shared.press(press); try? await Task.sleep(for: .milliseconds(105)) }
            }
            return
        }
        if let probe { if press == .menu, down { probe(.menu) }; return }
        if press == .menu || press == .view {
            let had = small.count == 2
            if down, press == .menu { both = false }
            if down { small.insert(press) } else { small.remove(press) }
            if small.count == 2 { both = true }
            if had != (small.count == 2) { QuickMenu.shared.pad(both: small.count == 2) }
        }
        if press == .home {
            if down { home() }
            return
        }
        // Another window came in front, Steam's for example: the controller brings Medium back.
        if press == .menu, down, !NSApp.isActive, Couch.shared.on, !Couch.shared.isPlaying { both = true; Couch.shared.bringBack(); return }
        guard press != .view, NSApp.isActive || QuickMenu.shared.isOpen else { return }
        held[press]?.cancel(); held[press] = nil
        if press == .menu {   // when it is let go: held with View it opens the quick menu
            if !down, !both { KeyInput.shared.used(); send(.menu) }
            return
        }
        guard down else { if handler == nil, press != .back { key(press, .keyUp) }; return }
        NSCursor.setHiddenUntilMouseMoves(true)
        KeyInput.shared.used()
        if Eggs.shared.pad(press) { return }
        send(press)
        guard repeats else { return }
        held[press] = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(360))
                while true {
                    guard NSApp.isActive || QuickMenu.shared.isOpen else { return }
                    self?.send(press, again: true)
                    try await Task.sleep(for: .milliseconds(105))
                }
            } catch {}
        }
    }

    /// In a game the quick menu; else Medium, from wherever one is, with the games.
    private func home() {
        if Couch.shared.isPlaying { KeyInput.shared.used(); QuickMenu.shared.toggle(); return }
        if !NSApp.isActive { Couch.shared.bringBack(); return }
        if welcoming { return }
        pointer?.end()
        nav?.web = nil; nav?.showAddGame = false; nav?.showNewBottle = false
        if nav?.bigPicture == true { nav?.home() } else { nav?.enterBigPicture() }
    }

    /// The window the buttons are for. macOS names none as the key window now and then (after another program was in
    /// front, or on a television): the buttons did nothing then.
    static var front: NSWindow? {
        var w = NSApp.keyWindow ?? NSApp.mainWindow ?? FullScreen.shared.window
        while let s = w?.attachedSheet { w = s }
        return w
    }

    /// A command in the line below, clicked with the mouse: the same as the button. On its way there the mouse has let go
    /// of what was chosen, so that comes back first.
    func click(_ press: Press) {
        if press == .confirm, handler == nil, overlay == nil, pointer == nil, let w = Self.front { PageKeys.existing(w)?.cursor.again() }
        KeyInput.shared.used()
        send(press)
        if handler == nil, press == .confirm { key(press, .keyUp) }
    }

    private func send(_ press: Press, again: Bool = false) {
        if QuickMenu.shared.isOpen {
            switch press {
            case .back: QuickMenu.shared.close()
            case .left, .right, .up, .down, .confirm: key(press, .keyDown, again: again)
            default: break
            }
            return
        }
        if let pointer {
            switch press {
            case .confirm: if !again { pointer.click() }
            case .back: pointer.back()
            case .up: pointer.jump(1)
            case .down: pointer.jump(-1)
            case .menu: pointer.end(); pointer.close()   // some pages send Back forward again
            default: break
            }
            return
        }
        // A sheet or question lies in front: the buttons are its own.
        if let w = Self.front, w.sheetParent != nil {
            if PadMenus.shared.question(w, press) { return }
            // A field that waits for typing must not keep the controller: it goes on to the buttons.
            if w.firstResponder is NSText, [.up, .down, .left, .right, .confirm].contains(press) { w.makeFirstResponder(nil) }
            switch press {
            case .back: key(.back, .keyDown); key(.back, .keyUp)
            case .previous, .next, .menu, .extra, .mark: break
            default: key(press, .keyDown, again: again)
            }
            return
        }
        if let overlay { if !again { overlay(press) }; return }
        if welcoming {
            switch press {
            case .left, .right, .up, .down, .confirm: key(press, .keyDown, again: again)
            case .back: key(.back, .keyDown); key(.back, .keyUp)
            default: break
            }
            return
        }
        if handler == nil, press == .previous || press == .next { nav?.step(press == .next ? 1 : -1); return }
        if let handler {
            if again, press == .up || press == .down { return }   // Big Picture: one row per push
            handler(press); return
        }
        switch press {
        case .back: nav?.back()
        case .menu: nav?.bigPicture == true ? nav?.leaveBigPicture() : nav?.enterBigPicture()
        default:
            // The field on a page (the shop's search) lets the controller go on; the search over everything steers its own list.
            if let w = Self.front, w.firstResponder is NSText, nav?.searching != true { w.makeFirstResponder(nil) }
            key(press, .keyDown, again: again)
        }
    }

    /// The key a button stands for, sent to the window in front.
    private func key(_ press: Press, _ type: NSEvent.EventType, again: Bool = false) {
        let code: UInt16
        switch press {
        case .left: code = ArrowKeys.left
        case .right: code = ArrowKeys.right
        case .up: code = ArrowKeys.up
        case .down: code = ArrowKeys.down
        case .confirm: code = 36
        case .back: code = 53
        default: return
        }
        if type == .keyUp { PageKeys.released(code) }
        guard let w = Self.front, let e = KeyInput.event(type, code, repeats: again, window: w.windowNumber) else { return }
        KeyInput.pass(e, to: w)
    }
}

// MARK: - A phone as a controller

extension PadInput {
    private static let phoneID = ObjectIdentifier(PhoneLink.self)

    /// The phone's buttons do in Medium what a real controller's do.
    func phone(_ old: PhonePad, _ new: PhonePad) {
        if let ask = capture {
            let b = new.pressed
            if b == nil || old.pressed != nil { return }
            if let b { ask(b) }
            return
        }
        for (bit, press, repeats) in [(0x4, .left, true), (0x8, .right, true), (0x1, .up, true), (0x2, .down, true), (PhonePad.guide, .home, false),
                                      (0x100, .previous, false), (0x200, .next, false), (0x10, .menu, false), (0x20, .view, false)] as [(UInt16, Press, Bool)]
        where (old.buttons ^ new.buttons) & bit != 0 { set(press, new.buttons & bit != 0, repeats: repeats) }
        for (bit, face, press) in [(0x1000, .a, .confirm), (0x2000, .b, .back), (0x4000, .x, .mark), (0x8000, .y, .extra)] as [(UInt16, Face, Press)]
        where (old.buttons ^ new.buttons) & bit != 0 {
            let down = new.buttons & bit != 0
            if let probe { if down { probe(face) } } else { set(press, down, repeats: false) }
        }
        if old.left != new.left {
            if let p = pointer { tilt(Self.phoneID, .zero); p.push = abs(new.left.x) + abs(new.left.y) < 0.15 ? .zero : new.left } else { tilt(Self.phoneID, new.left) }
        }
        if old.right != new.right {
            let y = abs(new.right.y) < 0.15 ? 0 : new.right.y
            if y == 0 { for w in NSApp.windows { PageKeys.existing(w)?.push(0) } }
            if let p = pointer { p.scroll = y; return }
            guard handler == nil, probe == nil, NSApp.isActive, let w = Self.front else { return }
            PageKeys.existing(w)?.push(-CGFloat(y))
        }
    }
}
