import AppKit
import CoreImage
import SwiftUI

/// Steam key art, loaded once per URL (disk cache via `SteamWebAPI.session`). Also keeps a tiny
/// pre-blurred copy for page backdrops, so the blur is computed once instead of on every frame.
@MainActor
final class ArtworkCache {
    static let shared = ArtworkCache()
    private let images = NSCache<NSURL, NSImage>()
    private let backdrops = NSCache<NSURL, NSImage>()
    private var missing: Set<URL> = []
    private let context = CIContext()

    private init() {
        images.countLimit = 60
        backdrops.countLimit = 60
    }

    func image(_ url: URL) async -> NSImage? {
        if let img = images.object(forKey: url as NSURL) { return img }
        if missing.contains(url) { return nil }
        guard let result = try? await SteamWebAPI.session.data(from: url) else { return nil }
        guard (result.1 as? HTTPURLResponse)?.statusCode == 200, let img = NSImage(data: result.0) else {
            missing.insert(url)
            return nil
        }
        images.setObject(img, forKey: url as NSURL)
        return img
    }

    /// The first URL that loads, e.g. the wide library art, then the store header.
    func first(of urls: [URL]) async -> (url: URL, image: NSImage)? {
        for url in urls {
            if let img = await image(url) { return (url, img) }
        }
        return nil
    }

    func backdrop(for url: URL, from image: NSImage) -> NSImage? {
        if let b = backdrops.object(forKey: url as NSURL) { return b }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let source = CIImage(cgImage: cg)
        let scale = 120 / source.extent.width
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 5).cropped(to: small.extent)
        guard let out = context.createCGImage(blurred, from: small.extent) else { return nil }
        let b = NSImage(cgImage: out, size: small.extent.size)
        backdrops.setObject(b, forKey: url as NSURL)
        return b
    }
}

/// The blurred art behind the whole window (sidebar and list included) while an art page is
/// showing. Pages claim it with a token; switching games keeps the old picture until the new
/// one is loaded, so the window never flashes back to grey in between.
@MainActor @Observable
final class WindowBackdrop {
    private(set) var image: NSImage?
    private(set) var isActive = false
    private var owner: UUID?

    func claim(_ token: UUID) {
        owner = token
        if !isActive { withAnimation(.smooth(duration: 0.4)) { isActive = true } }
    }

    /// nil = this game has no art: the accent colour instead.
    func set(_ image: NSImage?, for token: UUID) {
        guard owner == token else { return }
        withAnimation(.smooth(duration: 0.6)) { self.image = image }
    }

    func release(_ token: UUID) {
        guard owner == token else { return }
        // Give a following page a moment to claim it before fading out.
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard owner == token else { return }
            owner = nil
            withAnimation(.smooth(duration: 0.4)) { isActive = false; image = nil }
        }
    }
}

struct WindowBackdropView: View {
    var image: NSImage?

    var body: some View {
        ZStack {
            Color.accentColor.mix(with: .black, by: 0.7)
            if let image {
                Color.clear
                    .overlay {
                        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                            .saturation(0.85)
                    }
                    .clipped()
                    .transition(.opacity)
                    .id(ObjectIdentifier(image))
            }
            LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// Art-first page for one game: wide key art on top with the game's logo, a blurred copy of the
/// art as backdrop, and the actions and content light-on-dark below it.
struct ArtPage<Actions: View, Content: View>: View {
    var appID: Int?
    var title: String
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    @Environment(WindowBackdrop.self) private var windowBackdrop
    @State private var token = UUID()
    @State private var hero: NSImage?
    @State private var logo: NSImage?
    @State private var loaded = false
    @State private var cardWidth: CGFloat = 640

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                heroCard
                HStack(spacing: 10) { actions() }
                content()
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
        // No hard cut under the toolbar: the page scrolls on beneath it and dissolves into the
        // window's blurred art.
        .scrollClipDisabled()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .softEdges(top: 70, bottom: 28)
        .environment(\.colorScheme, .dark)
        .onAppear { windowBackdrop.claim(token) }
        .onDisappear { windowBackdrop.release(token) }
        .task(id: appID) { await load() }
    }

    private var showFallback: Bool { appID == nil || loaded }

    /// The key art with no edge anywhere: a blurred copy underneath, the sharp art on top fading
    /// into it, and the whole picture fading into the window's blurred backdrop on every side.
    /// Fades are eased gradients, never blurred shapes: those get cut at the view's bounds and
    /// leave a visible line. Height follows the width (2:1) within sensible bounds.
    private var heroCard: some View {
        ZStack {
            heroImage
                .blur(radius: 40)
                .scaleEffect(1.1)
            heroImage
                .mask(Self.fade(horizontal: 0.22, top: 0.12, bottom: 0.35))
        }
        .frame(maxWidth: .infinity)
        .frame(height: min(max(cardWidth / 2, 300), 480))
        .mask(Self.fade(horizontal: 0.14, top: 0.10, bottom: 0.55))
        // The logo sits on top, so the fade never dims it.
        .overlay(alignment: .bottomLeading) {
            titleMark
                .padding(.leading, max(cardWidth * 0.08, 40))
                .padding(.bottom, 56)
        }
        .padding(.horizontal, -20)   // full width of the column, past the page's margins
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
    }

    /// Opaque in the middle, eased to clear over the given fraction of each edge.
    private static func fade(horizontal: CGFloat, top: CGFloat, bottom: CGFloat) -> some View {
        LinearGradient(stops: eased(start: horizontal, end: horizontal), startPoint: .leading, endPoint: .trailing)
            .mask(LinearGradient(stops: eased(start: top, end: bottom), startPoint: .top, endPoint: .bottom))
    }

    /// Smoothstep-shaped gradient stops: clear at both ends, opaque between `start` and `1 - end`.
    private static func eased(start: CGFloat, end: CGFloat) -> [Gradient.Stop] {
        let steps = 8
        let ramp: (CGFloat) -> Double = { t in Double(t * t * (3 - 2 * t)) }
        var stops: [Gradient.Stop] = []
        for k in 0...steps {
            let t = CGFloat(k) / CGFloat(steps)
            stops.append(.init(color: .black.opacity(ramp(t)), location: start * t))
        }
        for k in 0...steps {
            let t = CGFloat(k) / CGFloat(steps)
            stops.append(.init(color: .black.opacity(ramp(1 - t)), location: 1 - end + end * t))
        }
        return stops
    }

    /// The art sits in an overlay so its natural size never widens the page.
    @ViewBuilder private var heroImage: some View {
        Color.clear
            .overlay {
                if let hero {
                    Image(nsImage: hero).resizable().aspectRatio(contentMode: .fill)
                } else if showFallback {
                    placeholderArt
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }

    @ViewBuilder private var titleMark: some View {
        if let logo {
            Image(nsImage: logo)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 360, maxHeight: 130, alignment: .bottomLeading)
                .shadow(color: .black.opacity(0.35), radius: 12, y: 2)
                .accessibilityLabel(title)
        } else if showFallback {
            Text(title)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 10, y: 2)
                .lineLimit(2)
        }
    }

    /// For games without Steam art: the accent colour with a large, faint controller.
    private var placeholderArt: some View {
        ZStack(alignment: .trailing) {
            LinearGradient(colors: [Color.accentColor, Color.accentColor.mix(with: .black, by: 0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 200))
                .foregroundStyle(.white.opacity(0.12))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, 48)
        }
    }

    private func load() async {
        hero = nil; logo = nil; loaded = false
        guard let appID else { windowBackdrop.set(nil, for: token); return }
        let app = SteamApp(appID: appID, name: title)
        let cache = ArtworkCache.shared
        if let found = await cache.first(of: [app.heroURL, app.headerURL]) {
            let b = cache.backdrop(for: found.url, from: found.image)
            withAnimation(.smooth(duration: 0.35)) { hero = found.image }
            windowBackdrop.set(b, for: token)
        } else {
            windowBackdrop.set(nil, for: token)
        }
        let l = await cache.image(app.logoURL)
        withAnimation(.smooth(duration: 0.35)) { logo = l; loaded = true }
    }
}

/// White capsule for the one main action on an art page (Spielen, Installieren …).
struct PrimaryCapsuleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 24)
            .frame(height: 40)
            .background(.white, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}

/// Round glass button for secondary actions on an art page.
struct ArtCircleButton: View {
    var title: String
    var systemImage: String
    var tint: Color? = nil
    var help: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ArtSymbol(systemImage).foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(title)
        .help(help ?? title)
    }
}

/// Same-size symbol for every round button, so the row lines up with the 40 pt capsule.
private struct ArtSymbol: View {
    var name: String
    init(_ name: String) { self.name = name }
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 26, height: 26)
    }
}

/// App Store–style row of facts: small caps title, a symbol, a short value.
struct InfoItem: Identifiable {
    var title: String
    var symbol: String
    var value: String
    var tint: Color = .secondary
    var id: String { title }
}

struct InfoStrip: View {
    var items: [InfoItem]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                if i > 0 { Divider().frame(height: 44) }
                VStack(spacing: 6) {
                    Text(item.title)
                        .font(.caption2.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                    Image(systemName: item.symbol)
                        .font(.title2)
                        .foregroundStyle(item.tint)
                        .frame(height: 26)
                    Text(item.value)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 6)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 16)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// A short status note with a tinted background (failure, heat, missing runtime).
struct Callout: View {
    var text: String
    var symbol: String
    var tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension Recommendation.Verdict {
    /// Short form for the info strip.
    var shortTitle: String {
        switch self {
        case .native: "Mac-Version"
        case .good: "Gut"
        case .likely: "Wahrscheinlich"
        case .uncertain: "Unklar"
        case .blocked: "Nein"
        }
    }

    var symbol: String {
        switch self {
        case .native: "apple.logo"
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
            return InfoItem(title: "Kompatibilität", symbol: "questionmark.circle", value: analyzing ? "Wird geprüft …" : "Ungeprüft")
        }
        return InfoItem(title: "Kompatibilität", symbol: verdict.symbol, value: verdict.shortTitle, tint: verdict.tint)
    }
}

extension PowerState {
    var infoItem: InfoItem {
        saveEnergy
            ? InfoItem(title: "Energie", symbol: "leaf.fill", value: "Max. \(batteryFPSLimit) FPS", tint: .green)
            : InfoItem(title: "Energie", symbol: "bolt.fill", value: "Volle Leistung", tint: .yellow)
    }
}
