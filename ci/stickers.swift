// Makes stickers.json: the stickers both editions bring along, as filled paths in a box of 256.
// swift ci/stickers.swift stickers.json [sheet.png]
// Names of stickers (their ids) travel in shared cases: never give one to another picture.
import AppKit
let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent(), args = CommandLine.arguments
struct Part: Encodable { var d: String, c: String }
struct One: Encodable { var id: String, de: String, en: String, parts: [Part] }
var all: [One] = []

// MARK: Icons (Phosphor, MIT, launcher/Resources/Icons)
func icon(_ file: String) -> String {
    let t = try! String(contentsOf: root.appending(path: "launcher/Resources/Icons/\(file).svg"), encoding: .utf8)
    return String(t.firstMatch(of: #/\sd="([^"]+)"/#)!.1)
}
func num(_ v: CGFloat) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() ? "\(Int(r))" : "\(r)" }
/// Every closed line of a path on its own: filled one by one they give the whole shape without its holes.
func pieces(_ d: String) -> String {
    var out = "", at = CGPoint.zero, start = CGPoint.zero
    for m in d.matches(of: #/([a-zA-Z])([^a-zA-Z]*)/#) {
        let cmd = String(m.1), n = m.2.matches(of: #/-?(?:\d+\.?\d*|\.\d+)/#).map { Double(String($0.output))! }, up = cmd.uppercased(), rel = cmd != up
        let size = ["M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "S": 4, "Q": 4, "T": 2, "A": 7, "Z": 0][up]!
        if up == "Z" { out += "Z"; at = start; continue }
        for k in stride(from: 0, to: n.count, by: size) {
            let p = Array(n[k..<k + size]), first = up == "M" && k == 0
            var to = at
            switch up { case "H": to.x = p[0] + (rel ? at.x : 0); case "V": to.y = p[0] + (rel ? at.y : 0); default: to = CGPoint(x: p[size - 2] + (rel ? at.x : 0), y: p[size - 1] + (rel ? at.y : 0)) }
            if first { out += "|M\(num(to.x)),\(num(to.y))"; start = to } else { out += (up == "M" ? (rel ? "l" : "L") : cmd) + p.map { num($0) }.joined(separator: ",") }
            at = to
        }
    }
    return out
}
func solid(_ id: String, _ de: String, _ en: String, _ file: String, _ c: String) { all.append(One(id: id, de: de, en: en, parts: [Part(d: icon(file), c: c)])) }
func lined(_ id: String, _ de: String, _ en: String, _ file: String, _ c: String, _ line: String) {
    let d = icon(file)
    all.append(One(id: id, de: de, en: en, parts: pieces(d).split(separator: "|").map { Part(d: String($0), c: c) } + [Part(d: d, c: line)]))
}
solid("star", "Stern", "Star", "star.fill", "F5B82E"); solid("heart", "Herz", "Heart", "heart.fill", "E8476A"); solid("bolt", "Blitz", "Bolt", "sticker.bolt", "3E7BFA")
solid("leaf", "Blatt", "Leaf", "sticker.leaf", "3FAE5A"); solid("pad", "Controller", "Controller", "sticker.pad", "7A4FE0")
lined("flame", "Flamme", "Flame", "flame", "F47B2B", "8F2A12"); lined("trophy", "Pokal", "Trophy", "trophy", "F2BE3A", "7A4A0C"); lined("moon", "Mond", "Moon", "moon", "8E86F0", "2F2A6B")
lined("cup", "Kaffee", "Coffee", "cup.and.saucer", "F0E2CF", "6B4023"); lined("dice", "Würfel", "Dice", "dice", "E9574B", "FFFFFF"); lined("note", "Musik", "Music", "music.note", "2FB7A8", "0F4F49")

// MARK: Drawn in pixels
let paint: [Character: String] = ["K": "17181C", "W": "FFFFFF", "Y": "F9CB40", "O": "F0962E", "R": "E8364F", "D": "B31F3A", "C": "4CC3F0", "L": "B5ECFF", "B": "2A7FD0", "S": "9DB0C4", "N": "8A5A34",
                                  "G": "CFE6F0", "P": "B14FE0", "V": "57C95B", "I": "F7A8B8"]
func pixels(_ id: String, _ de: String, _ en: String, _ map: String) {
    let rows = map.split(separator: "\n").map(Array.init), wide = rows.map(\.count).max()!, cell = 204 / max(wide, rows.count)
    precondition(rows.allSatisfy { $0.count == wide }, "\(id): \(rows.map(\.count))")
    let x0 = (256 - wide * cell) / 2, y0 = (256 - rows.count * cell) / 2
    var by: [Character: String] = [:]
    for (y, row) in rows.enumerated() {
        var x = 0
        while x < wide { var n = 1; while x + n < wide, row[x + n] == row[x] { n += 1 }; if row[x] != "." { by[row[x], default: ""] += "M\(x0 + x * cell),\(y0 + y * cell)h\(n * cell)v\(cell)h-\(n * cell)Z" }; x += n }
    }
    all.append(One(id: id, de: de, en: en, parts: by.sorted { $0.key < $1.key }.map { Part(d: $0.value, c: paint[$0.key]!) }))
}
pixels("life", "Pixelherz", "Pixel heart", "..KKK...KKK..\n.KRRRK.KRRRK.\nKRWWRRKRRRRRK\nKRWRRRRRRRRRK\nKRRRRRRRRRRDK\nKRRRRRRRRRRDK\n.KRRRRRRRRDK.\n..KRRRRRRDK..\n...KRRRRDK...\n....KRRDK....\n.....KDK.....\n......K......")
pixels("crown", "Krone", "Crown", ".K....K....K.\nKYK..KYK..KYK\nKYYKKYYYKKYYK\nKYYYYYYYYYYYK\nKYYYYYYYYYYYK\nKYRYYYCYYYRYK\nKYYYYYYYYYYYK\nKOOOOOOOOOOOK\n.KKKKKKKKKKK.")
pixels("skull", "Totenkopf", "Skull", "...KKKKKK...\n..KWWWWWWK..\n.KWWWWWWWWK.\nKWWWWWWWWWWK\nKWKKWWWWKKWK\nKWKKWWWWKKWK\nKWWWWKKWWWWK\n.KWWWWWWWWK.\n..KWWWWWWK..\n..KWKWWKWK..\n..KWKWWKWK..\n...KKKKKK...")
pixels("gem", "Kristall", "Gem", "..KKKKKKKKK..\n.KLLCCLCCLLK.\nKLLCCLLLCCBBK\nKKKKKKKKKKKKK\nKLCCCLLLCCCBK\n.KLCCCLCCCBK.\n..KLCCLCCBK..\n...KLCLCBK...\n....KLCBK....\n.....KBK.....\n......K......")
pixels("sword", "Schwert", "Sword", "...........KKK\n..........KSSK\n.........KSWSK\n........KSWSK.\n.......KSWSK..\n......KSWSK...\n.KK..KSWSK....\n.KYKKSWSK.....\n..KYYSSK......\n...KYYK.......\n..KNKYYK......\n.KNK.KKYK.....\nKNK....KK.....\nKK............")
pixels("potion", "Trank", "Potion", "....KKKK....\n....KNNK....\n....KGGK....\n....KGGK....\n...KGGGGK...\n..KGGGGGGK..\n.KPPPPPPPPK.\n.KPWPPPPPPK.\nKPPWPPPPIPPK\nKPPPPPIPPPPK\nKPPPPPPPPPPK\n.KPPPPPPPPK.\n..KKKKKKKK..")
pixels("cat", "Katze", "Cat", ".KK........KK.\nKOOK......KOOK\nKOIOKKKKKKOIOK\nKOOOOOOOOOOOOK\nKOOOOOOOOOOOOK\nKOOKKOOOOKKOOK\nKOOKKOOOOKKOOK\nKOIOOOIIOOOIOK\nKOOOKOOOOKOOOK\n.KOOOKKKKOOOK.\n..KKKKKKKKKK..")
pixels("alien", "Alien", "Alien", "..KK....KK..\n...KKKKKK...\n..KVVVVVVK..\n.KVVVVVVVVK.\nKVVWWVVWWVVK\nKVVWKVVWKVVK\nKVVVVVVVVVVK\nKVVKKKKKKVVK\n.KVVVVVVVVK.\nKVKVKKKKVKVK\nKKKVK..KVKKK\n..KKK..KKK..")
pixels("cool", "Sonnenbrille", "Sunglasses", "...KKKKKK...\n.KKYYYYYYKK.\n.KYYYYYYYYK.\nKYYYYYYYYYYK\nKKKKKKKKKKKK\nKYKWKKKWKKYK\nKYYKKYYKKYYK\nKYYYYYYYYYYK\nKYYKYYYYKYYK\n.KYYKKKKYYK.\n.KKYYYYYYKK.\n...KKKKKK...")

// MARK: Words, in Medium's typeface
let font = { () -> CTFont in
    let url = root.appending(path: "launcher/Resources/Fonts/BricolageGrotesque.ttf") as CFURL
    let d = (CTFontManagerCreateFontDescriptorsFromURL(url) as! [CTFontDescriptor])[0]
    let axis = 0x77676874 as CFNumber   // wght
    return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(d, [kCTFontVariationAttribute: [axis: 800]] as CFDictionary), 100, nil)
}()
func svg(_ p: CGPath) -> String {
    var s = ""
    p.applyWithBlock { e in
        let q = e.pointee.points, n = { (i: Int) in "\(num(q[i].x)),\(num(q[i].y))" }
        switch e.pointee.type {
        case .moveToPoint: s += "M" + n(0); case .addLineToPoint: s += "L" + n(0); case .addQuadCurveToPoint: s += "Q" + n(0) + "," + n(1)
        case .addCurveToPoint: s += "C" + n(0) + "," + n(1) + "," + n(2); default: s += "Z" }
    }
    return s
}
func lettering(_ text: String, in r: CGRect, turn: CGFloat = 0) -> CGPath {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font])), p = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        for i in 0..<CTRunGetGlyphCount(run) {
            var g = CGGlyph(), at = CGPoint.zero
            CTRunGetGlyphs(run, CFRange(location: i, length: 1), &g); CTRunGetPositions(run, CFRange(location: i, length: 1), &at)
            if let one = CTFontCreatePathForGlyph(font, g, nil) { p.addPath(one, transform: CGAffineTransform(translationX: at.x, y: at.y)) }
        }
    }
    let b = p.boundingBoxOfPath, k = min(r.width / b.width, r.height / b.height)
    var t = CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: turn).scaledBy(x: k, y: -k).translatedBy(x: -b.midX, y: -b.midY)
    return p.normalized(using: .winding).copy(using: &t)!   // the typeface's letters are made of parts that overlap
}
func pill(_ r: CGRect, _ corner: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil) }
/// A seal with soft points.
func burst(_ n: Int, _ r: CGFloat, _ deep: CGFloat) -> CGPath {
    let p = CGMutablePath(), steps = n * 12
    for i in 0..<steps { let a = CGFloat(i) / CGFloat(steps) * 2 * .pi, q = r * (1 + deep * cos(CGFloat(n) * a)), at = CGPoint(x: 128 + q * cos(a), y: 128 + q * sin(a)); if i == 0 { p.move(to: at) } else { p.addLine(to: at) } }
    p.closeSubpath(); return p
}
func word(_ id: String, _ name: String, _ parts: [(CGPath, String)]) { all.append(One(id: id, de: name, en: name, parts: parts.map { Part(d: svg($0.0), c: $0.1) })) }
word("gg", "GG", [(lettering("GG", in: CGRect(x: 26, y: 60, width: 204, height: 136)), "FF4D6D")])
word("lol", "LOL", [(lettering("LOL", in: CGRect(x: 24, y: 70, width: 208, height: 116)), "F6B92B")])
word("wow", "WOW", [(lettering("WOW", in: CGRect(x: 24, y: 70, width: 208, height: 116)), "3E7BFA")])
word("hundred", "100 %", [(burst(14, 98, 0.05), "F5B82E"), (lettering("100%", in: CGRect(x: 52, y: 84, width: 152, height: 88), turn: -0.14), "3A2503")])
word("first", "#1", [(burst(20, 100, 0.03), "2F6BDE"), (lettering("#1", in: CGRect(x: 66, y: 78, width: 124, height: 100)), "FFFFFF")])
word("ten", "10/10", [(pill(CGRect(x: 26, y: 82, width: 204, height: 92), 24), "17181C"), (lettering("10/10", in: CGRect(x: 48, y: 98, width: 160, height: 60)), "7DF0B2")])
word("coop", "Co-op", [(pill(CGRect(x: 26, y: 82, width: 204, height: 92), 46), "3FA35B"), (lettering("Co-op", in: CGRect(x: 50, y: 98, width: 156, height: 62)), "FFFFFF")])

let e = JSONEncoder(); e.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
let text = "[\n" + all.map { String(decoding: try! e.encode($0), as: UTF8.self) }.joined(separator: ",\n") + "\n]\n"
try text.write(to: URL(filePath: args[1]), atomically: true, encoding: .utf8)
print("\(all.count) stickers, \(text.utf8.count / 1024) KB")

if args.count > 2 {   // all of them to look at
    let cols = 9, side = 200, rows = (all.count + cols - 1) / cols
    let ctx = CGContext(data: nil, width: cols * side, height: rows * side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.22, blue: 0.3, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: cols * side, height: rows * side))
    for (i, s) in all.enumerated() {
        let doc = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"256\" height=\"256\" viewBox=\"0 0 256 256\">" + s.parts.map { "<path fill-rule=\"evenodd\" fill=\"#\($0.c)\" d=\"\($0.d)\"/>" }.joined() + "</svg>"
        guard let img = NSImage(data: Data(doc.utf8))?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("no picture:", s.id); continue }
        ctx.draw(img, in: CGRect(x: i % cols * side, y: (rows - 1 - i / cols) * side, width: side, height: side).insetBy(dx: 10, dy: 10))
    }
    try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: args[2]))
}
