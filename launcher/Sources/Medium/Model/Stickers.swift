import AppKit
import CryptoKit
import Vision

/// One sticker on a case. Its text is the same in both editions (windows/Medium/Core/Stickers.cs): change both together.
struct Sticker: Hashable, Sendable {
    /// One of Medium's own (stickers.json), or "own-" and the name of the user's picture.
    var kind: String
    /// Its middle on the front, in thousandths from the top left.
    var x: Int, y: Int
    /// How wide, in thousandths of the case.
    var size: Int
    /// Degrees, clockwise.
    var turn: Int

    static let most = 20, sizes = 100...1000
    var isOwn: Bool { kind.hasPrefix("own-") }
    init(_ kind: String, x: Int, y: Int, size: Int = 300, turn: Int = 0) {
        self.kind = kind
        self.x = min(max(x, 0), 1000); self.y = min(max(y, 0), 1000)
        self.size = min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound)
        self.turn = Int((Double(turn) - 360 * (Double(turn) / 360).rounded()).rounded())
    }

    static func text(_ all: [Sticker]) -> String { all.map { "\($0.kind):\($0.x),\($0.y),\($0.size),\($0.turn)" }.joined(separator: ";") }
    /// Leaves out what it does not know. `own`: also the user's own pictures; those of a stranger mean nothing here.
    static func read(_ text: String, own: Bool = true) -> [Sticker] {
        text.prefix(4000).split(separator: ";").prefix(most).compactMap { one in
            let p = one.split(separator: ":"), n = p.count == 2 ? p[1].split(separator: ",").compactMap { Int($0) } : []
            guard n.count == 4, n.allSatisfy({ abs($0) <= 100_000 }) else { return nil }
            let kind = String(p[0])
            guard StickerBook.known(kind) || own && StickerBook.isOwn(kind) else { return nil }
            return Sticker(kind, x: n[0], y: n[1], size: n[2], turn: n[3])
        }
    }
    /// The one sticker a design brings along, as one that can be moved.
    init?(_ s: CaseSticker) {
        guard s != .none else { return nil }
        self.init(s.rawValue, x: 839, y: 893, size: 220, turn: 11)
    }
}

/// Where stickers come from: Medium's own and the user's pictures.
enum StickerBook {
    struct Kind: Decodable, Sendable {
        struct Part: Decodable, Sendable { var d: String, c: String }
        var id: String, de: String, en: String
        var parts: [Part]
        var title: String { Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true ? de : en }
    }
    static let all: [Kind] = {
        guard let url = Bundle.main.url(forResource: "stickers", withExtension: "json"), let d = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Kind].self, from: d)) ?? []
    }()
    private static let byID = Dictionary(all.map { ($0.id, $0) }) { a, _ in a }
    /// Checked against the shape too, so that a test without the file still reads what others wrote.
    static func known(_ id: String) -> Bool { byID.isEmpty ? !id.isEmpty && id.count <= 12 && id.allSatisfy { $0.isASCII && $0.isLowercase } : byID[id] != nil }

    // MARK: Own pictures

    static let dir = Paths.support.appending(path: "Stickers", directoryHint: .isDirectory)
    static func isOwn(_ kind: String) -> Bool { kind.count == 20 && kind.hasPrefix("own-") && kind.dropFirst(4).allSatisfy { $0.isHexDigit && !$0.isUppercase } }
    private static func file(_ kind: String) -> URL { dir.appending(path: "\(kind.dropFirst(4)).png") }

    /// The newest first.
    static func own() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey])) ?? []
        let found = files.compactMap { f -> (String, Date)? in
            let kind = "own-\(f.deletingPathExtension().lastPathComponent)"
            guard f.pathExtension == "png", isOwn(kind) else { return nil }
            return (kind, (try? f.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast)
        }
        return found.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// Medium keeps a small copy. `cutOut`: only what the picture is about, without its background, when macOS finds something.
    static func add(_ picture: URL, cutOut: Bool) throws -> String {
        let scoped = picture.startAccessingSecurityScopedResource()
        defer { if scoped { picture.stopAccessingSecurityScopedResource() } }
        guard let src = CGImageSourceCreateWithURL(picture as CFURL, nil),
              let whole = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1400] as CFDictionary)
        else { throw CocoaError(.fileReadCorruptFile) }
        var cg = trimmed(whole)
        if cutOut, !isClear(whole), let found = subject(whole) { cg = trimmed(found) }
        let k = min(1, 480 / CGFloat(max(cg.width, cg.height)))
        guard let c = CoverPictures.canvas(max(1, CGFloat(cg.width) * k), max(1, CGFloat(cg.height) * k)) else { throw CocoaError(.fileReadCorruptFile) }
        c.interpolationQuality = .high
        c.draw(cg, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
        guard let small = c.makeImage(), let data = NSBitmapImageRep(cgImage: small).representation(using: .png, properties: [:]) else { throw CocoaError(.fileReadCorruptFile) }
        let kind = "own-" + SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: file(kind), options: .atomic)
        return kind
    }
    static func remove(_ kind: String) {
        guard isOwn(kind) else { return }
        try? FileManager.default.removeItem(at: file(kind))
        lock.withLock { drawn[kind] = nil }
    }

    private static func subject(_ cg: CGImage) -> CGImage? {
        let ask = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: cg)
        guard (try? handler.perform([ask])) != nil, let found = ask.results?.first, !found.allInstances.isEmpty,
              let made = try? found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
        let i = CIImage(cvPixelBuffer: made)
        return CIContext().createCGImage(i, from: i.extent)
    }
    /// Its alpha, 64 × 64: enough to tell a cut-out picture from a photo and to find its edges.
    private static func alpha(_ cg: CGImage, _ side: Int = 64) -> [UInt8] {
        var a = [UInt8](repeating: 0, count: side * side)
        a.withUnsafeMutableBytes { b in
            guard let c = CGContext(data: b.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return }
            c.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return a
    }
    private static func isClear(_ cg: CGImage) -> Bool { let a = alpha(cg); return a.count { $0 < 128 } > a.count / 50 }
    /// Without empty edges.
    private static func trimmed(_ cg: CGImage) -> CGImage {
        let n = 256, a = alpha(cg, n)
        var x0 = n, x1 = -1, y0 = n, y1 = -1
        for y in 0..<n { for x in 0..<n where a[y * n + x] > 12 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= x0, x0 > 1 || y0 > 1 || x1 < n - 2 || y1 < n - 2 else { return cg }
        let kx = CGFloat(cg.width) / CGFloat(n), ky = CGFloat(cg.height) / CGFloat(n)
        return cg.cropping(to: CGRect(x: CGFloat(max(0, x0 - 1)) * kx, y: CGFloat(max(0, y0 - 1)) * ky, width: CGFloat(x1 - x0 + 3) * kx, height: CGFloat(y1 - y0 + 3) * ky).integral) ?? cg
    }

    // MARK: As a sticker: cut out with a white rim

    private static let lock = NSLock()
    private nonisolated(unsafe) static var drawn: [String: CGImage] = [:]
    /// A square, the same for a sticker's whole life. nil: a picture that is gone.
    static func picture(_ kind: String) -> CGImage? {
        if let hit = lock.withLock({ drawn[kind] }) { return hit }
        let side: CGFloat = 512, full = CGRect(x: 0, y: 0, width: side, height: side)
        guard let bare = CoverPictures.canvas(side, side), let shape = CoverPictures.canvas(side, side), let c = CoverPictures.canvas(side, side) else { return nil }
        bare.interpolationQuality = .high
        if let k = byID[kind] {
            let doc = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"512\" height=\"512\" viewBox=\"0 0 256 256\">" + k.parts.map { "<path fill-rule=\"evenodd\" fill=\"#\($0.c)\" d=\"\($0.d)\"/>" }.joined() + "</svg>"
            guard let i = NSImage(data: Data(doc.utf8))?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            bare.draw(i, in: full.insetBy(dx: side * 0.07, dy: side * 0.07))
        } else {
            guard isOwn(kind), let src = CGImageSourceCreateWithURL(file(kind) as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            let k = side * 0.86 / CGFloat(max(i.width, i.height)), r = CGRect(x: (side - CGFloat(i.width) * k) / 2, y: (side - CGFloat(i.height) * k) / 2, width: CGFloat(i.width) * k, height: CGFloat(i.height) * k)
            if !isClear(i) { let round = min(r.width, r.height) * 0.1; bare.addPath(CGPath(roundedRect: r, cornerWidth: round, cornerHeight: round, transform: nil)); bare.clip() }
            bare.draw(i, in: r)
        }
        guard let face = bare.makeImage() else { return nil }
        shape.draw(face, in: full); shape.setBlendMode(.sourceIn); shape.setFillColor(CGColor(gray: 1, alpha: 1)); shape.fill(full)
        guard let rim = shape.makeImage() else { return nil }
        for r in [26, 14] as [CGFloat] { for k in 0..<32 { let a = CGFloat(k) / 32 * 2 * .pi; c.draw(rim, in: full.offsetBy(dx: cos(a) * r, dy: sin(a) * r)) } }
        c.draw(face, in: full)
        guard let made = c.makeImage() else { return nil }
        lock.withLock { drawn[kind] = made }
        return made
    }
}
