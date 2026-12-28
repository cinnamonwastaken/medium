// Draws the disc of Medium's icon, whose hole is the play sign. Started by ci/make-icon.py: icon <folder>
import AppKit
let out = CommandLine.arguments[1], sp = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: sp, components: [CGFloat(h >> 16 & 255) / 255, CGFloat(h >> 8 & 255) / 255, CGFloat(h & 255) / 255, a])! }
let radius: CGFloat = 330, high: CGFloat = 250, soft: CGFloat = 34
func draw(_ size: Int, scale: CGFloat, back: Bool, shadow: Bool, _ name: String) {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sp, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(size) / 1024; c.translateBy(x: 0, y: CGFloat(size)); c.scaleBy(x: k, y: -k)
    if back { c.drawLinearGradient(CGGradient(colorsSpace: sp, colors: [color(0x24262F), color(0x0B0C11)] as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: 0, y: 1024), options: []) }
    c.translateBy(x: 512, y: 512); c.scaleBy(x: scale, y: scale)
    let w = high * sqrt(3) / 2, x = -0.4 * w, p = [CGPoint(x: x, y: -high / 2), CGPoint(x: x + w, y: 0), CGPoint(x: x, y: high / 2)]
    let disc = CGMutablePath(); disc.addEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)); disc.move(to: CGPoint(x: x, y: 0))
    for i in 0..<3 { disc.addArc(tangent1End: p[i], tangent2End: p[(i + 1) % 3], radius: soft) }; disc.closeSubpath()
    if shadow { c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -20 * k), blur: 60 * k, color: color(0, 0.6)); c.addPath(disc); c.setFillColor(color(0)); c.fillPath(using: .evenOdd); c.restoreGState() }
    c.addPath(disc); c.clip(using: .evenOdd)
    let six = [0xEAF2FF, 0x9AD7FF, 0xB9A5FF, 0xFFB3D1, 0xFFE0B0, 0xF7FFF0], all = (six + six + [six[0]]).map { color($0).components! }, n = 2880
    c.setShouldAntialias(false)   // the fans touch: smooth edges would leave fine lines between them
    for i in 0..<n {
        let f = Double(i) / Double(n) * 12, a = Int(f), u = CGFloat(f - Double(a)), g = Double(i) / Double(n) * 2 * .pi + 0.6, e = g + 2 * .pi / Double(n) * 1.6
        c.setFillColor(CGColor(colorSpace: sp, components: (0..<3).map { all[a][$0] + (all[a + 1][$0] - all[a][$0]) * u } + [1])!)
        c.move(to: .zero); c.addLine(to: CGPoint(x: 400 * cos(g), y: 400 * sin(g))); c.addLine(to: CGPoint(x: 400 * cos(e), y: 400 * sin(e))); c.closePath(); c.fillPath() }
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png")) }
draw(1024, scale: 1, back: false, shadow: false, "disc")
draw(1024, scale: 1.12, back: true, shadow: true, "square")
draw(432, scale: 0.8, back: false, shadow: true, "android")
// The large disc of the installer and the welcome: drawn three times as large and made smaller, so that its edge is smooth while it turns.
draw(4320, scale: 1, back: false, shadow: false, "large")
let large = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "\(out)/large.png")))!.cgImage!
let small = CGContext(data: nil, width: 1440, height: 1440, bitsPerComponent: 8, bytesPerRow: 0, space: sp, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
small.interpolationQuality = .high; small.draw(large, in: CGRect(x: 0, y: 0, width: 1440, height: 1440))
try! NSBitmapImageRep(cgImage: small.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/installer.png"))
