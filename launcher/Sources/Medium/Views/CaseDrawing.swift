import AppKit

/// How a finished case is drawn, away from the main thread. The measures are the same in both editions (windows/Medium/UI/Cases.cs).
extension CoverPictures {
    typealias Stops = [(CGFloat, CGFloat, CGFloat)]

    nonisolated static func canvas(_ w: CGFloat, _ h: CGFloat) -> CGContext? {
        // The window server's own pixel format: no conversion on upload.
        CGContext(data: nil, width: Int(w.rounded(.up)), height: Int(h.rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
    /// Place, grey, opacity.
    nonisolated static func gradient(_ stops: Stops) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                   colors: stops.map { CGColor(srgbRed: $0.1, green: $0.1, blue: $0.1, alpha: $0.2) } as CFArray, locations: stops.map(\.0))
    }
    nonisolated static func color(_ rgb: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: a)
    }
    /// The rainbow of a hologram, as evenly bright as it gets.
    nonisolated static let rainbow: [UInt32] = [0xFF7AA8, 0xFFC46B, 0xF4F58A, 0x7DF0B2, 0x74C8FF, 0xB79BFF, 0xFF7AA8]
    /// How bright the light runs over a front while its case turns.
    nonisolated static func glint(_ d: CaseDesign) -> Float {
        switch d.finish {
        case .matte: 0
        case .foil: 0.85
        case .gloss: 0.7
        case .natural: switch d.style { case .plain, .console: 0.4; case .jewel, .acrylic: 0.6; case .metal: 0.5; case .box, .cartridge: 0.12 }
        }
    }
    /// That light: a band in the middle of a picture three fronts wide, clear on both sides.
    nonisolated(unsafe) static let lights: (white: CGImage?, foil: CGImage?) = {
        func band(_ foil: Bool) -> CGImage? {
            guard let c = canvas(384, 192) else { return nil }
            let n = 40, space = CGColorSpace(name: CGColorSpace.sRGB)!
            let stops = (0...n).map { CGFloat($0) / CGFloat(n) }
            let colors = stops.map { x -> CGColor in
                let a = pow(max(0, 1 - abs(x - 0.5) / 0.2), 1.6) * (foil ? 0.75 : 0.6)
                guard foil else { return CGColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
                let at = min(max((x - 0.3) / 0.4, 0), 0.999) * CGFloat(rainbow.count - 1)
                return color(rainbow[Int(at)], a)
            }
            guard let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops) else { return nil }
            c.drawLinearGradient(g, start: CGPoint(x: 40, y: 0), end: CGPoint(x: 344, y: 90), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            return c.makeImage()
        }
        return (band(false), band(true))
    }()
    private nonisolated static func tone(_ cg: CGImage) -> CGColor? { ArtPalette.tint(of: cg).map { NSColor($0).cgColor } }

    private nonisolated(unsafe) static let stickers: [CaseSticker: CGImage] = {
        var all: [CaseSticker: CGImage] = [:]
        for s in CaseSticker.allCases {
            guard let look = s.look, let url = Bundle.main.resourceURL?.appending(path: "Icons/\(look.icon).svg"),
                  let i = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: [.ctm: NSAffineTransform(transform: AffineTransform(scale: 8))]),
                  let shape = canvas(256, 256), let c = canvas(256, 256) else { continue }
            let r = CGRect(x: 36, y: 36, width: 184, height: 184)
            func tinted(_ col: CGColor) -> CGImage? {
                shape.clear(CGRect(x: 0, y: 0, width: 256, height: 256)); shape.setBlendMode(.normal); shape.interpolationQuality = .high
                shape.draw(i, in: r); shape.setBlendMode(.sourceIn); shape.setFillColor(col); shape.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
                return shape.makeImage()
            }
            // Cut out with a white rim, as stickers are.
            guard let rim = tinted(CGColor(gray: 1, alpha: 1)), let face = tinted(color(look.color)) else { continue }
            let full = CGRect(x: 0, y: 0, width: 256, height: 256)
            for k in 0..<28 { let a = CGFloat(k) / 28 * 2 * .pi; c.draw(rim, in: full.offsetBy(dx: cos(a) * 16, dy: sin(a) * 16)); c.draw(rim, in: full.offsetBy(dx: cos(a) * 8, dy: sin(a) * 8)) }
            c.draw(face, in: full)
            all[s] = c.makeImage()
        }
        return all
    }()

    /// The front of a case: `picture` is the bare art, w × h.
    private nonisolated static func dress(_ design: CaseDesign, _ picture: CGImage, name: String?, tint: CGColor?, in c: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let all = CGRect(x: 0, y: 0, width: w, height: h), chosen = design.color.map { color($0) }
        let tint = chosen ?? tint ?? CGColor(srgbRed: 0.25, green: 0.3, blue: 0.42, alpha: 1)
        func grey(_ v: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: v, green: v, blue: v, alpha: a) }
        func fill(_ r: CGRect, _ col: CGColor) { c.setFillColor(col); c.fill(r) }
        func shade(_ r: CGRect, _ stops: Stops, sideways: Bool = false) {
            guard let g = gradient(stops) else { return }
            c.saveGState(); c.clip(to: r)
            c.drawLinearGradient(g, start: CGPoint(x: r.minX, y: sideways ? r.minY : r.maxY), end: sideways ? CGPoint(x: r.maxX, y: r.minY) : CGPoint(x: r.minX, y: r.minY), options: [])
            c.restoreGState()
        }
        /// The art without distortion inside a smaller window; what does not fit is cut at top and bottom or the sides.
        func art(in r: CGRect, corner: CGFloat = 0, line: Bool = true) {
            let path = CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil)
            c.saveGState()
            c.addPath(path); c.clip()
            let s = max(r.width / w, r.height / h)
            c.draw(picture, in: CGRect(x: r.midX - w * s / 2, y: r.midY - h * s / 2, width: w * s, height: h * s))
            c.restoreGState()
            guard line else { return }
            c.addPath(path); c.setStrokeColor(grey(0, 0.35)); c.setLineWidth(h * 0.004); c.strokePath()
        }
        let boxed = design.style == .box, spine = (design.spine || boxed) && design.style != .cartridge
        /// Where the front begins, right of the back.
        let side = spine ? (w * 0.1).rounded() : 0
        var front = CGRect(x: side, y: 0, width: w - side, height: h)
        switch design.style {
        case .plain, .box: if side > 0 { art(in: front, line: false) }
        case .console:   // coloured, see-through plastic with a band on top
            fill(all, tint)
            shade(all, [(0, 1, 0.3), (0.12, 1, 0.05), (1, 0, 0.3)])
            let band = h * 0.085, rim = w * 0.035, left = side + rim * (side > 0 ? 1 : 1.6)
            front = CGRect(x: left, y: rim, width: w - rim - left, height: h - band - rim)
            art(in: front, corner: h * 0.006)
            fill(CGRect(x: left, y: h - band * 0.55, width: w * 0.2, height: h * 0.007), grey(1, 0.75))
            fill(CGRect(x: left + w * 0.23, y: h - band * 0.55, width: w * 0.06, height: h * 0.007), grey(1, 0.4))
        case .jewel:   // hinge on the left, clear plastic all around
            fill(all, chosen ?? grey(0.1))
            let hinge = side > 0 ? side : w * 0.085, rim = w * 0.018
            if side == 0 {
                shade(CGRect(x: 0, y: 0, width: hinge, height: h), [(0, 1, 0.22), (0.35, 1, 0.02), (0.7, 1, 0.14), (1, 0, 0.5)], sideways: true)
                for k in 0..<26 { fill(CGRect(x: hinge * 0.3, y: h * (0.03 + 0.0365 * CGFloat(k)), width: hinge * 0.34, height: h * 0.012), grey(0, 0.45)) }
            }
            front = CGRect(x: hinge, y: rim, width: w - hinge - rim, height: h - 2 * rim)
            art(in: front)
            fill(CGRect(x: hinge, y: 0, width: h * 0.003, height: h), grey(1, 0.25))
            // The small tabs that hold the booklet.
            c.setFillColor(grey(1, 0.3))
            for y in [h * 0.22, h * 0.76] { c.fillEllipse(in: CGRect(x: w - rim * 2.4, y: y, width: rim * 2, height: h * 0.05)) }
        case .cartridge:   // a module with grooves and a label
            fill(all, chosen ?? grey(0.56))
            shade(all, [(0, 1, 0.3), (0.05, 1, 0.08), (0.9, 0, 0.12), (1, 0, 0.35)])
            // Its sides fall away: without that it looked like a sheet of paper.
            shade(all, [(0, 1, 0.22), (0.03, 1, 0.04), (0.97, 0, 0.04), (1, 0, 0.3)], sideways: true)
            for k in 0..<6 {
                let y = h - h * 0.028 - h * 0.022 * CGFloat(k)
                fill(CGRect(x: w * 0.09, y: y, width: w * 0.82, height: h * 0.009), grey(0, 0.34))
                fill(CGRect(x: w * 0.09, y: y - h * 0.004, width: w * 0.82, height: h * 0.004), grey(1, 0.22))
            }
            front = CGRect(x: w * 0.09, y: h * 0.13, width: w * 0.82, height: h * 0.7)
            c.addPath(CGPath(roundedRect: front.insetBy(dx: -w * 0.016, dy: -w * 0.016), cornerWidth: h * 0.022, cornerHeight: h * 0.022, transform: nil))
            c.setFillColor(grey(0, 0.28)); c.fillPath()
            art(in: front, corner: h * 0.016)
            // Where it goes in.
            let arrow = CGMutablePath(), y = h * 0.088
            arrow.move(to: CGPoint(x: w * 0.46, y: y)); arrow.addLine(to: CGPoint(x: w * 0.54, y: y)); arrow.addLine(to: CGPoint(x: w * 0.5, y: y - h * 0.032)); arrow.closeSubpath()
            c.addPath(arrow); c.setFillColor(grey(0, 0.35)); c.fillPath()
        case .metal:   // brushed, the art printed on a sunken field
            fill(all, chosen ?? grey(0.62))
            shade(all, [(0, 1, 0.42), (0.18, 1, 0.06), (0.42, 1, 0.26), (0.6, 0, 0.1), (0.82, 1, 0.12), (1, 0, 0.35)])
            var seed: UInt32 = 7
            for k in 0..<Int(h / 2) {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let v = CGFloat(seed) / CGFloat(UInt32.max)
                fill(CGRect(x: 0, y: CGFloat(k) * 2, width: w, height: 1), grey(v > 0.5 ? 1 : 0, abs(v - 0.5) * 0.16))
            }
            let rim = w * 0.05
            front = CGRect(x: side + rim * (side > 0 ? 0.6 : 1), y: rim, width: w - side - rim * (side > 0 ? 1.6 : 2), height: h - 2 * rim)
            c.addPath(CGPath(roundedRect: front.insetBy(dx: -h * 0.004, dy: -h * 0.004), cornerWidth: h * 0.014, cornerHeight: h * 0.014, transform: nil)); c.setFillColor(grey(0, 0.5)); c.fillPath()
            art(in: front, corner: h * 0.012)
        case .acrylic:   // a thick clear block, the art shining into its edges
            c.draw(picture, in: all.insetBy(dx: -w * 0.05, dy: -h * 0.05))
            if let chosen { c.saveGState(); c.setAlpha(0.6); fill(all, chosen); c.restoreGState() }
            fill(all, grey(1, 0.3))
            let rim = w * 0.055
            shade(all, [(0, 1, 0.5), (0.05, 1, 0.05), (0.95, 1, 0.05), (1, 0, 0.2)])
            shade(all, [(0, 1, 0.35), (0.07, 1, 0.02), (0.93, 1, 0.02), (1, 1, 0.3)], sideways: true)
            front = CGRect(x: side + rim * (side > 0 ? 0.6 : 1), y: rim, width: w - side - rim * (side > 0 ? 1.6 : 2), height: h - 2 * rim)
            art(in: front, corner: h * 0.01)
        }
        if spine {
            let r = CGRect(x: 0, y: 0, width: side, height: h)
            if boxed || design.style == .plain || design.style == .acrylic { fill(r, tint) }
            shade(r, boxed ? [(0, 0, 0.6), (1, 0, 0.2)] : [(0, 0, 0.3), (0.3, 1, 0.12), (0.75, 0, 0.05), (1, 0, 0.4)], sideways: true)
            if let name, h > 200 {
                // Readable on any colour: dark on light, white on dark; the shading above makes it darker than its colour.
                let p = tint.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0]
                let bright = p.count > 2 ? 0.3 * p[0] + 0.59 * p[1] + 0.11 * p[2] : p[0]
                let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
                let text = NSAttributedString(string: name, attributes: [.font: Typeface.font(side * 0.5 / Accessible.textScale, .bold), .foregroundColor: bright > (boxed ? 0.82 : 0.66) ? NSColor(white: 0.08, alpha: 0.9) : NSColor(white: 1, alpha: 0.92), .paragraphStyle: style])
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
                c.saveGState()
                c.translateBy(x: side / 2, y: h * 0.95); c.rotate(by: -.pi / 2)   // read from the top down
                let line = text.size().height
                text.draw(with: CGRect(x: 0, y: -line / 2, width: h * 0.9, height: line), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                c.restoreGState()
                NSGraphicsContext.restoreGraphicsState()
            }
            fill(CGRect(x: side, y: 0, width: h * 0.0035, height: h), grey(boxed ? 0.93 : 1, boxed ? 0.5 : 0.22))
        }
        if let s = stickers[design.sticker] {
            let d = w * 0.26
            c.saveGState()
            c.translateBy(x: front.maxX - d * 0.62, y: front.minY + d * 0.62); c.rotate(by: -0.2)
            c.setShadow(offset: CGSize(width: 0, height: -h * 0.004), blur: h * 0.012, color: grey(0, 0.45))
            c.draw(s, in: CGRect(x: -d / 2, y: -d / 2, width: d, height: d))
            c.restoreGState()
        }
        if boxed || design.worn {   // scuffs along the edges, on worn ones scratches too
            var seed: UInt32 = 11
            func random() -> CGFloat { seed = seed &* 1_664_525 &+ 1_013_904_223; return CGFloat(seed) / CGFloat(UInt32.max) }
            for _ in 0..<(design.worn ? 190 : 70) {
                let long = random() * h * 0.03 + h * 0.004, thin = random() * h * (design.worn ? 0.005 : 0.003) + h * 0.001, col = grey(0.95, 0.12 + random() * 0.3), edge = Int(random() * 3.99), at = random()
                let r = switch edge {
                    case 0: CGRect(x: at * w, y: h - thin, width: long, height: thin)
                    case 1: CGRect(x: at * w, y: 0, width: long, height: thin)
                    case 2: CGRect(x: w - thin, y: at * h, width: thin, height: long)
                    default: CGRect(x: boxed ? side - thin : 0, y: at * h, width: thin, height: long)
                }
                fill(r, col)
            }
            if design.worn {
                c.setLineCap(.round)
                for _ in 0..<16 {
                    let x = random() * w, y = random() * h, a = (random() - 0.5) * 1.6 + 0.8, l = (0.03 + random() * 0.13) * h
                    c.setStrokeColor(grey(1, 0.05 + random() * 0.13)); c.setLineWidth(h * (0.0008 + random() * 0.0014))
                    c.move(to: CGPoint(x: x, y: y)); c.addQuadCurve(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l), control: CGPoint(x: x + cos(a + 0.2) * l / 2, y: y + sin(a + 0.2) * l / 2)); c.strokePath()
                }
                shade(all, [(0, 0.35, 0.1), (0.3, 0.3, 0), (0.75, 0.3, 0), (1, 0.2, 0.16)])   // dust
            }
        }
    }

    /// The light that always lies on a front: soft from the top left, without an edge where it ends.
    private nonisolated static func light(_ d: CaseDesign, in c: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        func slant(_ stops: Stops) { if let g = gradient(stops) { c.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: CGPoint(x: w * 0.94, y: h * 0.3), options: []) } }
        func soft(_ a: CGFloat) { slant([(0, 1, a), (0.15, 1, a * 0.66), (0.35, 1, a * 0.27), (0.6, 1, a * 0.05), (0.8, 1, 0)]) }
        switch d.finish {
        case .matte: break
        case .natural: switch d.style { case .plain, .console: soft(0.13); case .jewel, .acrylic: soft(0.24); case .metal: soft(0.1); case .box, .cartridge: break }
        case .gloss:
            soft(0.2)
            slant([(0.3, 1, 0), (0.36, 1, 0.17), (0.54, 1, 0.1), (0.6, 1, 0)])
            slant([(0.64, 1, 0), (0.67, 1, 0.1), (0.7, 1, 0.08), (0.73, 1, 0)])
        case .foil:
            c.saveGState(); c.setBlendMode(.screen); c.clip(to: all)
            let turns = 2, colors = (0..<turns).flatMap { _ in rainbow.dropLast() } + [rainbow[0]]
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors.map { color($0, 0.2) } as CFArray, locations: colors.indices.map { CGFloat($0) / CGFloat(colors.count - 1) }) {
                c.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
            }
            c.restoreGState()
            soft(0.16)
        }
    }

    /// `height`: the cover's, in points; drawn for a 2× display. Below the case and its shadow lies its reflection, a part of its own.
    nonisolated static func draw(_ art: DecodedImage?, wide: Bool, name: String?, height: CGFloat, design: CaseDesign) -> DecodedImage? {
        let h = height * 2, w = (h * 2 / 3).rounded(), px = h / 330   // measures below: pixels for a cover 330 high
        guard let front = canvas(w, h) else { return nil }
        // Whole pixels, whatever the size: else a cover shifts a little when its sharp picture arrives.
        let sheet = CGSize(width: h * size.width, height: h * size.height)
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        front.interpolationQuality = .high
        front.setFillColor(CGColor(srgbRed: 0.17, green: 0.16, blue: 0.23, alpha: 1))
        front.fill(all)
        func fill(_ cg: CGImage, _ fit: Bool, in ctx: CGContext, _ r: CGRect) {
            let sx = r.width / CGFloat(cg.width), sy = r.height / CGFloat(cg.height), s = fit ? min(sx, sy) : max(sx, sy)
            let size = CGSize(width: CGFloat(cg.width) * s, height: CGFloat(cg.height) * s)
            ctx.draw(cg, in: CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height))
        }
        if let cg = art?.cg {
            if wide {   // the store header on a blurred copy of itself
                if let tiny = canvas(12, 18) {
                    tiny.interpolationQuality = .high
                    fill(cg, false, in: tiny, CGRect(x: 0, y: 0, width: 12, height: 18))
                    if let soft = tiny.makeImage() { front.draw(soft, in: all.insetBy(dx: -w * 0.06, dy: -h * 0.06)) }
                }
                fill(cg, true, in: front, all)
            } else {
                fill(cg, false, in: front, all)
            }
        } else if let g = gradient([(0, 1, 0.12), (1, 0, 0.25)]) {
            front.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: .zero, options: [])
            if let name {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: front, flipped: false)
                let style = NSMutableParagraphStyle(); style.alignment = .center
                let text = NSAttributedString(string: name, attributes: [.font: Typeface.font(h * 0.062 / Accessible.textScale, .bold), .foregroundColor: NSColor.white, .paragraphStyle: style])
                let box = text.boundingRect(with: CGSize(width: w * 0.82, height: h * 0.7), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                text.draw(with: CGRect(x: w * 0.09, y: (h - box.height) / 2, width: w * 0.82, height: box.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        if let picture = front.makeImage() { dress(design, picture, name: name, tint: art.flatMap { tone($0.cg) }, in: front, w, h) }
        // The fold where the front opens.
        if !design.spine, design.style == .plain || design.style == .console, let fold = gradient([(0, 1, 0.3), (0.5, 0, 0.3), (1, 0, 0)]) {
            front.drawLinearGradient(fold, start: .zero, end: CGPoint(x: 11 * px, y: 0), options: [])
        }
        light(design, in: front, w, h)
        guard let flat = front.makeImage() else { return nil }
        // Upside down and a little soft: a floor is no mirror.
        let blur: CGFloat = max(2, 2.6 * px), floor = canvas(w / blur, h * reflection / blur)
        if let floor {
            floor.interpolationQuality = .high
            floor.translateBy(x: 0, y: CGFloat(floor.height)); floor.scaleBy(x: 1, y: -1)
            floor.draw(flat, in: CGRect(x: 0, y: 0, width: CGFloat(floor.width), height: h / blur))
        }
        let soft = floor?.makeImage()

        let place = CGRect(x: h * face.minX, y: h * face.minY, width: w, height: h)
        let outline = CGPath(roundedRect: place, cornerWidth: design.style.corner * px, cornerHeight: design.style.corner * px, transform: nil)
        func whole(_ page: CGContext) {
            page.scaleBy(x: CGFloat(page.width) / sheet.width, y: CGFloat(page.height) / sheet.height)
            page.interpolationQuality = .high
            if let soft {
                let strip = CGRect(x: place.minX, y: 0, width: w, height: h * reflection)
                page.saveGState()
                // Round where the case is round, and without its bright edge: that made it a second case lying underneath.
                page.clip(to: strip)
                page.addPath(CGPath(roundedRect: CGRect(x: strip.minX, y: strip.maxY - h, width: w, height: h), cornerWidth: design.style.corner * px, cornerHeight: design.style.corner * px, transform: nil)); page.clip()
                page.draw(soft, in: strip)
                page.setBlendMode(.destinationIn)
                let fade: Stops = (0...8).map { k in let t = CGFloat(k) / 8; return (t, 0, 0.42 * t * t) }
                if let g = gradient(fade) { page.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: strip.maxY), options: []) }
                page.restoreGState()
            }
            page.saveGState()
            page.clip(to: CGRect(x: 0, y: h * (reflection + apart), width: sheet.width, height: sheet.height))   // the shadow keeps to its part
            page.setShadow(offset: CGSize(width: 0, height: -5 * px), blur: 22 * px, color: CGColor(gray: 0, alpha: 0.5))
            page.addPath(outline); page.setFillColor(CGColor(gray: 0, alpha: 1)); page.fillPath()
            page.restoreGState()
            page.saveGState()
            page.addPath(outline); page.clip()
            page.draw(flat, in: place)
            // The edge catches light from above and loses it towards the floor.
            page.addPath(outline); page.setLineWidth(2 * px); page.replacePathWithStrokedPath(); page.clip()
            if let g = gradient([(0, 1, 0.36), (0.25, 1, 0.16), (0.7, 1, 0.07), (1, 1, 0.03)]) { page.drawLinearGradient(g, start: CGPoint(x: 0, y: place.maxY), end: CGPoint(x: 0, y: place.minY), options: []) }
            page.restoreGState()
        }
        // The small ones are many and stay for good: as ordinary pictures they cost less.
        if height > 120 { return SharedPixels.picture(Int(sheet.width.rounded(.up)), Int(sheet.height.rounded(.up)), whole).map(DecodedImage.init) }
        guard let page = canvas(sheet.width, sheet.height) else { return nil }
        whole(page)
        return page.makeImage().map(DecodedImage.init)
    }
}
