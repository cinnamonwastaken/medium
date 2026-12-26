import SwiftUI

/// What a friend sends is a packaged disc: a paper sleeve with a round window. Opened, the ribbon lets go, the disc comes out,
/// turns over to its printed side, and what it brought takes its place. The Windows edition moves the same way
/// (windows/Medium/UI/DiscMail.cs): all of it follows from one time, so change both together.
struct MailPose: Equatable {
    /// 1: tied up.
    var tied = 1.0
    /// How far the disc looks out, 0…1.
    var rise = 0.0
    /// The sleeve has dropped away.
    var gone = 0.0
    /// 0: the shiny side is in front, 1: the printed one.
    var turn = 0.0
    /// The disc is on its way to its place beside the case.
    var land = 0.0

    static let opens = 1.9, shows = 1.4
    private static func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }

    /// Seconds since "Unwrap".
    static func opening(_ t: Double) -> MailPose {
        MailPose(tied: 1 - ease(t / 0.32), rise: ease((t - 0.22) / 0.64), gone: ease((t - 0.75) / 0.55), turn: ease((t - 0.75) / 0.65), land: ease((t - 1.12) / 0.46))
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
    @Environment(LibraryStore.self) private var store
    @Environment(\.lessMotion) private var lessMotion
    var parcel: Parcel
    var open: Bool
    var side: CGFloat = 232
    /// The disc's size and place beside the case it goes to, from the middle.
    var goal = (size: CGFloat(0), x: CGFloat(0))
    @ViewBuilder var content: Content
    @State private var print: CGImage?
    @State private var front: CGImage?
    @State private var on: CGImage?
    @State private var time = 0.0
    @State private var came = Date.now
    @State private var rested = false

    var body: some View {
        ZStack {
            if !(open && lessMotion) {
                // It rocks a little until it is opened, then for nine seconds at most.
                TimelineView(.animation(minimumInterval: nil, paused: lessMotion || open || rested)) { now in
                    let t = now.date.timeIntervalSince(came)
                    MailPicture(time: time, lean: lessMotion ? 0 : sin(t * 3.4) * 1.3 * min(1, max(0, (9 - t) / 1.5)), side: side, goal: goal, front: front, on: on, back: parcel.paper.color, ribbon: parcel.paper.bow ? parcel.paper.ribbon : nil, print: print)
                }
                .allowsHitTesting(false)
            }
            // In front: the disc goes behind its case.
            content
                .scaleEffect(open || lessMotion ? 1 : 0.92).offset(x: open || lessMotion ? 0 : -26)
                .opacity(open ? 1 : 0.001)
                .animation(lessMotion ? .smooth(duration: 0.4) : .spring(duration: 0.6, bounce: 0.2).delay(1.42), value: open)
                .allowsHitTesting(open)
        }
        .onAppear { came = .now }
        .onChange(of: open) { if open { withAnimation(lessMotion ? nil : .linear(duration: MailPose.opens)) { time = MailPose.opens } } }
        .task {
            let paper = parcel.paper
            front = await Task.detached(priority: .userInitiated) { Sleeve.front(paper) }.value?.cg
            on = await Task.detached(priority: .userInitiated) { Sleeve.stickers(paper) }.value?.cg
            let first = parcel.games.first.map { store.entry($0) } ?? store.homeGames.first
            guard let first else { return }
            print = await DiscPrints.shared.print(first, parcel.design)
            try? await Task.sleep(for: .seconds(9)); rested = true
        }
        .accessibilityElement(children: open ? .contain : .ignore)
        .accessibilityLabel(L("Eine verpackte Disc"))
    }
}

/// The sleeve and the disc at one moment.
private struct MailPicture: View, Animatable {
    var time: Double
    var lean: Double
    var side: CGFloat
    var goal: (size: CGFloat, x: CGFloat)
    var front: CGImage?
    var on: CGImage?
    var back: UInt32
    var ribbon: UInt32?
    var print: CGImage?
    nonisolated var animatableData: Double { get { time } set { time = newValue } }

    var body: some View {
        let p = MailPose.opening(time), s = side, fall = p.gone * s * 0.5, paper = 1 - max(0, p.gone - 0.35) / 0.65
        ZStack {
            SleeveBack(color: back, side: s).offset(y: fall).opacity(paper)
            disc(p).offset(x: goal.x * p.land, y: -s * 0.24 * p.rise * (1 - p.land))
            ZStack {
                if let front { Image(decorative: front, scale: 1).resizable().interpolation(.high) }
                if let ribbon { Ribbon(color: ribbon, side: s, tied: p.tied) }
                if let on { Image(decorative: on, scale: 1).resizable().interpolation(.high) }
            }
            .frame(width: s, height: s).offset(y: fall).opacity(paper)
        }
        .frame(width: s, height: s).rotationEffect(.degrees(lean * p.tied))
    }

    private func disc(_ p: MailPose) -> some View {
        let full = side * Sleeve.disc, d = full + (goal.size > 0 ? goal.size - full : 0) * p.land, angle = 180 * (1 - p.turn), shows = p.turn > 0.5 ? print : nil
        return PackedDisc(print: shows, width: d, roll: 24 + 60 * (1 - p.rise) + 90 * (1 - p.turn))
            .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.35)
            .opacity(goal.size > 0 || p.land == 0 ? (time >= MailPose.opens ? 0 : 1) : 1 - p.land)
    }
}

/// The disc in the sleeve; without a print its shiny side.
private struct PackedDisc: View {
    var print: CGImage?
    var width: CGFloat
    var roll: Double
    var body: some View {
        let still = DiscLayer.still(.printed), d = width
        ZStack {
            if let b = still.base { Image(decorative: b, scale: 1).resizable().frame(width: d * 1.16, height: d * 1.16) }
            if let i = print ?? DiscLayer.under { Image(decorative: i, scale: 1).resizable().interpolation(.high).frame(width: d, height: d).rotationEffect(.degrees(roll)) }
            if print != nil, let l = still.sheen { Image(decorative: l, scale: 1).resizable().frame(width: d, height: d) }
        }
    }
}

private struct SleeveBack: View {
    var color: UInt32
    var side: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: side * Sleeve.corner, style: .continuous).fill(Color(cgColor: CoverPictures.color(color)).mix(with: .black, by: 0.55)).padding(1)
            .frame(width: side, height: side).shadow(color: .black.opacity(0.4), radius: 18, y: 9)
    }
}

/// Across the top, above the window. `tied` 0: it has come off.
private struct Ribbon: View {
    var color: UInt32
    var side: CGFloat
    var tied = 1.0
    var body: some View {
        let s = side, c = Color(cgColor: CoverPictures.color(color))
        ZStack {
            LinearGradient(colors: [c.mix(with: .black, by: 0.18), c, c.mix(with: .black, by: 0.18)], startPoint: .top, endPoint: .bottom)
                .frame(width: s, height: s * 0.062).scaleEffect(x: tied).position(x: s / 2, y: s * 0.105)
            Bow(color: c).frame(width: s * 0.32, height: s * 0.203).scaleEffect(1 + (1 - tied) * 0.3).position(x: s / 2, y: s * 0.113 - (1 - tied) * 46).opacity(tied)
        }
        .frame(width: s, height: s)
    }
}

/// A package at rest, for the sender: the stickers lie on it as views and can be moved.
struct Package: View {
    var paper: Wrapping
    var side: CGFloat
    @State private var front: CGImage?
    var body: some View {
        let bare = { var w = paper; w.stickers = []; return w }()
        ZStack {
            SleeveBack(color: paper.color, side: side)
            PackedDisc(print: nil, width: side * Sleeve.disc, roll: 84)
            if let front { Image(decorative: front, scale: 1).resizable().interpolation(.high).frame(width: side, height: side) }
            if paper.bow { Ribbon(color: paper.ribbon, side: side).transition(.scale(scale: 1.15).combined(with: .opacity)) }
        }
        .frame(width: side, height: side)
        .task(id: bare.code) { front = await Task.detached(priority: .userInitiated) { Sleeve.front(bare) }.value?.cg }
    }
}

/// The front of the sleeve: paper with a round window, exactly in the middle, as the disc is.
enum Sleeve {
    /// Of the sleeve's width.
    static let disc: CGFloat = 0.92, window: CGFloat = 0.54, corner: CGFloat = 0.03

    /// `plain`: only the paper, to pick a pattern from.
    nonisolated static func front(_ w: Wrapping, side s: CGFloat = 720, plain: Bool = false) -> DecodedImage? {
        guard let c = CoverPictures.canvas(s, s) else { return nil }
        let all = CGRect(x: 0, y: 0, width: s, height: s), hole = all.insetBy(dx: s * (1 - window) / 2, dy: s * (1 - window) / 2)
        func mix(_ white: CGFloat, _ black: CGFloat) -> CGColor {
            func m(_ v: UInt32) -> CGFloat { (CGFloat(v & 255) / 255 * (1 - white) + white) * (1 - black) }
            return CGColor(srgbRed: m(w.color >> 16), green: m(w.color >> 8), blue: m(w.color), alpha: 1)
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        c.saveGState()
        c.addPath(CGPath(roundedRect: all, cornerWidth: s * (plain ? 0.16 : corner), cornerHeight: s * (plain ? 0.16 : corner), transform: nil)); if !plain { c.addEllipse(in: hole) }; c.clip(using: .evenOdd)
        if let g = CGGradient(colorsSpace: space, colors: [mix(0.1, 0), mix(0, 0.28)] as CFArray, locations: nil) { c.drawLinearGradient(g, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: []) }
        if w.pattern != .plain {
            let t = w.pattern.tile, ink = w.isLight ? "000" : "fff"
            var marks = ""
            for y in stride(from: 0, to: 1000, by: t.high) { for x in stride(from: 0, to: 1000, by: t.wide) { marks += "<path transform=\"translate(\(x) \(y))\" d=\"\(t.path)\"/>" } }
            let doc = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Int(s))\" height=\"\(Int(s))\" viewBox=\"0 0 \(plain ? "400 400" : "1000 1000")\"><g fill=\"#\(ink)\">\(marks)</g></svg>"
            if let i = NSImage(data: Data(doc.utf8))?.cgImage(forProposedRect: nil, context: nil, hints: nil) { c.setAlpha(w.pattern.strength * (w.isLight ? 0.6 : 1)); c.interpolationQuality = .high; c.draw(i, in: all) }
        }
        c.restoreGState()
        if plain { return c.makeImage().map(DecodedImage.init) }
        // Behind the window's foil the disc lies a little deeper.
        let m = CGPoint(x: s / 2, y: s / 2), r = hole.width / 2
        c.saveGState(); c.addEllipse(in: hole); c.clip()
        if let g = CGGradient(colorsSpace: space, colors: [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.34)] as CFArray, locations: nil) { c.drawRadialGradient(g, startCenter: m, startRadius: r * 0.93, endCenter: m, endRadius: r, options: []) }
        if let g = CGGradient(colorsSpace: space, colors: [0.24, 0.03, 0, 0.12].map { CGColor(gray: 1, alpha: $0) } as CFArray, locations: [0.1, 0.42, 0.6, 0.95]) { c.drawLinearGradient(g, start: CGPoint(x: hole.minX, y: hole.maxY), end: CGPoint(x: hole.maxX, y: hole.minY), options: []) }
        c.restoreGState()
        return c.makeImage().map(DecodedImage.init)
    }

    /// What sticks on it, above the ribbon too.
    nonisolated static func stickers(_ w: Wrapping, side s: CGFloat = 720) -> DecodedImage? {
        guard !w.stickers.isEmpty, let c = CoverPictures.canvas(s, s) else { return nil }
        for one in w.stickers {
            guard let i = StickerBook.picture(one.kind) else { continue }
            let d = s * CGFloat(one.size) / 1000
            c.saveGState(); c.translateBy(x: s * CGFloat(one.x) / 1000, y: s * (1 - CGFloat(one.y) / 1000)); c.setShadow(offset: CGSize(width: 0, height: -s * 0.005), blur: s * 0.014, color: CGColor(gray: 0, alpha: 0.45))
            c.rotate(by: -CGFloat(one.turn) * .pi / 180); c.interpolationQuality = .high; c.draw(i, in: CGRect(x: -d / 2, y: -d / 2, width: d, height: d)); c.restoreGState()
        }
        return c.makeImage().map(DecodedImage.init)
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
