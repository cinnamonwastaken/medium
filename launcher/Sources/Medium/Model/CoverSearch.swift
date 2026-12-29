import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A front for a game that has none, or a nicer one: Steam and Wikipedia are asked for its name, and only when somebody asks for it.
/// The same rules stand in windows/Medium/Core/CoverSearch.cs: change both together.
struct FoundCover: Identifiable, Equatable, Sendable {
    enum Source: String, Sendable { case steam = "Steam", wikipedia = "Wikipedia" }
    var title: String
    var source: Source
    var steamID: Int?
    var picture: URL?
    var id: String { "\(source.rawValue) \(steamID ?? 0) \(picture?.absoluteString ?? "")" }
}

enum CoverSearch {
    /// Wikipedia wants to know which program asks.
    static let agent = "Medium/1 (https://github.com/cinnamonwastaken/medium)"
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never
        c.httpAdditionalHeaders = ["User-Agent": agent]
        return URLSession(configuration: c)
    }()

    /// `answered`: at least one of the two could be reached.
    static func find(_ name: String) async -> (found: [FoundCover], answered: Bool) {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words(wanted).isEmpty else { return ([], true) }
        async let shop = SteamStoreSearch.find(wanted)
        async let wiki = articles(wanted)
        let (a, b) = await (shop, wiki)
        let steam = a.map { FoundCover(title: $0.entry.name, source: .steam, steamID: $0.entry.appID) }
        return (rank(steam + (b ?? []), for: wanted), !a.isEmpty || b != nil)
    }

    // MARK: Which ones fit

    static func words(_ s: String) -> Set<String> {
        Set(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !["the", "a", "of", "and", "video", "game"].contains($0) })
    }
    /// How much two names share: 1 is the same, 0 nothing.
    static func likeness(_ a: String, _ b: String) -> Double {
        let x = words(a), y = words(b)
        return x.isEmpty || y.isEmpty ? 0 : Double(x.intersection(y).count) / Double(x.union(y).count)
    }
    /// The closest names first; what shares next to nothing is left out.
    static func rank(_ all: [FoundCover], for name: String) -> [FoundCover] {
        var seen: Set<String> = []
        var near: [(at: Int, like: Double, one: FoundCover)] = []
        for (i, f) in all.enumerated() {
            let like = likeness(f.title, name)
            if like >= 0.25, seen.insert(f.id).inserted { near.append((i, like, f)) }
        }
        near.sort { $0.like == $1.like ? $0.at < $1.at : $0.like > $1.like }
        return near.prefix(12).map(\.one)
    }

    // MARK: Wikipedia

    private static func ask(_ query: [(String, String)]) async -> Data? {
        var c = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        c.queryItems = ([("action", "query"), ("format", "json"), ("formatversion", "2")] + query).map { URLQueryItem(name: $0.0, value: $0.1) }
        let q = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        c.percentEncodedQuery = q
        guard let u = c.url, let (data, r) = try? await session.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
    private static func articles(_ name: String) async -> [FoundCover]? {
        guard let data = await ask([("generator", "search"), ("gsrsearch", name + " video game"), ("gsrlimit", "8"), ("gsrnamespace", "0"), ("prop", "pageimages|description"),
                                    ("piprop", "thumbnail"), ("pithumbsize", "600"), ("pilicense", "any")]) else { return nil }
        let (found, bare) = parse(data)
        // Some articles name no picture of their own, but hold the game's logo.
        guard let bare = bare.first(where: { likeness($0, name) == 1 }), !found.contains(where: { likeness($0.title, name) == 1 }),
              let more = await ask([("titles", bare), ("generator", "images"), ("gimlimit", "50"), ("prop", "imageinfo"), ("iiprop", "url|size|mime"), ("iiurlwidth", "600")]) else { return found }
        return parseFiles(more, of: bare) + found
    }
    private static func pages(_ data: Data) -> [[String: Any]] {
        ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["query"] as? [String: Any])?["pages"] as? [[String: Any]] ?? []
    }
    static func plain(_ title: String) -> String { title.replacingOccurrences(of: #" \([^)]*\)$"#, with: "", options: .regularExpression) }
    /// Only Wikimedia's own servers, whatever the answer says.
    private static func address(_ s: Any?) -> URL? {
        guard let s = s as? String, let u = URL(string: s), u.scheme == "https", let h = u.host(), h == "wikimedia.org" || h.hasSuffix(".wikimedia.org") else { return nil }
        return u
    }
    /// Articles about games with a picture, and the names of those without one.
    static func parse(_ data: Data) -> (found: [FoundCover], bare: [String]) {
        var found: [FoundCover] = [], bare: [String] = []
        for p in pages(data).sorted(by: { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }) {
            guard let title = p["title"] as? String, let what = (p["description"] as? String)?.lowercased(), what.contains("game"),
                  !["character", "location", "list", "compan", "develop", "publisher", "museum", "board game", "tournament", "event", "soundtrack", "topics"].contains(where: { what.contains($0) && !what.contains("developed by") }),
                  !title.hasPrefix("List of") else { continue }
            let t = p["thumbnail"] as? [String: Any]
            if let u = address(t?["source"]), (t?["width"] as? Int ?? 0) >= 150 { found.append(FoundCover(title: plain(title), source: .wikipedia, picture: u)) } else { bare.append(title) }
        }
        return (found, bare)
    }
    /// Files of one article: the game's own cover or logo, not the ones of Wikipedia's sister projects.
    static func parseFiles(_ data: Data, of title: String) -> [FoundCover] {
        let key = words(plain(title)).max { $0.count < $1.count } ?? title.lowercased()
        return Array(pages(data).compactMap { p -> FoundCover? in
            guard let file = (p["title"] as? String)?.lowercased(), file.contains(key), ["cover", "logo", "box", "key art", "poster"].contains(where: file.contains),
                  let i = (p["imageinfo"] as? [[String: Any]])?.first, (i["mime"] as? String)?.hasPrefix("image/") == true, let u = address(i["thumburl"]) else { return nil }
            return FoundCover(title: plain(title), source: .wikipedia, picture: u)
        }.prefix(3))
    }

    // MARK: The picture

    /// Upright as a front has to be. What is wide, or a logo, gets a background of its own colour.
    static func picture(_ f: FoundCover) async -> CGImage? {
        var places = f.picture.map { [$0] } ?? []
        if let id = f.steamID { let a = await SteamArt.shared.assets(for: id); places = a.portrait + a.header }
        for u in places {
            guard let (data, r) = try? await session.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200, data.count < 30_000_000,
                  let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1200] as CFDictionary) else { continue }
            return upright(cg)
        }
        return nil
    }
    static func upright(_ art: CGImage) -> CGImage? {
        let w = Double(art.width), h = Double(art.height)
        guard w > 0, h > 0 else { return nil }
        let look = look(art)
        if h / w >= 1.2, !look.clear { return art }
        let W = 600.0, H = 900.0, space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        // A dark logo stands on a light ground, a light one on a dark ground.
        func shade(_ k: Double) -> CGColor {
            let m = look.clear && look.light < 0.3 ? look.color.map { 1 - (1 - $0) * k * 0.55 } : look.color.map { $0 * k + 0.03 }
            return CGColor(colorSpace: space, components: m.map { CGFloat(min(max($0, 0), 1)) } + [1])!
        }
        c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [shade(0.55), shade(0.2)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: H), end: .zero, options: [])
        let wide = W * (look.clear ? 0.8 : 1), k = min(wide / w, H * 0.8 / h)
        c.draw(art, in: CGRect(x: (W - w * k) / 2, y: (H - h * k) / 2, width: w * k, height: h * k))
        return c.makeImage()
    }
    /// Its main colour, how light it is, and whether one can look through it.
    static func look(_ art: CGImage) -> (color: [Double], light: Double, clear: Bool) {
        let n = 32
        var px = [UInt8](repeating: 0, count: n * n * 4)
        px.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(art, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var sum = [0.0, 0, 0], weight = 0.0, light = 0.0, seen = 0.0, holes = 0
        for i in 0..<n * n {
            let a = Double(px[i * 4 + 3]) / 255
            if a < 0.5 { holes += 1; continue }
            let rgb = (0..<3).map { Double(px[i * 4 + $0]) / 255 / a }, v = 0.05 + rgb.max()! - rgb.min()!   // colourful parts count more
            for k in 0..<3 { sum[k] += rgb[k] * v }
            weight += v; light += rgb[0] * 0.21 + rgb[1] * 0.72 + rgb[2] * 0.07; seen += 1
        }
        guard seen > 0 else { return ([0.4, 0.38, 0.55], 0.5, true) }
        return (sum.map { $0 / weight }, light / seen, holes > n * n / 12)
    }

    /// Medium's own copy of it.
    static func keep(_ picture: CGImage) throws -> String {
        let f = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        guard let d = CGImageDestinationCreateWithURL(f as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(d, picture, nil)
        guard CGImageDestinationFinalize(d) else { throw CocoaError(.fileWriteUnknown) }
        defer { try? FileManager.default.removeItem(at: f) }
        return try CoverStore.add(f)
    }
}
