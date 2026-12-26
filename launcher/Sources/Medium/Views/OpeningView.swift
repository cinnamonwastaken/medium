import AppKit
import SwiftUI

/// The opening plays at every start. Remembers which installed copy has been opened: a new one also shows what is new.
enum Opening {
    private static let key = "openedCopy"

    static var plays: Bool {
        #if DEBUG
        let e = ProcessInfo.processInfo.environment
        return e["MEDIUM_OPENING"] != nil || e["MEDIUM_QUIET"] == nil
        #else
        return true
        #endif
    }

    static var isNew: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MEDIUM_PAGE"] != nil { return false }
        #endif
        return UserDefaults.standard.string(forKey: key) != copy
    }

    static func done() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MEDIUM_PAGE"] != nil { return }
        #endif
        UserDefaults.standard.set(copy, forKey: key)
    }

    /// The look of this start. With "changing" the next one is remembered.
    static func look(lessMotion: Bool) -> OpeningStyle {
        #if DEBUG
        if let asked = forced?.style { return asked }
        #endif
        if lessMotion { return .fade }
        let d = UserDefaults.standard, chosen = d.string(forKey: Preferences.Key.opening).flatMap(OpeningStyle.init) ?? .changing
        guard chosen == .changing else { return chosen }
        let next = OpeningStyle.next(after: d.string(forKey: Preferences.Key.lastOpening).flatMap(OpeningStyle.init))
        d.set(next.rawValue, forKey: Preferences.Key.lastOpening)
        return next
    }

    #if DEBUG
    /// MEDIUM_OPENING=focus, turn, rise or fade; with "@0.3" it stops that many seconds after its start, for a picture.
    static let forced: (style: OpeningStyle, stop: Double?)? = {
        let parts = (ProcessInfo.processInfo.environment["MEDIUM_OPENING"] ?? "").split(separator: "@").map(String.init)
        guard let s = parts.first.flatMap(OpeningStyle.init), s != .changing else { return nil }
        return (s, parts.count > 1 ? Double(parts[1]) : nil)
    }()
    #endif

    /// Changes when the app is replaced, not when it is only started again.
    private static let copy: String = {
        guard let url = Bundle.main.executableURL, let a = try? FileManager.default.attributesOfItem(atPath: url.path) else { return "?" }
        let changed = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(a[.systemFileNumber] ?? 0)-\(Int(changed))-\(a[.size] ?? 0)"
    }()
}

/// The first page of the introduction takes the word over from the opening: where its headline has it, and when it is there.
@MainActor @Observable
final class WordHandover {
    static let shared = WordHandover()
    /// The opening is up and will bring the word.
    @ObservationIgnored var isComing = false
    /// The word in the headline, in the window's coordinates.
    @ObservationIgnored var spot: CGRect?
    /// Counts the words that arrived.
    var landed = 0
}

/// The name on black, with one short sound: letter by letter it comes in, stays a moment and makes room for the page.
/// A click or a key skips it.
struct OpeningView: View {
    var reduceMotion: Bool
    /// The name stands still: the page can be built behind it.
    var covers: () -> Void
    /// The page may be used from now on; the word is on its way out.
    var done: () -> Void
    /// Nothing is left of it.
    var gone: () -> Void
    @State private var style: OpeningStyle?
    @State private var time = 0.0
    @State private var leave = 0.0
    @State private var over = false
    /// Where the word goes when the introduction takes it.
    @State private var flight: (scale: CGFloat, by: CGSize)?
    @State private var word = CGRect.zero
    @State private var fades = false

    var body: some View {
        ZStack {
            Color.black.opacity(over ? 0 : 1)
            if let style {
                Text(verbatim: "Medium")
                    .font(.ui(84, .bold)).foregroundStyle(.white).fixedSize()
                    .textRenderer(OpeningLetters(time: time, leave: leave, style: style, size: 84 * Accessible.textScale))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { word = $0 }
                    .scaleEffect(flight?.scale ?? 1)
                    .offset(flight?.by ?? .zero)
                    .opacity(fades ? 0 : 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .allowsHitTesting(!over)
        .background { if !over { KeyGrabber { _ in finish() } } }
        .task {
            style = Opening.look(lessMotion: reduceMotion)
            await Sounds.prepare(.opening)
            try? await Task.sleep(for: .milliseconds(350))   // the window has settled
            guard !Task.isCancelled, !over else { return }
            Sounds.play(.opening)
            #if DEBUG
            if let stop = Opening.forced?.stop { time = stop; return }
            #endif
            withAnimation(.linear(duration: OpeningLetters.lasts)) { time = OpeningLetters.lasts }
            try? await Task.sleep(for: .seconds(1.2))
            if Task.isCancelled { return }
            covers()
            try? await Task.sleep(for: .seconds(1.25))
            if !Task.isCancelled { finish() }
        }
        .accessibilityElement(children: .combine)
    }

    private func finish() {
        guard !over else { return }
        let hand = WordHandover.shared, came = time > 0
        withAnimation(.smooth(duration: 0.6)) { over = true }
        done()   // the sound rings out under the page
        Task {
            // Skipped early: the page behind is being built right now.
            for _ in 0..<12 where hand.isComing && hand.spot == nil { try? await Task.sleep(for: .milliseconds(16)) }
            if hand.isComing, let spot = hand.spot, came, !reduceMotion, word.width > 0 {
                let to = (scale: spot.width / word.width, by: CGSize(width: spot.midX - word.midX, height: spot.midY - word.midY))
                withAnimation(.smooth(duration: 0.65)) { flight = to }
                try? await Task.sleep(for: .milliseconds(600))
                land(hand)
                withAnimation(.linear(duration: 0.12)) { fades = true }   // the headline's own word, drawn for its size, lies under it
                try? await Task.sleep(for: .milliseconds(140))
            } else {
                land(hand)
                withAnimation(.easeOut(duration: 0.4)) { if reduceMotion || style == .fade { fades = true } else { leave = 1 } }
                try? await Task.sleep(for: .milliseconds(620))
            }
            gone()
        }
    }

    private func land(_ hand: WordHandover) { hand.isComing = false; hand.landed += 1 }
}

/// Draws the word letter by letter, `time` seconds after its start.
struct OpeningLetters: TextRenderer {
    /// In real seconds: the animation around it has to be linear.
    static let lasts = 1.2
    var time: Double
    /// 0 to 1: the letters move apart and go.
    var leave: Double
    var style: OpeningStyle
    var size: CGFloat
    var animatableData: AnimatablePair<Double, Double> {
        get { .init(time, leave) }
        set { time = newValue.first; leave = newValue.second }
    }
    /// Room for the blur and for letters on their way.
    var displayPadding: EdgeInsets { EdgeInsets(top: size * 0.4, leading: size * 0.6, bottom: size * 0.4, trailing: size * 0.6) }

    /// Seconds between two letters, and what one takes.
    static func pace(_ s: OpeningStyle) -> (apart: Double, takes: Double) {
        switch s {
        case .turn: (0.06, 0.6)
        case .rise: (0.05, 0.9)
        case .fade: (0, 0.35)
        default: (0.055, 0.7)
        }
    }

    /// How far a letter is, 0 to 1. Only `rise` goes over by a little and comes back.
    static func part(_ s: OpeningStyle, _ i: Int, _ time: Double) -> Double {
        let p = pace(s), t = time - p.apart * Double(i)
        guard t > 0 else { return 0 }
        guard t < p.takes else { return 1 }
        if s == .rise {
            let damp = 0.8, w = 9.0, turn = w * (1 - damp * damp).squareRoot()
            return 1 - exp(-damp * w * t) * (cos(turn * t) + damp / (1 - damp * damp).squareRoot() * sin(turn * t))
        }
        return 1 - pow(1 - t / p.takes, 3)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            let letters = line.flatMap { Array($0) }
            let base = line.typographicBounds.origin.y
            for (i, one) in letters.enumerated() {
                let r = one.typographicBounds.rect, came = Self.part(style, i, time)
                guard came > 0 else { continue }
                let left = min(max(leave, 0), 1)
                var c = context
                c.opacity = (style == .rise ? 1 : min(came * (style == .fade ? 1 : 1.3), 1)) * (1 - left)
                c.translateBy(x: (Double(i) - Double(letters.count - 1) / 2) * left * size * 0.09, y: 0)
                switch style {
                case .rise:
                    // Out of its own line: nothing shows below it. The round letters stand a hair lower than the line.
                    if came < 1 { c.clip(to: Path(CGRect(x: r.minX - size, y: base - size * 1.5, width: r.width + 2 * size, height: size * 1.52))) }
                    c.translateBy(x: 0, y: (1 - came) * size * 0.85)
                case .turn:
                    let angle = (1 - came) * 1.45
                    c.translateBy(x: r.midX, y: r.midY + (1 - came) * size * 0.3)
                    c.concatenate(CGAffineTransform(a: 1, b: 0, c: sin(angle) * 0.1, d: cos(angle), tx: 0, ty: 0))
                    c.translateBy(x: -r.midX, y: -r.midY)
                case .fade: break
                default:
                    if came < 0.995 { c.addFilter(.blur(radius: (1 - came) * 14)) }
                    let s = 1.06 - 0.06 * came
                    c.translateBy(x: r.midX, y: r.midY); c.scaleBy(x: s, y: s); c.translateBy(x: -r.midX, y: -r.midY)
                }
                c.draw(one)
            }
        }
    }
}

/// While it is there every key and every button of a controller comes here and nowhere else, except shortcuts with ⌘.
struct KeyGrabber: NSViewRepresentable {
    /// The key's code; nil from a controller's button other than the arrows, A and B.
    var press: (UInt16?) -> Void
    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ v: Catcher, context: Context) { v.press = press }
    static func dismantleNSView(_ v: Catcher, coordinator: ()) { v.stop() }

    final class Catcher: NSView {
        var press: (UInt16?) -> Void = { _ in }
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return stop() }
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                nonisolated(unsafe) let e = e
                return MainActor.assumeIsolated {
                    guard let self, let w = self.window, e.window === w, w.attachedSheet == nil, e.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
                    if !e.isARepeat { self.press(e.keyCode) }
                    return true
                } ? nil : e
            }
            PadInput.shared.overlay = { [weak self] p in
                let codes: [PadInput.Press: UInt16] = [.left: ArrowKeys.left, .right: ArrowKeys.right, .up: ArrowKeys.up, .down: ArrowKeys.down, .confirm: 36, .back: 53]
                self?.press(codes[p])
            }
        }

        func stop() {
            guard let m = monitor else { return }
            NSEvent.removeMonitor(m); monitor = nil
            PadInput.shared.overlay = nil
        }
    }
}
