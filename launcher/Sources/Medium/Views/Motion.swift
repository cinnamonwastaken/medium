import AppKit
import SwiftUI

/// Whether decorative motion may run: not with Reduce Motion, on a saving Mac, in the background,
/// or while a game needs the GPU.
@propertyWrapper
struct MotionAllowed: DynamicProperty {
    @Environment(\.lessMotion) private var reduce
    @Environment(\.controlActiveState) private var active
    @Environment(LibraryStore.self) private var store
    @MainActor var wrappedValue: Bool {
        !reduce && active != .inactive && !store.anyGameRunning && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}

/// An endless Core Animation: the window server moves the layer, the app itself stays idle.
func setRunning(_ layer: CALayer, _ run: Bool) {
    if run, layer.speed == 0 {
        let paused = layer.timeOffset
        layer.speed = 1; layer.timeOffset = 0; layer.beginTime = 0
        layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - paused
    } else if !run, layer.speed != 0 {
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.speed = 0; layer.timeOffset = now
    }
}

/// The window's blurred art, drifting slowly; a new picture fades over the old one.
struct DriftingImage: NSViewRepresentable {
    var image: NSImage?
    var moving: Bool

    func makeNSView(context: Context) -> DriftView { DriftView() }
    func updateNSView(_ v: DriftView, context: Context) { v.show(image); v.setMoving(moving) }

    final class DriftView: NSView {
        private let holder = CALayer()
        private let picture = CALayer()
        private var current: NSImage?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            picture.contentsGravity = .resizeAspectFill
            picture.magnificationFilter = .trilinear
            holder.addSublayer(picture)
            layer?.addSublayer(holder)
            setRunning(holder, false)
            let move = CAKeyframeAnimation(keyPath: "transform")
            func t(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> CATransform3D {
                CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), s, s, 1)
            }
            move.values = [t(0, 0, 1.12), t(28, -16, 1.2), t(-22, 14, 1.16), t(0, 0, 1.12)]
            move.duration = 60
            move.calculationMode = .cubic
            move.repeatCount = .infinity
            // A slow drift: the window server need not redraw the whole window 120 times a second.
            move.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 15)
            // (1 to 3 points a second on a blurred picture: more would not show)
            move.isRemovedOnCompletion = false
            picture.transform = t(0, 0, 1.12)
            picture.add(move, forKey: "drift")
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            holder.frame = bounds
            picture.bounds = CGRect(origin: .zero, size: bounds.size)
            picture.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
        }

        func show(_ image: NSImage?) {
            guard image !== current else { return }
            current = image
            // On the view's own layer, whose clock never stops.
            let fade = CATransition()
            fade.type = .fade; fade.duration = 0.7
            layer?.add(fade, forKey: "fade")
            CATransaction.begin(); CATransaction.setDisableActions(true)
            picture.contents = SharedPixels.contents(image)
            CATransaction.commit()
        }

        func setMoving(_ on: Bool) { setRunning(holder, on) }
    }
}

/// Behind the covers: the chosen game's wide art, slowly drifting, with a glow in its colour and a few
/// specks of light. All of it runs in the window server.
struct HomeScene: NSViewRepresentable {
    var image: NSImage?
    var tint: Color?
    var moving: Bool
    /// Glow and specks without a picture (the welcome).
    var alone = false

    func makeNSView(context: Context) -> SceneView { let v = SceneView(); if alone { v.alphaValue = 1 }; return v }
    func updateNSView(_ v: SceneView, context: Context) { v.show(image, tint: tint.map { NSColor($0) }); v.setMoving(moving) }

    final class SceneView: NSView {
        private let art = CALayer(), clock = CALayer(), picture = CALayer(), fade = CAGradientLayer()
        private let glow = CAGradientLayer(), specks = CAEmitterLayer()
        private var current: NSImage?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            alphaValue = 0
            picture.contentsGravity = .resizeAspectFill
            picture.minificationFilter = .trilinear
            clock.addSublayer(picture)
            art.addSublayer(clock)
            art.opacity = 0.62
            fade.colors = [1, 0.92, 0.55, 0.15, 0].map { NSColor.black.withAlphaComponent($0).cgColor }
            fade.locations = [0, 0.3, 0.6, 0.85, 1]
            fade.startPoint = CGPoint(x: 0.5, y: 1); fade.endPoint = CGPoint(x: 0.5, y: 0)
            art.mask = fade
            layer?.addSublayer(art)
            glow.type = .radial
            glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
            layer?.addSublayer(glow)

            let drift = CAKeyframeAnimation(keyPath: "transform")
            func t(_ x: CGFloat, _ s: CGFloat) -> CATransform3D { CATransform3DScale(CATransform3DMakeTranslation(x, 0, 0), s, s, 1) }
            drift.values = [t(0, 1.05), t(-26, 1.12), t(22, 1.09), t(0, 1.05)]
            drift.duration = 48; drift.calculationMode = .cubic; drift.repeatCount = .infinity; drift.isRemovedOnCompletion = false
            drift.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            picture.transform = t(0, 1.05)
            picture.add(drift, forKey: "drift")

            let c = CAEmitterCell()
            c.contents = Self.speck
            c.birthRate = 5; c.lifetime = 11; c.lifetimeRange = 4
            c.velocity = 14; c.velocityRange = 10; c.emissionLongitude = .pi / 2; c.emissionRange = 0.9
            c.scale = 0.14; c.scaleRange = 0.12
            c.color = NSColor.white.withAlphaComponent(0).cgColor
            c.alphaSpeed = 0.07; c.alphaRange = 0.1
            specks.emitterCells = [c]
            specks.emitterShape = .rectangle
            specks.renderMode = .additive
            layer?.addSublayer(specks)
            setRunning(clock, false); setRunning(specks, false)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        static let speck: CGImage? = {
            guard let c = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let g = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0.25), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0, 0.35, 1]) else { return nil }
            c.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
            return c.makeImage()
        }()

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let b = bounds, wide = CGRect(x: 0, y: b.height * 0.22, width: b.width, height: b.height * 0.78)   // the upper part of the window
            art.frame = wide
            clock.frame = CGRect(origin: .zero, size: wide.size); fade.frame = clock.frame
            picture.bounds = clock.bounds; picture.position = CGPoint(x: wide.width / 2, y: wide.height / 2)
            glow.frame = CGRect(x: b.midX - b.width * 0.55, y: -b.height * 0.35, width: b.width * 1.1, height: b.height * 0.9)
            specks.frame = b
            specks.emitterPosition = CGPoint(x: b.midX, y: b.height * 0.3); specks.emitterSize = CGSize(width: b.width, height: b.height * 0.6)
            CATransaction.commit()
        }

        func show(_ image: NSImage?, tint: NSColor?) {
            let c = tint ?? .systemIndigo
            glow.colors = [c.withAlphaComponent(0.55).cgColor, c.withAlphaComponent(0.18).cgColor, c.withAlphaComponent(0).cgColor]   // animates by itself
            guard image !== current else { return }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.6; animator().alphaValue = image == nil ? 0 : 1 }
            guard let image else { current = nil; return }   // the old picture fades out with the page
            current = image
            let cross = CATransition()
            cross.type = .fade; cross.duration = 0.6
            art.add(cross, forKey: "cross")
            CATransaction.begin(); CATransaction.setDisableActions(true)
            picture.contents = SharedPixels.contents(image)
            CATransaction.commit()
        }

        func setMoving(_ on: Bool) { setRunning(clock, on); setRunning(specks, on) }
    }
}

/// Leans a cover towards the pointer, with a light that follows it.
struct HoverTilt: ViewModifier {
    var corner: CGFloat = 12
    @State private var size = CGSize(width: 1, height: 1)
    @State private var point: UnitPoint?
    @Environment(\.lessMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let p = reduceMotion ? nil : point
        content
            .overlay {
                RadialGradient(colors: [.white.opacity(0.28), .clear], center: p ?? .center, startRadius: 0, endRadius: size.height * 0.7)
                    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                    .opacity(p == nil ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(p.map { ($0.x - 0.5) * 16 } ?? 0), axis: (0, 1, 0), perspective: 0.6)
            .rotation3DEffect(.degrees(p.map { (0.5 - $0.y) * 12 } ?? 0), axis: (1, 0, 0), perspective: 0.6)
            .scaleEffect(p == nil ? 1 : 1.05)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onContinuousHover { phase in
                withAnimation(.smooth(duration: 0.18)) {
                    if case .active(let at) = phase {
                        point = UnitPoint(x: at.x / max(size.width, 1), y: at.y / max(size.height, 1))
                    } else { point = nil }
                }
            }
    }
}

extension AnyTransition {
    /// Switching games or pages: the old one fades, the new one slides in. It never changes its size on the way: a page that
    /// does no longer reaches the window's edge, so its `softEdges` lay one bar too low and hid the title and its buttons
    /// until it had arrived.
    @MainActor static var page: AnyTransition {
        if Accessible.lessMotion { return .opacity }
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: 36)),
                           removal: .opacity.animation(.smooth(duration: 0.15)))
    }
}

/// Rises into place a moment after its page; `step` spaces out the parts of a page.
struct Arrive: ViewModifier {
    var step: Int
    @State private var here = false
    @Environment(\.lessMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(here ? 1 : 0)
            .offset(y: here || reduceMotion ? 0 : 18)
            .onAppear { withAnimation(.smooth(duration: 0.5).delay(reduceMotion ? 0 : 0.06 * Double(step))) { here = true } }
    }
}

extension View {
    func hoverTilt(corner: CGFloat = 12) -> some View { modifier(HoverTilt(corner: corner)) }
    func arrive(_ step: Int) -> some View { modifier(Arrive(step: step)) }

    /// Medium's panel: a soft, see-through card on the art.
    func panel(_ tint: Color? = nil, corner: CGFloat = 20) -> some View {
        background((tint ?? .white).opacity(tint == nil ? 0.07 : 0.16), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.white.opacity(0.1)))
    }
}

/// Slow light in the game's colour and its neighbours, without any picture. Runs in the window server.
struct ColorFlow: NSViewRepresentable {
    var tint: NSColor
    var moving: Bool

    func makeNSView(context: Context) -> FlowView { FlowView() }
    func updateNSView(_ v: FlowView, context: Context) { v.show(tint); setRunning(v.clock, moving) }

    final class FlowView: NSView {
        let clock = CALayer()
        private let lights = (0..<3).map { _ in CAGradientLayer() }
        private var tint: NSColor?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.addSublayer(clock)
            for l in lights {
                l.type = .radial; l.startPoint = CGPoint(x: 0.5, y: 0.5); l.endPoint = CGPoint(x: 1, y: 1)
                clock.addSublayer(l)
            }
            setRunning(clock, false)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ c: NSColor) {
            guard c != tint, let rgb = c.usingColorSpace(.sRGB) else { return }
            tint = c
            func turned(_ by: CGFloat, _ light: CGFloat) -> NSColor {
                NSColor(hue: (rgb.hueComponent + by + 1).truncatingRemainder(dividingBy: 1), saturation: min(rgb.saturationComponent * 0.9 + 0.1, 0.85), brightness: light, alpha: 1)
            }
            layer?.backgroundColor = turned(0, 0.13).cgColor
            for (l, color) in zip(lights, [turned(0, 0.62), turned(0.05, 0.5), turned(-0.06, 0.46)]) {
                l.colors = [color.withAlphaComponent(0.85).cgColor, color.withAlphaComponent(0.3).cgColor, color.withAlphaComponent(0).cgColor]
            }
        }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let b = bounds, side = max(b.width, b.height) * 1.25
            clock.frame = b
            let places: [[CGPoint]] = [[.init(x: 0.15, y: 0.9), .init(x: 0.45, y: 0.7), .init(x: 0.25, y: 0.4)],
                                       [.init(x: 0.9, y: 0.75), .init(x: 0.6, y: 0.35), .init(x: 1, y: 0.3)],
                                       [.init(x: 0.45, y: 0), .init(x: 0.85, y: 0.15), .init(x: 0.1, y: 0.2)]]
            for (i, l) in lights.enumerated() {
                let way = places[i].map { CGPoint(x: b.width * $0.x, y: b.height * $0.y) }
                l.bounds = CGRect(x: 0, y: 0, width: side, height: side); l.position = way[0]
                let a = CAKeyframeAnimation(keyPath: "position")
                a.values = way + [way[0]]; a.duration = 38 + Double(i) * 11; a.calculationMode = .cubic
                a.repeatCount = .infinity; a.isRemovedOnCompletion = false
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                l.add(a, forKey: "flow")
            }
            CATransaction.commit()
        }
    }
}
