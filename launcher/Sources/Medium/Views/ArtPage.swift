import AppKit
import CoreImage
import ImageIO
import SwiftUI

/// A decoded picture crossing from a background task to the main thread (CGImage is immutable).
struct DecodedImage: @unchecked Sendable { let cg: CGImage }

/// Steam key art, decoded off the main thread at the size it is shown and kept in memory by URL and
/// size; the files sit in `SteamWebAPI.session`'s disk cache. Also keeps each picture's colour and a
/// tiny pre-blurred copy for backdrops, so neither is computed again while drawing.
@MainActor
final class ArtworkCache {
    static let shared = ArtworkCache()

    /// Longest side in pixels, with room for a 2× display.
    enum Size: Int { case row = 220, poster = 560, cover = 900, logo = 1000, hero = 2600 }

    /// What a page needs around a picture.
    struct Look { var backdrop: NSImage?; var tint: Color? }

    private let images = NSCache<NSString, NSImage>()
    /// The large key art, about 5 to 9 MB each: only the last few pages'.
    private let large = NSCache<NSString, NSImage>()
    private func shelf(_ s: Size) -> NSCache<NSString, NSImage> { s == .hero ? large : images }
    private let looks = NSCache<NSURL, Box>()
    private struct Load { let id = UUID(); let task: Task<DecodedImage?, Never>; var waiters = 0 }
    private var loading: [String: Load] = [:]
    private var missing: Set<URL> = []
    private struct Shown: Hashable { var source: ArtSource; var size: Size }
    private var shown: [Shown: (url: URL, wide: Bool)] = [:]
    private final class Box { let look: Look; init(_ l: Look) { look = l } }

    private init() {
        // Bytes of decoded pixels. What is on screen stays with its view anyway; this is for the way back.
        images.totalCostLimit = 48 << 20
        large.countLimit = 3
        looks.countLimit = 400
    }

    /// `keep`: false for a picture that is only the source of another one.
    func image(_ url: URL, _ size: Size, keep: Bool = true) async -> NSImage? {
        let key = "\(size.rawValue) \(url.absoluteString)"
        if let img = shelf(size).object(forKey: key as NSString) { return img }
        if missing.contains(url) { return nil }
        // Two views asking for the same picture share one download and one decode.
        let load = loading[key] ?? Load(task: Task.detached(priority: .userInitiated) { () -> DecodedImage? in
            if url.isFileURL { return (try? Data(contentsOf: url)).flatMap { Self.decode($0, maxPixels: size.rawValue) } }   // own cover
            guard let (data, resp) = try? await SteamWebAPI.session.data(from: url) else { return nil }
            if Task.isCancelled { return nil }
            // Only a clear "not there" counts for good; a busy server may have it next time.
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let img = status == 200 ? Self.decode(data, maxPixels: size.rawValue) : nil
            guard let img else {
                guard [200, 403, 404, 410].contains(status) else { return nil }
                await MainActor.run { _ = ArtworkCache.shared.missing.insert(url) }
                return nil
            }
            return img
        })
        loading[key, default: load].waiters += 1
        let decoded = await withTaskCancellationHandler { await load.task.value } onCancel: {
            Task { @MainActor in self.leave(key, load.id) }
        }
        if loading[key]?.id == load.id { loading[key] = nil }
        guard let cg = decoded?.cg else { return nil }
        if let img = shelf(size).object(forKey: key as NSString) { return img }
        let img = SharedPixels.image(cg)
        if keep { shelf(size).setObject(img, forKey: key as NSString, cost: cg.bytesPerRow * cg.height) }
        return img
    }

    /// A view went away: stop its download when nobody else waits for it.
    private func leave(_ key: String, _ id: UUID) {
        guard loading[key]?.id == id else { return }
        loading[key]!.waiters -= 1
        if loading[key]!.waiters <= 0 { loading[key]!.task.cancel(); loading[key] = nil }
    }

    /// The picture a game last showed at this size, without any await: a view that comes back draws it in its first frame.
    func instant(_ source: ArtSource, _ size: Size) -> (url: URL, image: NSImage, wide: Bool)? {
        guard let s = shown[Shown(source: source, size: size)],
              let img = shelf(size).object(forKey: "\(size.rawValue) \(s.url.absoluteString)" as NSString) else { return nil }
        return (s.url, img, s.wide)
    }

    func remember(_ url: URL, wide: Bool = false, for source: ArtSource, _ size: Size) {
        shown[Shown(source: source, size: size)] = (url, wide)
    }

    /// Already in memory? Lets a row or card draw its picture in the first frame.
    func cached(_ urls: [URL], _ size: Size) -> NSImage? {
        // Only the first choice that exists: a later one may be in memory while the right one loads.
        for url in urls {
            if let hit = shelf(size).object(forKey: "\(size.rawValue) \(url.absoluteString)" as NSString) { return hit }
            if !missing.contains(url) { return nil }
        }
        return nil
    }

    /// The first URL that loads, e.g. the wide library art, then the store header.
    func first(of urls: [URL], _ size: Size, keep: Bool = true) async -> (url: URL, image: NSImage)? {
        for url in urls {
            if Task.isCancelled { return nil }
            if let img = await image(url, size, keep: keep) { return (url, img) }
        }
        return nil
    }

    func look(for url: URL, from image: NSImage) async -> Look {
        if let hit = looks.object(forKey: url as NSURL) { return hit.look }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return Look() }
        let source = DecodedImage(cg: cg)
        let (small, tint) = await Task.detached(priority: .userInitiated) {
            (Self.blurred(source.cg).map(DecodedImage.init), ArtPalette.tint(of: source.cg))
        }.value
        let look = Look(backdrop: small.map { NSImage(cgImage: $0.cg, size: .zero) }, tint: tint)
        looks.setObject(Box(look), forKey: url as NSURL)
        return look
    }

    /// Out of sight for a while, Medium makes room as well. What the window shows stays with it.
    func restWhenAway() {
        for n in [NSWindow.didMiniaturizeNotification, NSApplication.didHideNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(20))
                    if NSApp.isHidden || !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { Self.shared.makeRoom() }
                }
            }
        }
    }
    /// A game needs the memory more: pictures nobody shows go, and come back from the disk when they are needed.
    func makeRoom() { images.removeAllObjects(); large.removeAllObjects(); CoverPictures.shared.makeRoom(); DiscPrints.shared.makeRoom() }

    /// Drops decoded pictures and the downloaded files (Settings → Storage).
    func clear() {
        CoverPictures.shared.clear()
        images.removeAllObjects(); large.removeAllObjects(); looks.removeAllObjects(); missing = []; shown = [:]
        SteamWebAPI.session.configuration.urlCache?.removeAllCachedResponses()
    }

    /// Steam's logos float in empty space; without it they line up with the words around them.
    private nonisolated static func withoutMargin(_ cg: CGImage) -> CGImage {
        let w = cg.width, h = cg.height
        var alpha = [UInt8](repeating: 0, count: w * h)
        let drawn = alpha.withUnsafeMutableBytes { p in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return cg }
        var left = w, right = -1, top = h, bottom = -1
        for y in 0..<h { for x in 0..<w where alpha[y * w + x] > 90 {   // a soft glow counts as empty
            left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
        } }
        guard right > left, bottom > top else { return cg }
        // Some room for the glow above, below and on the right; the left edge is what lines up.
        let room = max(w, h) / 50
        let x = max(left - 2, 0), y = max(top - room, 0)
        return cg.cropping(to: CGRect(x: x, y: y, width: min(right + room, w - 1) - x + 1, height: min(bottom + room, h - 1) - y + 1)) ?? cg
    }

    private nonisolated static func decode(_ data: Data, maxPixels: Int) -> DecodedImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxPixels]
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              var cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
        if maxPixels == Size.logo.rawValue { cg = withoutMargin(cg) }
        if cg.width * cg.height > 20_000 { cg = SharedPixels.moved(cg) }   // tiny ones are not worth a piece of shared memory each
        return DecodedImage(cg: cg)
    }

    private nonisolated static let context = CIContext(options: [.cacheIntermediates: false])

    private nonisolated static func blurred(_ cg: CGImage) -> CGImage? {
        let source = CIImage(cgImage: cg)
        let scale = 120 / source.extent.width
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let out = small.clampedToExtent().applyingGaussianBlur(sigma: 5).cropped(to: small.extent)
        return context.createCGImage(out, from: small.extent.integral).map(calmed)
    }

    /// White art would leave a light grey page under white words: light spots get darker, colours stay what they are.
    private nonisolated static func calmed(_ cg: CGImage) -> CGImage {
        let w = cg.width, h = cg.height
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = c.data else { return cg }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let light = (0.2126 * Double(p[i]) + 0.7152 * Double(p[i + 1]) + 0.0722 * Double(p[i + 2])) / 255
            guard light > 0.4 else { continue }
            let factor = (0.4 + (light - 0.4) * 0.25) / light
            for k in 0..<3 { p[i + k] = UInt8(Double(p[i + k]) * factor) }
        }
        return c.makeImage() ?? cg
    }
}

/// Steam art at a fixed size: from memory in the first frame when it is there, else faded in.
struct SteamArtImage: View {
    var source: ArtSource
    var size: ArtworkCache.Size = .row
    /// The frame has the shape of Steam's small 231 × 87 picture, not of the 460 × 215 one.
    var small = false
    @State private var image: NSImage?
    @State private var shownFor: ArtSource?

    var body: some View {
        let picture = (shownFor == source ? image : nil) ?? ArtworkCache.shared.instant(source, size)?.image   // never the last game's
        // The picture sits in an overlay, so its own size never widens the row.
        Rectangle().fill(.quaternary)
            .overlay {
                if let picture { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false).transition(.opacity) }
            }
            .clipped()
            .task(id: source) {
                let cache = ArtworkCache.shared
                if let hit = cache.instant(source, size) { image = hit.image; shownFor = source; return }
                if shownFor != source { image = nil }
                let art = await SteamArt.assets(source)
                guard let found = await cache.first(of: small ? art.capsule + art.header : (source.cover.map { [$0] } ?? []) + art.header + art.capsule, size), !Task.isCancelled else { return }
                cache.remember(found.url, for: source, size); shownFor = source
                withAnimation(.smooth(duration: 0.2)) { image = found.image }
            }
    }
}

/// What a view shows art for; a new cover loads like a new game.
struct ArtSource: Hashable {
    var appID: Int?
    var cover: URL?
    /// Art of stores other than Steam.
    var poster: URL?
    var hero: URL?

    var isEmpty: Bool { appID == nil && cover == nil && poster == nil && hero == nil }
}

extension SteamArt {
    /// Steam's art for a game with the user's own cover, if any, first everywhere. The logo stays
    /// away then: it belongs to Steam's picture.
    static func assets(_ source: ArtSource) async -> Assets {
        var art = if let id = source.appID { await shared.assets(for: id) } else { Assets() }
        if let p = source.poster { art.portrait.append(p); art.capsule.append(p) }
        if let h = source.hero { art.hero.append(h); art.header.append(h) }
        if let cover = source.cover {
            art.hero.insert(cover, at: 0); art.portrait.insert(cover, at: 0); art.capsule.insert(cover, at: 0)
            art.logo = []
        }
        return art
    }
}

/// The colour of a game's key art: the most vivid hue that covers a good part of the picture,
/// brought to a brightness that carries white text. nil for grey or very dark art.
enum ArtPalette {
    static func tint(of cg: CGImage) -> Color? {
        let w = 32, h = 16
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Weight each pixel by how vivid it is; collect weights per hue bin (12 bins).
        var bins = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        var total = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            let mx = max(r, g, b), mn = min(r, g, b)
            guard mx > 0.2 else { continue }
            let sat = (mx - mn) / mx
            let weight = sat * sat * mx
            guard weight > 0.02 else { continue }
            var hue: Double
            if mx == mn { hue = 0 }
            else if mx == r { hue = (g - b) / (mx - mn) }
            else if mx == g { hue = 2 + (b - r) / (mx - mn) }
            else { hue = 4 + (r - g) / (mx - mn) }
            hue = (hue < 0 ? hue + 6 : hue) / 6
            let bin = min(Int(hue * 12), 11)
            bins[bin].weight += weight; bins[bin].r += r * weight; bins[bin].g += g * weight; bins[bin].b += b * weight
            total += weight
        }
        guard total > 4, let best = bins.max(by: { $0.weight < $1.weight }), best.weight > 0 else { return nil }
        let c = NSColor(srgbRed: best.r / best.weight, green: best.g / best.weight, blue: best.b / best.weight, alpha: 1)
        // Even out: vivid enough to read as colour, dark enough for white text on it. Yellow and
        // green look brighter than blue at the same value, so luminance decides (0.2: contrast 4.2).
        let hsb = c.usingColorSpace(.sRGB) ?? c
        let saturation = min(max(hsb.saturationComponent, 0.5), 0.85)
        var brightness = min(max(hsb.brightnessComponent, 0.55), 0.68)
        while brightness > 0.35, luminance(NSColor(hue: hsb.hueComponent, saturation: saturation, brightness: brightness, alpha: 1)) > 0.2 { brightness -= 0.02 }
        return Color(hue: hsb.hueComponent, saturation: saturation, brightness: brightness)
    }

    private static func luminance(_ color: NSColor) -> Double {
        guard let c = color.usingColorSpace(.sRGB) else { return 0 }
        let linear = { (v: CGFloat) in v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }
}

extension EnvironmentValues {
    /// The colour of the game page being shown (ArtPalette); nil = the system accent colour.
    @Entry var artTint: Color? = nil
}

/// The blurred art behind the whole window. Whatever page is open puts its game's art here; the
/// old picture stays until the new one is there.
@MainActor @Observable
final class WindowBackdrop {
    private(set) var image: NSImage?
    private(set) var tint: Color?
    /// The wide picture of the game in the middle of the start page, shown behind the covers.
    private(set) var scene: NSImage?
    func setScene(_ image: NSImage?) { if image !== scene { scene = image } }
    /// A page has set its own art.
    @ObservationIgnored var claimed = false

    /// nil = no art: a glow in the accent colour.
    func show(_ image: NSImage?, tint: Color? = nil) {
        guard image !== self.image || tint != self.tint else { return }
        withAnimation(.smooth(duration: 0.7)) { self.image = image; self.tint = tint }
    }
}

struct WindowBackdropView: View {
    /// Read here, not by the window: new art must not evaluate every page again.
    var backdrop: WindowBackdrop
    var onHome = false
    @MotionAllowed private var motion: Bool
    @AppStorage(Preferences.Key.backdropStyle) private var style = BackdropStyle.picture
    @AppStorage(Preferences.Key.backdropMoves) private var moves = true
    @AppStorage(Preferences.Key.backdropLight) private var light = BackdropLight.normal
    @AppStorage(Preferences.Key.accent) private var accent = Accent.game
    @Environment(\.moreContrast) private var moreContrast

    var body: some View {
        let motion = motion && moves, tint = accent.color ?? backdrop.tint ?? .indigo
        ZStack {
            switch style {
            case .picture, .blurred:
                let image = backdrop.image
                tint.mix(with: .black, by: 0.78)
                DriftingImage(image: image, moving: motion && image != nil)
                HomeScene(image: onHome && style == .picture ? backdrop.scene : nil, tint: backdrop.tint, moving: motion && onHome)
            case .colors: ColorFlow(tint: NSColor(tint), moving: motion)
            case .own:
                Color.black
                OwnBackdrop(isSoft: !onHome)
                Color.black.opacity(onHome ? 0.12 : 0.3)
            case .black: Color.black
            }
            LinearGradient(colors: [.black.opacity(onHome ? 0.16 : 0.32), .black.opacity(onHome ? 0.5 : 0.6)], startPoint: .top, endPoint: .bottom).opacity(light == .bright ? 0.6 : 1)
            // Behind the bar and the greeting: words stay readable on bright art too.
            LinearGradient(stops: [.init(color: .black.opacity(0.72), location: 0), .init(color: .black.opacity(0.5), location: 0.35), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 210).frame(maxHeight: .infinity, alignment: .top)
                .opacity(onHome && style == .picture ? 1 : 0)
            if light == .dark { Color.black.opacity(0.4) }
            if moreContrast { Color.black.opacity(0.5) }
        }
        .animation(.smooth(duration: 0.5), value: style).animation(.smooth(duration: 0.5), value: light)
        .accessibilityHidden(true)
    }
}

/// The user's own picture. Read once, when it is first shown or changed.
private struct OwnBackdrop: View {
    @AppStorage(Preferences.Key.backdropOwn) private var file = ""
    /// Behind pages full of words only its colours.
    var isSoft: Bool
    @State private var image: NSImage?
    @State private var soft: NSImage?

    var body: some View {
        Color.clear
            .overlay { if let image { Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill).allowsHitTesting(false) } }
            .overlay { if let soft { Image(nsImage: soft).resizable().interpolation(.high).aspectRatio(contentMode: .fill).opacity(isSoft ? 1 : 0).allowsHitTesting(false) } }
            .animation(.smooth(duration: 0.35), value: isSoft)
            .clipped()
            .task(id: file) {
                let url = CoverStore.url(file), named = !file.isEmpty
                let two = await Task.detached { () -> (DecodedImage, DecodedImage?)? in
                    guard named, let s = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
                    // So small that it is all soft when it fills the window: nothing has to be blurred while it shows.
                    let small = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 14] as CFDictionary)
                    return (DecodedImage(cg: cg), small.map(DecodedImage.init))
                }.value
                func shown(_ cg: CGImage) -> NSImage { NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }
                withAnimation(.smooth(duration: 0.4)) { image = two.map { shown($0.0.cg) }; soft = two?.1.map { shown($0.cg) } }
            }
    }
}

/// The last measured sizes, so a page that opens is laid out right in its first frame.
@MainActor enum PageSize {
    static var height: CGFloat = 760
    static var width: CGFloat = 1100
}

/// The page of one game, built like the start page: the game's case with its disc on the left, beside
/// it the logo or name, one line of facts and the actions. The key art lies behind the top and
/// dissolves into the window's blurred art.
struct ArtPage<Actions: View, Content: View>: View {
    var art: ArtSource
    var title: String
    /// One line under the name, e.g. "12 Std. Spielzeit · Gespielt gestern".
    var facts: String = ""
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    @Environment(WindowBackdrop.self) private var windowBackdrop
    @State private var keyArt = KeyArt()
    @State private var logo: NSImage?
    @State private var loaded = false
    @State private var tint: Color?
    @State private var page = CGSize(width: PageSize.width, height: PageSize.height)
    @State private var scroll = ScrollSpot()
    /// How many parts below the header are there. The first comes once the case has come in: both at once made it stutter.
    @State private var built = 0
    @Environment(\.isRehearsal) private var isRehearsal

    private var column: CGFloat { min(page.width - 80, 1000) }
    private var narrow: Bool { column < 640 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                header
                    .padding(.bottom, 46)   // the case's reflection ends here
                if built > 0 || isRehearsal {
                    // One part after the other: all in one frame held the page up.
                    Group(subviews: content()) { parts in
                        ForEach(parts.prefix(isRehearsal ? .max : built)) { $0.transition(.opacity) }
                    }
                }
            }
            .font(.ui(14))
            .environment(\.artTint, tint)
            .frame(maxWidth: 1000, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.top, min(max(page.height * 0.06, 28), 90))
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .keyScrolls()
        .scrollEdgeEffectHidden(true, for: .top)   // softEdges already dissolves the top
        .onScrollGeometryChange(for: CGFloat.self) {
            min(max($0.contentOffset.y + $0.contentInsets.top, -300), 1200)   // further down the art is out of sight
        } action: { _, y in scroll.y = y }
        .softEdges(top: 64, bottom: 28)
        .background(alignment: .top) {
            KeyArtView(art: keyArt, height: min(max(page.width * 0.42, 440), max(page.height * 0.8, 440)), scroll: scroll)
                .ignoresSafeArea()
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { page = $0; PageSize.width = $0.width }
        .environment(\.colorScheme, .dark)
        .task(id: art) { if !isRehearsal { await load() } }
        .task {
            guard !isRehearsal else { return }
            try? await Task.sleep(for: .milliseconds(480))
            for n in 1...10 {
                withAnimation(.smooth(duration: 0.3)) { built = n }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            built = .max
        }
    }

    private var header: some View {
        let height = narrow ? 220 : min(max(page.height * 0.42, 250), 400)
        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 30)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 40))
        return layout {
            if isRehearsal { Color.clear.frame(width: height * 2 / 3, height: height) } else { GameCase(art: art, name: title, height: height) }
            VStack(alignment: .leading, spacing: 12) {
                titleMark
                if !facts.isEmpty { Text(facts).foregroundStyle(.white.opacity(0.78)).lineLimit(1) }
                ButtonRows(spacing: 14) { actions() }.padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .arrive(1)
        }
    }

    @ViewBuilder private var titleMark: some View {
        if let logo {
            Image(nsImage: logo)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 420, maxHeight: 140, alignment: .bottomLeading)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
                .transition(.opacity)
        } else if art.isEmpty || loaded {
            Text(title)
                .font(.ui(40, .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .transition(.opacity)
        }
    }

    private func load() async {
        let source = art
        windowBackdrop.claimed = true
        keyArt = KeyArt(); logo = nil; loaded = false; tint = nil
        guard !source.isEmpty else { windowBackdrop.show(nil); return }
        let art = await SteamArt.assets(source)
        let cache = ArtworkCache.shared
        // Title art loads alongside the picture, not after it.
        let logoTask = Task { _ = await cache.first(of: art.logo, .logo) }
        if let found = await cache.first(of: art.hero + art.header + art.portrait, .hero) {
            let look = await cache.look(for: found.url, from: found.image)
            guard !Task.isCancelled else { return }
            // A cover or a small shop picture blown up to the window's width would look poor: only its blurred copy then.
            let size = found.image.size, wide = size.width >= 1000 && size.width > size.height * 1.5
            withAnimation(.smooth(duration: 0.45)) { keyArt = KeyArt(sharp: wide ? found.image : nil, soft: look.backdrop); tint = look.tint }
            windowBackdrop.show(look.backdrop, tint: look.tint)
        } else {
            guard !Task.isCancelled else { return }
            windowBackdrop.show(nil)
        }
        await logoTask.value
        guard !Task.isCancelled else { return }
        withAnimation(.smooth(duration: 0.35)) { logo = cache.cached(art.logo, .logo); loaded = true }
    }
}

/// How far a page is scrolled. An object of its own, so that only the key art follows it.
@MainActor @Observable
private final class ScrollSpot { var y: CGFloat = 0 }

/// The wide picture behind a game page: sharp where there is a good one, else only blurred.
fileprivate struct KeyArt: Equatable {
    var sharp: NSImage?
    var soft: NSImage?
    var isEmpty: Bool { sharp == nil && soft == nil }
}

/// The key art moves with the page; pulled down, it grows instead of leaving a gap. Layers of their own: as one SwiftUI
/// texture (`drawingGroup`) it was drawn anew for each step of its fade, and the page waited up to 90 ms for the graphics chip.
private struct KeyArtView: View {
    var art: KeyArt
    var height: CGFloat
    var scroll: ScrollSpot

    var body: some View {
        Stage(art: art, y: scroll.y)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private struct Stage: NSViewRepresentable {
        var art: KeyArt
        var y: CGFloat
        func makeNSView(context: Context) -> StageView { StageView() }
        func updateNSView(_ v: StageView, context: Context) { v.show(art); v.scroll(to: y) }
    }

    fileprivate final class StageView: NSView {
        private let all = CALayer(), soft = CALayer(), sharp = CALayer(), shade = CAGradientLayer()
        private let end = CAGradientLayer(), sharpEnd = CAGradientLayer()
        private var art = KeyArt(), y: CGFloat = 0

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            all.opacity = 0
            all.anchorPoint = CGPoint(x: 0.5, y: 1)
            for l in [soft, sharp] {
                l.contentsGravity = .resizeAspectFill; l.masksToBounds = true; l.minificationFilter = .trilinear
                all.addSublayer(l)
            }
            // Quiet enough for white text and the bar on top.
            shade.colors = [0.4, 0.18, 0.5, 0.5].map { NSColor.black.withAlphaComponent($0).cgColor }
            shade.locations = [0, 0.2, 0.6, 1]
            all.addSublayer(shade)
            Self.ease(end, from: 0.4, to: 1); Self.ease(sharpEnd, from: 0.15, to: 0.8)
            for g in [shade, end, sharpEnd] { g.startPoint = CGPoint(x: 0.5, y: 1); g.endPoint = CGPoint(x: 0.5, y: 0) }
            all.mask = end; sharp.mask = sharpEnd
            layer?.addSublayer(all)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// Opaque at the top, eased to clear: an even ramp would show where it starts and ends.
        private static func ease(_ g: CAGradientLayer, from start: Double, to end: Double) {
            let steps = (0...10).map { Double($0) / 10 }
            g.colors = steps.map { NSColor.black.withAlphaComponent(1 - $0 * $0 * (3 - 2 * $0)).cgColor }
            g.locations = steps.map { NSNumber(value: start + (end - start) * $0) }
        }

        override func layout() {
            super.layout()
            still {
                all.bounds = CGRect(origin: .zero, size: bounds.size)
                for l in [soft, sharp, shade, end, sharpEnd] { l.frame = all.bounds }
                place()
            }
        }

        private func still(_ change: () -> Void) {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            change()
            CATransaction.commit()
        }

        private func place() {
            let s = 1 + max(-y, 0) / max(bounds.height, 1)
            all.position = CGPoint(x: bounds.midX, y: bounds.maxY + max(y, 0))
            all.transform = CATransform3DMakeScale(s, s, 1)
        }

        func scroll(to new: CGFloat) {
            guard new != y else { return }
            y = new
            still { place() }
        }

        func show(_ new: KeyArt) {
            guard new != art else { return }
            art = new
            if !new.isEmpty {
                still {
                    soft.contents = SharedPixels.contents(new.soft)
                    sharp.contents = SharedPixels.contents(new.sharp)
                }
            }
            // Only fades: a picture that also moved looked like a jerk of the whole background.
            CATransaction.begin(); CATransaction.setAnimationDuration(0.45)
            all.opacity = new.isEmpty ? 0 : 1
            CATransaction.commit()
        }
    }
}

/// A game's case as it stands in the Cover Flow, from the same finished pictures, with its disc looking out.
/// Opened from the covers, it is the very case that stood there and travels to its place, disc included;
/// from anywhere else it comes up in place and the disc rolls out.
private struct GameCase: View {
    var art: ArtSource
    var name: String
    var height: CGFloat
    @State private var picture: CGImage?
    @State private var print: CGImage?
    /// What `print` was made for.
    @State private var worn: DiscStyle?
    @State private var wornColor: UInt32?
    @State private var here = false
    @State private var start: DiscHandover.Disc?
    @State private var spot = CaseSpot()
    @Environment(\.lessMotion) private var reduceMotion

    private var design: CaseDesign { Designs.shared.of(CatalogEntry(art: art, name: name)) }
    private var pixels: Int { min(Int((height / 120).rounded(.up)) * 120, 480) }
    private var width: CGFloat { height * 2 / 3 }
    private var hasDisc: Bool { design.style.hasDisc && Designs.shared.shelf.showsDisc }

    var body: some View {
        let from = here ? nil : start?.frame, still = here || reduceMotion || start != nil
        CaseFace(image: picture ?? known, height: height)
            .background { if let print { disc(print).transition(.identity) } }
            .lifts(art)
            .visualEffect { c, p in
                let f = p.frame(in: .global)
                return c.scaleEffect(from.map { $0.width / max(f.width, 1) } ?? 1)
                    .offset(x: from.map { $0.midX - f.midX } ?? 0, y: from.map { $0.midY - f.midY } ?? 0)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spot.frame = $0; offer() }
            .onDisappear { DiscHandover.withdraw(art) }
            .padding(.trailing, hasDisc ? width * 0.36 : 0)   // the disc's room, also before it is there; a game without art has one too
            .scaleEffect(still ? 1 : 0.94)
            .opacity(spot.gone ? 0 : here || start != nil ? 1 : 0)
            .zIndex(1)   // over the name on its way
            .onAppear {
                start = DiscHandover.fromCovers(art)
                if let p = start?.print { print = p; worn = design.disc; wornColor = design.color; offer() }
                // The first frame shows it where the covers had it.
                Task { withAnimation(.smooth(duration: start == nil ? 0.45 : 0.62)) { here = true } }
            }
            .task(id: "\(art) \(design.code) \(Designs.shared.shelf.showsDisc)") { await load() }
            .accessibilityHidden(true)   // the name stands next to it
    }

    /// For the way back: the covers take the case over where it stands now.
    private func offer() {
        guard !art.isEmpty, spot.frame.width > 0 else { return }
        DiscHandover.offer(.init(art: art, print: print, frame: spot.frame, phase: start?.phase ?? 0)) { [spot] gone in
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { spot.gone = gone }
        }
    }

    /// What the Cover Flow already drew, for the first frame.
    private var known: CGImage? {
        let entry = CatalogEntry(art: art, name: name), pictures = CoverPictures.shared
        for h in [pixels, 480, 360, 240] { if let hit = pictures[CoverPictures.key(entry, h)] { return hit } }
        return pictures.preview(entry) ?? pictures.empty
    }

    private func disc(_ print: CGImage) -> some View {
        CaseDisc(print: print, way: width * DiscHandover.pageSlide, rolls: start?.print == nil && !reduceMotion, phase: start?.phase ?? 0, style: design.disc)
            .frame(width: width * 0.94, height: width * 0.94)
    }

    private func load() async {
        let entry = CatalogEntry(art: art, name: name), start = ContinuousClock.now
        await CoverPictures.shared.load(entry, pixels)
        guard !Task.isCancelled else { return }
        picture = CoverPictures.shared[CoverPictures.key(entry, pixels)]
        guard hasDisc else { print = nil; offer(); return }
        if let print, worn == design.disc, wornColor == design.color { _ = print; return }
        // The same picture the Cover Flow prints on its disc.
        guard let printed = await DiscPrints.shared.print(entry), !Task.isCancelled else { return }
        do { try await Task.sleep(until: start + .milliseconds(560)) } catch { return }   // the case arrives first
        print = printed; worn = design.disc; wornColor = design.color
        offer()
    }
}

@MainActor @Observable private final class CaseSpot { @ObservationIgnored var frame = CGRect.zero; var gone = false }

/// The finished picture of a case; shadow and reflection stick out of its frame.
struct CaseFace: View {
    var image: CGImage?
    var height: CGFloat
    var reflects = true

    var body: some View {
        let sheet = CoverPictures.size, m = CoverPictures.margin, w = height * 2 / 3
        Color.clear
            .frame(width: w, height: height)
            .overlay(alignment: .topLeading) {
                if let image {
                    let whole = Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    let strength = Designs.shared.shelf.floor.strength
                    whole.frame(width: height * sheet.width, height: height * sheet.height)
                        .frame(width: height * sheet.width, height: height * (1 + 2 * m), alignment: .top).clipped()
                        .overlay(alignment: .bottomLeading) {
                            if strength > 0, reflects {   // lies apart in the picture, belongs right under the case
                                whole.frame(width: height * sheet.width, height: height * sheet.height)
                                    .frame(width: height * sheet.width, height: height * CoverPictures.reflection, alignment: .bottom).clipped()
                                    .offset(y: height * (CoverPictures.reflection + CoverPictures.gap - m)).opacity(strength)
                            }
                        }
                        .offset(x: -height * m, y: -height * m)
                }
            }
    }
}

/// The disc looking out of its case. Core Animation runs its moves in the window server, so they stay
/// even while the page around it is still being built.
struct CaseDisc: NSViewRepresentable {
    var print: CGImage
    var way: CGFloat
    /// Rolls out of the case when it first shows.
    var rolls: Bool
    var phase: CFTimeInterval = 0
    /// Turns true: back into the case.
    var isIn = false
    var style = DiscStyle.printed

    func makeNSView(context: Context) -> Stage { Stage() }
    func updateNSView(_ v: Stage, context: Context) { v.show(print, style, way: way, rolls: rolls, phase: phase); v.close(isIn) }

    final class Stage: NSView {
        private let disc = DiscLayer()
        private var way: CGFloat = 0
        private var shown = false, isIn = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = false
            layer?.addSublayer(disc)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ print: CGImage, _ style: DiscStyle, way: CGFloat, rolls: Bool, phase: CFTimeInterval) {
            disc.show(print, style)
            self.way = way
            needsLayout = true
            guard !shown else { return }
            shown = true
            disc.phase = phase
            if rolls { move(from: -way, turn: 140, to: 0, 0, 0.9, CAMediaTimingFunction(controlPoints: 0.22, 0.9, 0.3, 1)) }
        }

        func close(_ on: Bool) {
            guard on, !isIn else { return }
            isIn = true
            move(from: 0, turn: 0, to: -way, -140, 0.5, CAMediaTimingFunction(controlPoints: 0.5, 0, 0.3, 1))
        }

        private func move(from: CGFloat, turn: CGFloat, to: CGFloat, _ toTurn: CGFloat, _ time: CFTimeInterval, _ curve: CAMediaTimingFunction) {
            let slide = CABasicAnimation(keyPath: "transform.translation.x"), spin = CABasicAnimation(keyPath: "transform.rotation.z")
            slide.fromValue = from; slide.toValue = to
            spin.fromValue = turn * .pi / 180; spin.toValue = toTurn * .pi / 180
            let both = CAAnimationGroup()
            both.animations = [slide, spin]; both.duration = time; both.timingFunction = curve
            both.fillMode = .forwards; both.isRemovedOnCompletion = to == 0
            disc.add(both, forKey: "move")
        }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            disc.setSize(bounds.width)
            disc.position = CGPoint(x: bounds.midX + way, y: bounds.midY)
            CATransaction.commit()
        }
    }
}

private extension CatalogEntry {
    /// For a page that only knows a game's art and name.
    init(art: ArtSource, name: String) {
        self.init(SteamApp(appID: art.appID ?? 0, name: name), detail: "", installed: false)
        appID = art.appID; cover = art.cover; poster = art.poster; hero = art.hero
    }
}

/// The one white capsule of a page, for its main action (Spielen, Installieren …).
struct PrimaryCapsuleButtonStyle: ButtonStyle {
    /// As wide as there is room.
    var wide = false
    @Environment(\.isEnabled) private var isEnabled
    @AppStorage(Preferences.Key.accent) private var accent = Accent.game
    @Environment(\.controlSize) private var size
    /// The keys are on another control, whose panel is white: this one steps back.
    @State private var rival = false

    func makeBody(configuration: Configuration) -> some View {
        let large = size == .large
        configuration.label
            .font(.ui(large ? 17 : 15, .semibold))
            .lineLimit(1).fixedSize()
            .foregroundStyle(rival ? .white : accent.ink)
            .padding(.horizontal, large ? 32 : 24)
            .frame(maxWidth: wide ? .infinity : nil).frame(height: large ? 48 : 40)
            .background(rival ? .white.opacity(0.2) : accent.fill, in: Capsule())
            .animation(.smooth(duration: 0.18), value: rival)
            .keyStop(look: .grow, rival: $rival)
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}

/// Quiet round button for secondary actions, like the ones in the bar on top.
struct ArtCircleButton: View {
    var title: String
    var systemImage: String
    var tint: Color? = nil
    var help: String? = nil
    var action: () -> Void
    @State private var presses = 0

    var body: some View {
        Button { presses += 1; action() } label: {
            Icon(systemImage).foregroundStyle(.white).modifier(IconAnswer(symbol: systemImage, presses: presses))
        }
        .buttonStyle(RoundButtonStyle())
        .accessibilityLabel(title)
        .help(help ?? title)
    }
}

private struct RoundButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15))
            .frame(width: 34, height: 34)
            .keyStop()
            .background(.white.opacity(configuration.isPressed ? 0.26 : hovering ? 0.2 : 0.12), in: Circle())
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.4)
            .onPointer { hovering = $0 }
            .animation(.smooth(duration: 0.15), value: hovering)
    }
}

/// One entry of an ArtCircleMenu; `.separator` draws a line.
struct ArtMenuItem {
    var title = ""
    var symbol: String?
    var help: String?
    var checked = false
    var children: [ArtMenuItem] = []
    var action: () -> Void = {}
    static var separator: ArtMenuItem { ArtMenuItem(title: "-") }
}

/// Round button that opens a menu (Steam pages, more actions). A plain button that pops up
/// an AppKit menu, because a SwiftUI Menu draws its label in a smaller frame than the other buttons.
struct ArtCircleMenu: View {
    var title: String
    var systemImage: String
    var items: [ArtMenuItem]
    @State private var anchor = AnchorView.Box()

    var body: some View {
        ArtCircleButton(title: title, systemImage: systemImage) { ArtMenuPopup.show(items, below: anchor.view) }
            .background(AnchorView(box: anchor))
    }
}

/// The AppKit view behind a button, so its menu opens at the button (also with the keyboard).
struct AnchorView: NSViewRepresentable {
    @MainActor final class Box { weak var view: NSView? }
    var box: Box
    func makeNSView(context: Context) -> NSView { let v = NSView(); box.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { box.view = v }
}

@MainActor enum ArtMenuPopup {
    final class Target: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func run() { action() }
    }

    static func show(_ items: [ArtMenuItem], below view: NSView?) {
        guard let view, view.window != nil else { return }
        var targets: [Target] = []
        let menu = build(items, &targets)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 6 : -6), in: view)   // blocks until the menu closes
        withExtendedLifetime(targets) {}
    }

    private static func build(_ items: [ArtMenuItem], _ targets: inout [Target]) -> NSMenu {
        let menu = NSMenu()
        for item in items {
            if item.title == "-" { if !menu.items.isEmpty { menu.addItem(.separator()) }; continue }
            let t = Target(item.action)
            targets.append(t)
            let m = NSMenuItem(title: item.title, action: #selector(Target.run), keyEquivalent: "")
            m.target = t
            m.toolTip = item.help
            if let s = item.symbol { m.image = Icons.menuImage(s) }
            m.state = item.checked ? .on : .off
            if !item.children.isEmpty { m.submenu = build(item.children, &targets) }
            menu.addItem(m)
        }
        return menu
    }
}

/// One fact about a game: what it is, a short value. `tint` orange or red marks a warning.
struct InfoItem: Identifiable {
    var title: String
    var symbol: String
    var value: String
    var tint: Color = .secondary
    var id: String { title }
    var warns: Bool { tint == .orange || tint == .red }
}

/// Facts side by side, directly on the page.
struct InfoStrip: View {
    var items: [InfoItem]

    var body: some View {
        // In a narrow window the facts wrap instead of squeezing each other.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 40) { ForEach(items) { cell($0).fixedSize() } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 24, alignment: .topLeading)], alignment: .leading, spacing: 20) {
                ForEach(items) { cell($0) }
            }
        }
    }

    private func cell(_ item: InfoItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title).font(.ui(12)).foregroundStyle(QuietStyle())
            HStack(spacing: 5) {
                if item.warns { Icon(item.symbol).font(.system(size: 12, weight: .semibold)) }
                Text(item.value).font(.ui(15, .semibold))
            }
            .foregroundStyle(item.warns ? item.tint : .white)
        }
        .lineLimit(1)
        .help(item.value)
        .accessibilityElement(children: .combine)
    }
}

/// A short status note: a symbol and a sentence.
struct Callout: View {
    var text: String
    var symbol: String
    var tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Icon(symbol).foregroundStyle(.white)
            Text(text).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
        .font(.ui(14))
        .frame(maxWidth: 640, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension Recommendation.Verdict {
    /// Short form for the info strip.
    var shortTitle: String {
        switch self {
        case .native: L("Mac-Version")
        case .good: L("Gut")
        case .likely: L("Wahrscheinlich")
        case .uncertain: L("Unklar")
        case .blocked: L("Nein")
        }
    }

    var symbol: String {
        switch self {
        case .native: "checkmark.circle"
        case .good: "checkmark.circle.fill"
        case .likely: "checkmark.circle"
        case .uncertain: "questionmark.circle.fill"
        case .blocked: "xmark.octagon.fill"
        }
    }

    var tint: Color {
        switch self {
        case .native: .blue
        case .good: .green
        case .likely: .mint
        case .uncertain: .orange
        case .blocked: .red
        }
    }

    static func infoItem(_ verdict: Self?, analyzing: Bool = false) -> InfoItem {
        guard let verdict else {
            return InfoItem(title: L("Kompatibilität"), symbol: "questionmark.circle", value: analyzing ? L("Wird geprüft …") : L("Ungeprüft"))
        }
        return InfoItem(title: L("Kompatibilität"), symbol: verdict.symbol, value: verdict.shortTitle, tint: verdict.tint)
    }
}

extension PowerState {
    var infoItem: InfoItem {
        saveEnergy
            ? InfoItem(title: L("Energie"), symbol: "leaf.fill", value: L("Max. \(batteryFPSLimit) FPS"), tint: .green)
            : InfoItem(title: L("Energie"), symbol: "bolt.fill", value: L("Volle Leistung"), tint: .yellow)
    }
}

/// Buttons side by side, each row centred on its line; what does not fit goes to the next row.
struct ButtonRows: Layout {
    var spacing: CGFloat = 10

    private func rows(_ width: CGFloat, _ views: Subviews) -> [(items: [(Int, CGSize)], size: CGSize)] {
        var out: [(items: [(Int, CGSize)], size: CGSize)] = []
        for (i, v) in views.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            guard s.width > 0 else { continue }   // nothing to show: no gap either
            if let last = out.last, last.size.width + spacing + s.width <= width {
                out[out.count - 1].items.append((i, s))
                out[out.count - 1].size = CGSize(width: last.size.width + spacing + s.width, height: max(last.size.height, s.height))
            } else { out.append(([(i, s)], s)) }
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: r.map(\.size.width).max() ?? 0, height: r.map(\.size.height).reduce(0, +) + spacing * CGFloat(max(r.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for r in rows(bounds.width, subviews) {
            var x = bounds.minX
            for (i, s) in r.items {
                subviews[i].place(at: CGPoint(x: x, y: y + (r.size.height - s.height) / 2), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += r.size.height + spacing
        }
    }
}
