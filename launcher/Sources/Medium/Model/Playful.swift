import AppKit

// The rules behind the opening, the introduction and the two hidden things, without any view, so they can be tested.

/// How the word comes in at the start. `changing`: another way each time.
enum OpeningStyle: String, CaseIterable, Sendable {
    case changing, focus, turn, rise, fade

    static let ways: [OpeningStyle] = [.focus, .turn, .rise]

    /// The one after the last; the first one when there was none.
    static func next(after last: OpeningStyle?) -> OpeningStyle {
        guard let last, let i = ways.firstIndex(of: last) else { return ways[0] }
        return ways[(i + 1) % ways.count]
    }

    var title: String {
        switch self {
        case .changing: L("Wechselnd")
        case .focus: L("Fokus")
        case .turn: L("Drehung")
        case .rise: L("Aufstieg")
        case .fade: L("Nur einblenden")
        }
    }
}

extension Preferences.Key {
    static let opening = "openingStyle"
    static let lastOpening = "lastOpeningStyle"
}

/// Whether "next" is meant: not in the first moment of a page, not from a held key, not from the rest of a double click.
struct NextGuard {
    static let wait = 0.6
    private(set) var shownAt: TimeInterval?

    /// The page is there from now on. nil: none is, one leaves and the next one comes.
    mutating func shows(at time: TimeInterval?) { shownAt = time }

    func takes(at now: TimeInterval, held: Bool = false, clicks: Int = 1) -> Bool {
        guard let shownAt else { return false }
        return now - shownAt >= Self.wait && !held && clicks < 2
    }

    /// What just happened, read from the event being handled. One that lies back has nothing to do with it.
    @MainActor static var press: (held: Bool, clicks: Int) {
        guard let e = NSApp.currentEvent, ProcessInfo.processInfo.systemUptime - e.timestamp < 0.5 else { return (false, 1) }
        switch e.type {
        case .keyDown: return (e.isARepeat, 1)
        case .leftMouseDown, .leftMouseUp: return (false, e.clickCount)
        default: return (false, 1)
        }
    }
}

/// Up up down down left right left right B A.
struct SecretCode {
    enum Key { case up, down, left, right, a, b }
    static let order: [Key] = [.up, .up, .down, .down, .left, .right, .left, .right, .b, .a]
    /// The A key is an arrow too, so a press can mean more than one thing.
    private var pressed: [Set<Key>] = []

    /// true with the last key of the sequence. Any other key breaks it.
    mutating func press(_ keys: Set<Key>) -> Bool {
        pressed.append(keys)
        if pressed.count > Self.order.count { pressed.removeFirst() }
        guard matched == Self.order.count else { return false }
        pressed = []
        return true
    }

    /// How many keys of the sequence have been pressed.
    var matched: Int {
        for n in stride(from: min(pressed.count, Self.order.count), to: 0, by: -1) where zip(pressed.suffix(n), Self.order).allSatisfy({ $0.contains($1) }) { return n }
        return 0
    }

    mutating func forget() { pressed = [] }
}

/// Three clicks, each soon after the last.
struct QuickTaps {
    static let needed = 3, pause = 1.2
    private(set) var count = 0
    private var last: TimeInterval = -.infinity

    mutating func tap(at now: TimeInterval) -> Bool {
        count = now - last <= Self.pause ? count + 1 : 1
        last = now
        guard count >= Self.needed else { return false }
        count = 0
        return true
    }
}

/// A disc on a good bearing: a push adds to its speed, air and bearing take it away again.
struct DiscSpin {
    /// Both in turns, clockwise.
    private(set) var angle = 0.0
    private(set) var speed = 0.0
    var perMinute: Double { abs(speed) * 60 }
    var isResting: Bool { speed == 0 }

    /// Like on the drives of old.
    static let steps: [(perMinute: Double, name: String)] = [(60, "1x"), (240, "4x"), (600, "16x"), (1200, "52x")]
    var step: String? { Self.steps.last { perMinute >= $0.perMinute }?.name }
    var isTooFast: Bool { perMinute >= Self.steps.last!.perMinute }

    static let coast = 7.0, brake = 0.35

    init(perMinute: Double = 0) { speed = perMinute / 60 }

    /// `held`: a finger rests on it.
    mutating func advance(_ dt: Double, held: Bool = false) {
        guard speed != 0, dt > 0 else { return }
        let tau = held ? Self.brake : Self.coast, decay = exp(-dt / tau)
        angle += speed * tau * (1 - decay)
        speed *= decay
        speed -= min(abs(speed), 0.03 * dt) * (speed < 0 ? -1 : 1)   // the bearing: it does come to rest
        if abs(speed) < 0.01 { speed = 0 }
    }

    /// The finger went `turns` around the middle in `dt` seconds. A slow disc follows it (true: it has been moved already),
    /// a faster one gets a push.
    @discardableResult mutating func push(_ turns: Double, in dt: Double) -> Bool {
        guard turns != 0 else { return false }
        let finger = min(max(turns / max(dt, 0.004), -8), 8)
        let follows: Bool
        if speed * finger > 0, abs(speed) >= abs(finger) { speed += turns * 2; follows = false }       // on top
        else if speed * finger < 0, abs(speed) > 0.5 { speed += turns * 4; follows = false }          // against it
        else { speed = speed * 0.4 + finger * 0.6; angle += turns; follows = true }
        speed = min(max(speed, -25), 25)
        return follows
    }

    /// Without inertia (less motion): only where the finger takes it.
    mutating func turn(_ turns: Double) { angle += turns; speed = 0 }

    /// The way around the middle between two angles in radians, in turns; the short way round.
    static func way(from a: Double, to b: Double) -> Double {
        var d = (b - a) / (2 * .pi)
        d -= d.rounded()
        return d
    }
}

/// For pictures of a test copy: MEDIUM_SHOW=intro:<number or name> · news · skip · lives · disc · disc:<turns per minute>
enum Showing {
    static let what: (name: String, detail: String)? = {
        #if DEBUG
        guard let s = ProcessInfo.processInfo.environment["MEDIUM_SHOW"], !s.isEmpty else { return nil }
        let parts = s.split(separator: ":", maxSplits: 1).map(String.init)
        return (parts[0], parts.count > 1 ? parts[1] : "")
        #else
        return nil
        #endif
    }()
    static var startsAtHello: Bool { what?.name == "intro" && ["", "0", "hello"].contains(what?.detail) }
    static var introduction: Bool { ["intro", "news", "skip"].contains(what?.name) }
}
