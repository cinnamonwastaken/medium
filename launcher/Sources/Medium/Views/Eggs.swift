import AppKit
import SwiftUI

/// Two hidden things. Nothing in Medium tells about them.
@MainActor @Observable
final class Eggs {
    static let shared = Eggs()
    /// The blank disc lies over the window.
    var disc = false
    @ObservationIgnored private var code = SecretCode()
    @ObservationIgnored private var taps = QuickTaps()
    @ObservationIgnored private weak var nav: Navigation?
    @ObservationIgnored private var back: Task<Void, Never>?

    func start(_ nav: Navigation) {
        self.nav = nav
        switch Showing.what?.name {
        case "disc": disc = true
        case "lives": Task { try? await Task.sleep(for: .seconds(4)); lives() }
        default: break
        }
    }

    /// Home with its covers is in front of everything.
    private var listens: Bool {
        guard let nav, nav.isHome, !disc, PadInput.shared.overlay == nil, !PadInput.shared.welcoming, let w = PadInput.front else { return false }
        return w.sheetParent == nil && DiscHandover.stages.allObjects.contains { $0.window === w && $0.isActive }
    }

    /// Every key of the keyboard passes by here and goes on as always.
    func key(_ e: NSEvent) {
        guard !e.isARepeat else { return }
        guard e.modifierFlags.isDisjoint(with: [.command, .control, .option]), listens else { return code.forget() }
        var keys: Set<SecretCode.Key> = []
        switch e.keyCode {
        case ArrowKeys.up, 13: keys = [.up]
        case ArrowKeys.down, 1: keys = [.down]
        case ArrowKeys.left, 0: keys = [.left]
        case ArrowKeys.right, 2: keys = [.right]
        default: break
        }
        switch e.charactersIgnoringModifiers?.lowercased() {
        case "a": keys.insert(.a)
        case "b": keys.insert(.b)
        default: break
        }
        if code.press(keys) { lives() } else { hint() }
    }

    /// From the third right key on the covers nod: somebody is on to something.
    private func hint() { if code.matched >= 3 { CoverStageView.nod(0.05 + 0.035 * CGFloat(code.matched - 2)) } }

    /// A controller's button. true: it was the B or A at the end. There they would leave Big Picture or start the game.
    func pad(_ p: PadInput.Press) -> Bool {
        guard listens else { code.forget(); return false }
        let keys: Set<SecretCode.Key> = switch p {
        case .up: [.up]
        case .down: [.down]
        case .left: [.left]
        case .right: [.right]
        case .confirm: [.a]
        case .back: [.b]
        default: []
        }
        let last = code.matched >= 8 && (p == .back || p == .confirm)
        let done = code.press(keys)
        if done { lives() } else { hint() }
        return last && (done || code.matched == 9)
    }

    /// All covers turn around once, and the name says what one gets for it.
    private func lives() {
        guard let nav else { return }
        CoverStageView.turnAround()
        Haptics.thump()
        let covers = nav.bigPicture ? nav.big.selection : nav.homeCovers
        covers.note = L("30 Extraleben")
        back?.cancel()
        back = Task {
            try? await Task.sleep(for: .seconds(2))
            for s in [nav.homeCovers, nav.big.selection, covers] where s.note != nil { s.note = nil }
        }
    }

    /// A click on the version number or the little disc beside it. How many turns the disc makes for it.
    func tapVersion() -> Int {
        guard taps.tap(at: ProcessInfo.processInfo.systemUptime) else { Haptics.tick(); return taps.count }
        Haptics.thump()
        withAnimation(.smooth(duration: 0.35)) { disc = true }
        return 3
    }
}

/// Medium's blank disc, small beside the version number: it turns with every click, and says so that there is more.
struct SmallDisc: View {
    var turns: Int
    @Environment(\.lessMotion) private var lessMotion
    /// Drawn before anybody opens its page: on the main thread it cost a frame.
    static func prepare() { Task.detached(priority: .utility) { _ = picture } }
    private nonisolated static let picture = DiscLayer.blank().flatMap { i -> CGImage? in
        guard let c = CoverPictures.canvas(80, 80) else { return nil }
        c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: 80, height: 80))
        // So small, the tracks are one grey: the light has to be stronger to be seen turning.
        c.setBlendMode(.sourceAtop)
        if let g = CGGradient(colorsSpace: nil, colors: [0.65, 0, 0.5, 0, 0.65].map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0) } as CFArray, locations: [0, 0.25, 0.5, 0.75, 1]) { CGContextDrawConicGradient(c, g, CGPoint(x: 40, y: 40), 0) }
        return c.makeImage()
    }
    var body: some View {
        if let p = Self.picture {
            Image(decorative: p, scale: 4).resizable().interpolation(.high).frame(width: 20, height: 20)
                .rotationEffect(.degrees(Double(turns) * 360)).animation(lessMotion ? nil : .easeOut(duration: 1.1), value: turns)
        }
    }
}

/// Medium's blank disc, large on dark. It can be flung and spins on; too fast, it slides out.
struct DiscEgg: View {
    var close: () -> Void
    @State private var dial = Dial()
    @Environment(\.lessMotion) private var reduceMotion

    /// What stands below: read by the words alone.
    @MainActor @Observable final class Dial { var perMinute = 0; var step: String?; var leaving = false }

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width * 0.62, g.size.height * 0.62, 620)
            ZStack {
                Color.black.opacity(0.9).contentShape(Rectangle()).onTapGesture { close() }
                SpinningDisc(side: side, still: reduceMotion, dial: dial, gone: close)
                Words(dial: dial).offset(y: side / 2 + 52)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .background { KeyGrabber { if $0 == 53 { close() } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Disc"))
        .accessibilityAction(.escape) { close() }
    }

    private struct Words: View {
        var dial: Dial
        var body: some View {
            HStack(spacing: 14) {
                Text("\(dial.perMinute) Umdrehungen pro Minute")
                if let s = dial.step { Text(verbatim: s).foregroundStyle(.white) }
            }
            .font(.ui(13)).monospacedDigit().foregroundStyle(QuietStyle())
            .opacity(dial.leaving ? 0 : 1)
            .animation(.smooth(duration: 0.25), value: dial.leaving)
            .allowsHitTesting(false)
        }
    }
}

private struct SpinningDisc: NSViewRepresentable {
    var side: CGFloat
    var still: Bool
    var dial: DiscEgg.Dial
    var gone: () -> Void
    func makeNSView(context: Context) -> SpinView { SpinView() }
    func updateNSView(_ v: SpinView, context: Context) { v.dial = dial; v.gone = gone; v.still = still; v.setSide(side) }

    final class SpinView: NSView {
        var dial: DiscEgg.Dial?
        var gone: () -> Void = {}
        var still = false
        private let disc = DiscLayer(style: .printed)
        private var spin = DiscSpin(perMinute: Showing.what?.name == "disc" ? Double(Showing.what?.detail ?? "") ?? 0 : 0)
        private var link: CADisplayLink?
        private var side: CGFloat = 0
        private var last: CFTimeInterval = 0, told: CFTimeInterval = 0
        private var finger: (angle: Double, at: TimeInterval)?
        private var follows = false, leaving = false, came = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(disc)
            if let blank = DiscLayer.blank() { disc.show(blank) }
        }
        required init?(coder: NSCoder) { nil }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        /// Beside the disc a click closes.
        override func hitTest(_ point: NSPoint) -> NSView? {
            let p = convert(point, from: superview)
            return !leaving && hypot(p.x - bounds.midX, p.y - bounds.midY) < side / 2 ? self : nil
        }

        func setSide(_ s: CGFloat) { guard s != side else { return }; side = s; needsLayout = true }

        override func layout() {
            super.layout()
            guard !leaving else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            disc.setSize(side)
            disc.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
            guard !came, bounds.width > 0 else { return }
            came = true
            show()
            guard !still else { return }
            // From the front: it settles on the spindle.
            let size = CABasicAnimation(keyPath: "transform.scale")
            size.fromValue = 1.35; size.duration = 0.55; size.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            disc.add(size, forKey: "come")
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            link?.invalidate(); link = nil
            guard window != nil else { return }
            link = displayLink(target: self, selector: #selector(tick))
            link?.isPaused = spin.isResting
            link?.add(to: .main, forMode: .common)
        }

        private func show() {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            disc.pose(spin.angle)
            CATransaction.commit()
        }

        @objc private func tick(_ link: CADisplayLink) {
            let now = link.targetTimestamp, dt = last == 0 ? link.duration : min(max(now - last, 0), 0.05)
            last = now
            if let finger {
                if ProcessInfo.processInfo.systemUptime - finger.at > 0.06 { spin.advance(dt, held: true) } else if !follows { spin.advance(dt) }
            } else { spin.advance(dt) }
            show()
            if now - told > 0.12 || spin.isResting { told = now; tell() }
            if spin.isTooFast { leave() }
            if spin.isResting, finger == nil { link.isPaused = true; last = 0 }
        }

        private func tell() {
            guard let dial else { return }
            let n = Int(spin.perMinute.rounded())
            if dial.perMinute != n { dial.perMinute = n }
            if dial.step != spin.step { dial.step = spin.step }
        }

        /// Off the spindle and out to the right, still turning.
        private func leave() {
            guard !leaving else { return }
            leaving = true
            finger = nil
            tell(); dial?.leaving = true
            Haptics.thump()
            let way = CABasicAnimation(keyPath: "position.x"), to = bounds.maxX + side
            way.fromValue = disc.position.x; way.toValue = to
            way.duration = 0.7; way.beginTime = CACurrentMediaTime() + 0.25; way.fillMode = .backwards
            way.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.9, 0.6)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock { [weak self] in MainActor.assumeIsolated { self?.link?.isPaused = true; self?.gone() } }
            disc.position.x = to
            disc.add(way, forKey: "leave")
            CATransaction.commit()
        }

        // MARK: Mouse and finger

        private func angle(_ e: NSEvent) -> Double {
            let p = convert(e.locationInWindow, from: nil)
            return atan2(p.y - bounds.midY, p.x - bounds.midX)
        }

        override func mouseDown(with e: NSEvent) {
            finger = (angle(e), e.timestamp); follows = false
            if !still { last = 0; link?.isPaused = false }
        }

        override func mouseDragged(with e: NSEvent) {
            guard let old = finger, !leaving else { return }
            let a = angle(e), turns = -DiscSpin.way(from: old.angle, to: a)   // clockwise is the way it turns
            finger = (a, e.timestamp)
            if still { spin.turn(turns); show(); return }
            follows = spin.push(turns, in: e.timestamp - old.at)
            link?.isPaused = false
        }

        override func mouseUp(with e: NSEvent) { finger = nil }
    }
}

extension DiscLayer {
    /// Medium's own disc without a game: silver with fine tracks, the name small at the hub.
    nonisolated static func blank() -> CGImage? {
        let d = 1280, side = CGFloat(d), space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: d, height: d, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: side, height: side), middle = CGPoint(x: r.midX, y: r.midY)
        func ring(_ part: CGFloat) -> CGRect { r.insetBy(dx: side * (1 - part) / 2, dy: side * (1 - part) / 2) }
        c.addEllipse(in: ring(0.997)); c.addEllipse(in: ring(0.12)); c.clip(using: .evenOdd)
        c.setFillColor(CGColor(gray: 0.6, alpha: 1)); c.fill(r)
        // The light in the tracks turns with it, very faint; without it nobody would see it turn.
        let light: [CGFloat] = [0.16, 0, 0.1, 0, 0.13, 0, 0.16]
        if let around = CGGradient(colorsSpace: space, colors: light.map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0) } as CFArray,
                                   locations: [0, 0.14, 0.3, 0.46, 0.66, 0.85, 1]) { CGContextDrawConicGradient(c, around, middle, 0.4) }
        c.setLineWidth(1)
        for (i, x) in stride(from: 0.44, to: 0.965, by: 0.0062).enumerated() {
            c.setStrokeColor(CGColor(gray: 0, alpha: i % 13 == 12 ? 0.09 : 0.03)); c.strokeEllipse(in: ring(x))
        }
        c.setStrokeColor(CGColor(gray: 0, alpha: 0.16)); c.setLineWidth(2)
        for x in [0.41, 0.35] as [CGFloat] { c.strokeEllipse(in: ring(x)) }
        c.setStrokeColor(CGColor(gray: 1, alpha: 0.5)); c.setLineWidth(side * 0.006); c.strokeEllipse(in: ring(0.985))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        let name = NSAttributedString(string: "Medium", attributes: [.font: Typeface.font(side * 0.034 / Accessible.textScale, .bold), .foregroundColor: NSColor(white: 0.12, alpha: 0.85)])
        let size = name.size()
        name.draw(at: CGPoint(x: middle.x - size.width / 2, y: middle.y + side * 0.205))
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()
    }
}
