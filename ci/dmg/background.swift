// Draws the picture behind the disk image's window: background <out.tiff>. Finder writes the names under the icons itself, black in light mode and
// white in dark mode, so the plates under them have a middle grey on which both can be read.
import AppKit
let W: CGFloat = 660, H: CGFloat = 480, sp = CGColorSpace(name: CGColorSpace.sRGB)!
for f in (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: CommandLine.arguments[2]), includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
func c(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: sp, components: [CGFloat(h >> 16 & 255) / 255, CGFloat(h >> 8 & 255) / 255, CGFloat(h & 255) / 255, a])! }
func draw(_ k: CGFloat) -> NSBitmapImageRep {
    let x = CGContext(data: nil, width: Int(W * k), height: Int(H * k), bitsPerComponent: 8, bytesPerRow: 0, space: sp, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    x.scaleBy(x: k, y: k); x.setFillColor(c(0x0D0C13)); x.fill(CGRect(x: 0, y: 0, width: W, height: H))
    func glow(_ h: Int, _ a: CGFloat, _ at: CGPoint, _ r: CGFloat) {
        x.drawRadialGradient(CGGradient(colorsSpace: sp, colors: [c(h, a), c(h, a / 3), c(h, 0)] as CFArray, locations: [0, 0.5, 1])!, startCenter: at, startRadius: 0, endCenter: at, endRadius: r, options: []) }
    glow(0x7860FF, 0.5, CGPoint(x: 470, y: 450), 400); glow(0x46AAFF, 0.3, CGPoint(x: 640, y: 120), 330); glow(0xFF78B4, 0.2, CGPoint(x: 0, y: 40), 320)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: x, flipped: false)
    func text(_ s: String, _ size: CGFloat, _ weight: String, _ a: CGFloat, _ y: CGFloat, left: CGFloat? = nil) {
        let wght = 0x77676874   // the font's own axis, "wght"
        let f = NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: "Bricolage Grotesque", .variation: [wght: weight == "Bold" ? 700 : 500]]), size: size)!
        let t = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(white: 1, alpha: a)]); t.draw(at: CGPoint(x: left ?? (W - t.size().width) / 2, y: H - y - t.size().height)) }
    text("Drag Medium onto Applications", 25, "Bold", 1, 34); text("Medium auf „Programme“ ziehen", 15, "Medium", 0.66, 70)
    for at in [170, 490] as [CGFloat] { x.addPath(CGPath(roundedRect: CGRect(x: at - 62, y: H - 284, width: 124, height: 26), cornerWidth: 13, cornerHeight: 13, transform: nil)) }
    x.addPath(CGPath(roundedRect: CGRect(x: 500, y: H - 450, width: 128, height: 26), cornerWidth: 13, cornerHeight: 13, transform: nil))
    x.setFillColor(c(0x8E8AA0)); x.fillPath()
    x.setStrokeColor(c(0xFFFFFF, 0.9)); x.setLineWidth(5); x.setLineCap(.round); x.setLineJoin(.round); let m = H - 196
    x.move(to: CGPoint(x: 292, y: m)); x.addLine(to: CGPoint(x: 368, y: m)); x.move(to: CGPoint(x: 346, y: m + 22)); x.addLine(to: CGPoint(x: 368, y: m)); x.addLine(to: CGPoint(x: 346, y: m - 22)); x.strokePath()
    x.addPath(CGPath(roundedRect: CGRect(x: 24, y: 20, width: W - 48, height: 154), cornerWidth: 20, cornerHeight: 20, transform: nil)); x.setFillColor(c(0xFFFFFF, 0.075)); x.fillPath()
    text("The first time, macOS asks once more", 15, "Bold", 1, 336, left: 44); text("System Settings › Privacy & Security › Open Anyway", 13, "Medium", 0.75, 358, left: 44)
    text("Beim ersten Mal fragt macOS noch einmal nach", 15, "Bold", 1, 392, left: 44); text("Systemeinstellungen › Datenschutz & Sicherheit › Dennoch öffnen", 13, "Medium", 0.75, 414, left: 44)
    let r = NSBitmapImageRep(cgImage: x.makeImage()!); r.size = NSSize(width: W, height: H); return r
}
let i = NSImage(size: NSSize(width: W, height: H)); i.addRepresentation(draw(1)); i.addRepresentation(draw(2))
try! i.tiffRepresentation(using: .lzw, factor: 0)!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
