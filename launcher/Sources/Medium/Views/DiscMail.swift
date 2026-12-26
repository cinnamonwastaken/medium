import SwiftUI

/// What a friend sends is a packaged disc: a sealed paper sleeve with a window. Opened, the seal lets go, the flap turns up, the disc
/// comes out, turns over to its printed side, and what it brought takes its place. The Windows edition moves the same way
/// (windows/Medium/UI/DiscMail.cs): all of it follows from one time, so change both together.
struct MailPose: Equatable {
    /// 1: closed by the seal.
    var seal = 1.0
    /// 1: the flap is down, -1: it stands up.
    var flap = 1.0
    /// How far the disc looks out, 0…1.
    var rise = 0.0
    /// The sleeve has dropped away.
    var gone = 0.0
    /// 0: the shiny side is in front, 1: the printed one.
    var turn = 0.0
    /// The disc is on its way to its place beside the case.
    var land = 0.0

    static let opens = 2.1, closes = 1.0, shows = 1.6
    private static func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }

    /// Seconds since "Unwrap".
    static func opening(_ t: Double) -> MailPose {
        MailPose(seal: 1 - ease(t / 0.32), flap: 1 - 2 * ease((t - 0.2) / 0.42), rise: ease((t - 0.5) / 0.6), gone: ease((t - 0.95) / 0.55), turn: ease((t - 0.95) / 0.65), land: ease((t - 1.32) / 0.46))
    }
    /// The sender's: the disc slips in, the flap comes down, the seal goes on.
    static func closing(_ t: Double) -> MailPose {
        MailPose(seal: ease((t - 0.72) / 0.28), flap: 2 * ease((t - 0.36) / 0.38) - 1, rise: 0.9 * (1 - ease(t / 0.45)), turn: 1)
    }
}

extension Parcel {
    /// The paper's colour: the case's own, else one that follows from the name. The same on Windows and on the web page (docs/open).
    var wrap: UInt32 {
        if let c = design?.color { return c }
        let some: [UInt32] = [0x5B45D6, 0x2F6BDE, 0x1FA3A3, 0x3FA35B, 0xE8772E, 0xC9343A, 0x9A45C9, 0xDB5A9B]
        let name = title.isEmpty ? games.first?.name ?? "" : title
        return some[name.utf8.reduce(0) { $0 + Int($1) } % some.count]
    }
}

struct DiscMail<Content: View>: View {
    enum State { case peeks, sealed, open }
    @Environment(LibraryStore.self) private var store
    @Environment(\.lessMotion) private var lessMotion
    var parcel: Parcel
    var state: State
    var side: CGFloat = 232
    /// The disc's size and place beside the case it goes to, from the middle.
    var goal = (size: CGFloat(0), x: CGFloat(0))
    @ViewBuilder var content: Content
    @SwiftUI.State private var print: CGImage?
    @SwiftUI.State private var time = 0.0
    @SwiftUI.State private var came = Date.now
    @SwiftUI.State private var rested = false

    var body: some View {
        let open = state == .open
        ZStack {
            if !(open && lessMotion) {
                // It rocks a little until it is opened, then for nine seconds at most.
                TimelineView(.animation(minimumInterval: nil, paused: sends || lessMotion || open || rested)) { now in
                    let t = now.date.timeIntervalSince(came)
                    MailPicture(time: time, lean: sends || lessMotion ? 0 : sin(t * 3.4) * 1.3 * min(1, max(0, (9 - t) / 1.5)), opens: state != .peeks && !sends, side: side, goal: goal, paper: parcel.wrap, bow: parcel.kind == .gift, print: print)
                }
                .allowsHitTesting(false)
            }
            // In front: the disc goes behind its case.
            content
                .scaleEffect(open || lessMotion ? 1 : 0.92).offset(x: open || lessMotion ? 0 : -26)
                .opacity(open ? 1 : 0.001)
                .animation(lessMotion ? .smooth(duration: 0.4) : .spring(duration: 0.6, bounce: 0.2).delay(1.62), value: open)
                .allowsHitTesting(open)
        }
        .onAppear {
            sends = state == .peeks
            came = .now
        }
        .onChange(of: state) { old, new in
            let long = sends ? MailPose.closes : MailPose.opens
            if sends { withAnimation(lessMotion ? nil : .linear(duration: long)) { time = new == .peeks ? 0 : long } }
            else if new == .open { withAnimation(lessMotion ? nil : .linear(duration: long)) { time = long } }
        }
        .task {
            let first = parcel.games.first.map { store.entry($0) } ?? store.homeGames.first
            guard let first else { return }
            print = await DiscPrints.shared.print(first, parcel.design)
            try? await Task.sleep(for: .seconds(9)); rested = true
        }
        .accessibilityElement(children: open ? .contain : .ignore)
        .accessibilityLabel(L("Eine verpackte Disc"))
    }
    /// The sender's sleeve closes, the receiver's opens.
    @SwiftUI.State private var sends = false
}

/// The sleeve and the disc at one moment.
private struct MailPicture: View, Animatable {
    var time: Double
    var lean: Double
    var opens: Bool
    var side: CGFloat
    var goal: (size: CGFloat, x: CGFloat)
    var paper: UInt32
    var bow: Bool
    var print: CGImage?
    nonisolated var animatableData: Double { get { time } set { time = newValue } }

    private var color: Color { Color(cgColor: CoverPictures.color(paper)) }
    /// Gold, but not on golden or white paper.
    private var gold: Color { Color(cgColor: CoverPictures.color([0xE9BD3C, 0xF2F2F0, 0xE8772E].contains(paper) ? 0xC9343A : 0xE9BD3C)) }

    var body: some View {
        let p = opens ? MailPose.opening(time) : MailPose.closing(time), s = side
        let fall = p.gone * s * 0.5, top = s * (opens ? 0.1 : 0.03)
        ZStack {
            Group {
                RoundedRectangle(cornerRadius: s * 0.035, style: .continuous).fill(color.mix(with: .black, by: 0.55)).frame(width: s, height: s)
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 9)
                if p.flap < 0 { flap(p.flap) }
            }
            .offset(y: top + fall).opacity(1 - max(0, p.gone - 0.35) / 0.65)
            disc(p).offset(x: goal.x * p.land, y: (top + s * 0.04 - s * (opens ? 0.27 : 0.4) * p.rise) * (1 - p.land))
            Group {
                front
                if p.flap >= 0 { flap(p.flap) }
                if bow {
                    LinearGradient(colors: [gold.mix(with: .black, by: 0.18), gold, gold.mix(with: .black, by: 0.18)], startPoint: .top, endPoint: .bottom)
                        .frame(width: s, height: s * 0.075).scaleEffect(x: p.seal).offset(y: -s * 0.26)
                    Bow(color: gold).frame(width: s * 0.44, height: s * 0.28).offset(y: -s * 0.285 - (1 - p.seal) * 46)
                        .scaleEffect(1 + (1 - p.seal) * 0.3).opacity(p.seal)
                } else {
                    WaxSeal(color: gold).frame(width: s * 0.17, height: s * 0.17).offset(y: -s * 0.26)
                        .scaleEffect(1 + (1 - p.seal) * 0.45, anchor: UnitPoint(x: 0.5, y: 0.24)).opacity(p.seal)
                }
            }
            .offset(y: top + fall).opacity(1 - max(0, p.gone - 0.35) / 0.65)
        }
        .frame(width: s, height: s).rotationEffect(.degrees(lean * p.seal))
    }

    private func disc(_ p: MailPose) -> some View {
        let full = side * 0.9, d = full + (goal.size > 0 ? goal.size - full : 0) * p.land, angle = 180 * (1 - p.turn)
        let still = DiscLayer.still(.printed), shows = p.turn > 0.5 ? print : nil
        return ZStack {
            if let b = still.base { Image(decorative: b, scale: 1).resizable().frame(width: d * 1.16, height: d * 1.16) }
            if let i = shows ?? DiscLayer.under { Image(decorative: i, scale: 1).resizable().interpolation(.high).frame(width: d, height: d).rotationEffect(.degrees(24 + 60 * (1 - p.rise) + 90 * (1 - p.turn))) }
            if shows != nil, let l = still.sheen { Image(decorative: l, scale: 1).resizable().frame(width: d, height: d) }
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.35)
        .opacity(goal.size > 0 || p.land == 0 ? (time >= MailPose.opens ? 0 : 1) : 1 - p.land)
    }

    /// Paper with a round window; behind its foil lies the disc.
    private var front: some View {
        let s = side, hole = CGRect(x: s * 0.27, y: s * 0.325, width: s * 0.46, height: s * 0.46)
        let sheet = Path { p in p.addRoundedRect(in: CGRect(x: 0, y: 0, width: s, height: s), cornerSize: CGSize(width: s * 0.035, height: s * 0.035)); p.addEllipse(in: hole) }
        return ZStack {
            sheet.fill(LinearGradient(colors: [color.mix(with: .white, by: 0.1), color.mix(with: .black, by: 0.32)], startPoint: .topLeading, endPoint: .bottomTrailing), style: FillStyle(eoFill: true))
            Canvas { c, _ in
                c.clip(to: sheet, style: FillStyle(eoFill: true))
                if bow {   // a gift: play signs, every other row moved by half
                    let sign = Path { p in p.addLines([CGPoint(x: -0.0125, y: -0.016), CGPoint(x: 0.0155, y: 0), CGPoint(x: -0.0125, y: 0.016)]); p.closeSubpath() }
                    for r in 0..<11 { for k in 0..<9 {
                        let one = sign.applying(CGAffineTransform(translationX: (CGFloat(k) * 0.13 + (r.isMultiple(of: 2) ? 0 : 0.065)) * s, y: (CGFloat(r) * 0.1 + 0.03) * s).scaledBy(x: s, y: s).rotated(by: -0.31))
                        c.fill(one, with: .color(.white.opacity(0.19)))
                        c.stroke(one, with: .color(.white.opacity(0.19)), style: StrokeStyle(lineWidth: s * 0.004, lineJoin: .round))
                    } }
                }
                // Folded in at the sides.
                for x in [s * 0.045, s * 0.955] { c.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: s)), with: .color(.black.opacity(0.16))) }
            }
            Ellipse().strokeBorder(.black.opacity(0.28), lineWidth: 2).frame(width: hole.width + 3, height: hole.height + 3).position(x: hole.midX, y: hole.midY)
            Ellipse().fill(LinearGradient(stops: [.init(color: .white.opacity(0.26), location: 0.1), .init(color: .white.opacity(0.03), location: 0.42), .init(color: .clear, location: 0.6), .init(color: .white.opacity(0.12), location: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: hole.width, height: hole.height).position(x: hole.midX, y: hole.midY)
        }
        .frame(width: s, height: s)
    }

    private func flap(_ v: Double) -> some View {
        let s = side, h = s * 0.26, up = v < 0
        return Path { p in
            p.move(to: .zero); p.addLine(to: CGPoint(x: s, y: 0)); p.addLine(to: CGPoint(x: s * 0.93, y: h * 0.86))
            p.addQuadCurve(to: CGPoint(x: s * 0.89, y: h), control: CGPoint(x: s * 0.92, y: h)); p.addLine(to: CGPoint(x: s * 0.11, y: h))
            p.addQuadCurve(to: CGPoint(x: s * 0.07, y: h * 0.86), control: CGPoint(x: s * 0.08, y: h)); p.closeSubpath()
        }
        .fill(LinearGradient(colors: up ? [color.mix(with: .black, by: 0.4), color.mix(with: .black, by: 0.25)] : [color.mix(with: .white, by: 0.06), color.mix(with: .white, by: 0.2)], startPoint: .top, endPoint: .bottom))
        .frame(width: s, height: h).shadow(color: .black.opacity(up ? 0 : 0.3), radius: 5, y: 3)
        .scaleEffect(y: v == 0 ? 0.001 : v, anchor: .top).offset(y: -(s - h) / 2)
    }
}

/// Wax with Medium's triangle pressed into it.
private struct WaxSeal: View {
    var color: Color
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                Path { p in
                    for i in 0..<72 {
                        let a = Double(i) / 72 * 2 * .pi, r = w * (0.48 + 0.018 * sin(a * 9)), q = CGPoint(x: w / 2 + r * cos(a), y: w / 2 + r * sin(a))
                        if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                    }
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.22), color.mix(with: .black, by: 0.24)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                Circle().fill(LinearGradient(colors: [color.mix(with: .black, by: 0.16), color.mix(with: .white, by: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)).padding(w * 0.13)
                Path { p in p.move(to: CGPoint(x: w * 0.41, y: w * 0.34)); p.addLine(to: CGPoint(x: w * 0.68, y: w * 0.5)); p.addLine(to: CGPoint(x: w * 0.41, y: w * 0.66)); p.closeSubpath() }
                    .fill(color.mix(with: .black, by: 0.42))
            }
        }
    }
}

struct Bow: View {
    var color: Color
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                tail(w, h, -1); tail(w, h, 1)
                loop(w, h).fill(shade(.leading, .trailing))
                loop(w, h).fill(shade(.leading, .trailing)).scaleEffect(x: -1)
                RoundedRectangle(cornerRadius: 6).fill(color.mix(with: .white, by: 0.12)).frame(width: w * 0.17, height: h * 0.32).position(x: w / 2, y: h * 0.42)
            }
        }
    }
    private func shade(_ a: UnitPoint, _ b: UnitPoint) -> LinearGradient { LinearGradient(colors: [color.mix(with: .white, by: 0.15), color, color.mix(with: .black, by: 0.3)], startPoint: a, endPoint: b) }
    private func loop(_ w: CGFloat, _ h: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: w * 0.5, y: h * 0.42))
            p.addCurve(to: CGPoint(x: w * 0.02, y: h * 0.3), control1: CGPoint(x: w * 0.36, y: h * 0.02), control2: CGPoint(x: w * 0.06, y: -h * 0.12))
            p.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.42), control1: CGPoint(x: w * 0.0, y: h * 0.78), control2: CGPoint(x: w * 0.34, y: h * 0.72))
        }
    }
    private func tail(_ w: CGFloat, _ h: CGFloat, _ side: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: w * 0.5, y: h * 0.42)); p.addLine(to: CGPoint(x: w * (0.5 + side * 0.24), y: h)); p.addLine(to: CGPoint(x: w * (0.5 + side * 0.15), y: h * 0.9)); p.addLine(to: CGPoint(x: w * (0.5 + side * 0.08), y: h))
            p.closeSubpath()
        }
        .fill(color.mix(with: .black, by: 0.22))
    }
}

extension DiscLayer {
    /// The side that is read: a mirror with the colours of light in it.
    nonisolated static let under: CGImage? = {
        let d: CGFloat = 640, m = d / 2, space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: Int(d), height: Int(d), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: d, height: d), middle = CGPoint(x: m, y: m)
        func ring(_ radius: CGFloat) -> CGRect { CGRect(x: m - radius, y: m - radius, width: radius * 2, height: radius * 2) }
        c.addEllipse(in: r.insetBy(dx: 1, dy: 1)); c.addEllipse(in: ring(d * 0.06)); c.clip(using: .evenOdd)
        func around(_ colors: [CGColor], _ at: [CGFloat], _ angle: CGFloat) { if let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: at) { CGContextDrawConicGradient(c, g, middle, angle) } }
        let light = CGColor(srgbRed: 0.894, green: 0.906, blue: 0.933, alpha: 1), dark = CGColor(srgbRed: 0.463, green: 0.478, blue: 0.541, alpha: 1)
        around([light, dark, light, dark, light, dark, light], [0, 0.13, 0.27, 0.5, 0.63, 0.8, 1], 0)
        // Light splits into its colours in two bows that face each other.
        func bow(_ a: CGFloat) -> [CGColor] { [(1, 0.27, 0.35, 0), (1, 0.27, 0.35, 0.59), (1, 0.75, 0.24, 0.59), (0.35, 0.92, 0.51, 0.55), (0.24, 0.71, 1, 0.59), (0.67, 0.35, 1, 0.59), (0.67, 0.35, 1, 0)].map { CGColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: $0.3 * a) } }
        for angle in [0.35, 0.35 + CGFloat.pi] {
            c.setBlendMode(.softLight); around(bow(1), [0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.31], angle)
            c.setBlendMode(.normal); around(bow(0.43), [0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.31], angle)
        }
        c.setLineWidth(0.8); c.setStrokeColor(CGColor(gray: 1, alpha: 0.09))
        for x in stride(from: d * 0.21, to: m, by: 4.5) { c.strokeEllipse(in: ring(x)) }
        c.setFillColor(CGColor(gray: 0.9, alpha: 0.55)); c.fillEllipse(in: ring(d * 0.17))
        c.setLineWidth(2); c.setStrokeColor(CGColor(gray: 1, alpha: 0.6)); c.strokeEllipse(in: ring(d * 0.17)); c.strokeEllipse(in: ring(m - 3))
        return c.makeImage().map(SharedPixels.moved)
    }()
}
