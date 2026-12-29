import AppKit
import SwiftUI

/// One game in a catalogue, from the library, from a store or both.
struct CatalogEntry: Identifiable, Hashable {
    var id: String
    var name: String
    var detail: String
    var appID: Int?
    var gameID: Game.ID?
    var cover: URL?
    /// Steam's number of the same game, for one from elsewhere: only for its pictures.
    var twin: Int?
    var installed = false
    /// Art of a game without a Steam number (the shop).
    var poster: URL?
    var hero: URL?
    /// false for suggestions the user does not have yet.
    var owned = true
    /// Set in the shop: price and how it should run.
    var tag: ShopTag?

    init(_ g: Game, detail: String) {
        id = "g\(g.id)"; name = g.name; self.detail = detail
        appID = g.steamAppID; gameID = g.id; cover = g.coverURL; twin = g.twin; installed = true
    }

    init(_ a: SteamApp, detail: String, installed: Bool) {
        id = "s\(a.appID)"; name = a.name; self.detail = detail; appID = a.appID; self.installed = installed
    }

    var art: ArtSource { ArtSource(appID: appID ?? twin, cover: cover, poster: poster, hero: hero) }
}

/// Which game stands in the middle. An object of its own, so that a page passes it on without being
/// drawn again for every cover that goes by.
@MainActor @Observable
final class FlowSelection {
    /// The next choice is no step to a neighbour: the covers stand there at once.
    @ObservationIgnored var leaps = false
    var id: String?
    /// Covers are flying past: the caption keeps to the name.
    var moving = false
    /// Stands in place of the game's name for a moment (`Eggs`).
    var note: String?
}

/// Covers you swipe through: tilted cases with reflections. When one comes to rest, its disc rolls
/// out next to it and the other covers make room, so all of the disc shows. Trackpad, mouse, arrow
/// keys, or a click on a cover.
struct CoverFlow: View {
    var entries: [CatalogEntry]
    var selection: FlowSelection
    var height: CGFloat = 330
    /// false while the page waits behind another one.
    var active = true
    /// Turns true when the keys come back from elsewhere.
    var hasKeys = true
    var open: (CatalogEntry) -> Void

    /// The side the mouse is on: -1, 1, or 0 for neither.
    @State private var side = 0
    /// Where the mouse is right now; `side` follows a moment later.
    @State private var aim = 0
    @State private var width: CGFloat = 0
    @FocusState private var focused: Bool
    @MotionAllowed private var motion: Bool
    @Environment(\.lessMotion) private var reduceMotion

    private var index: Int { entries.firstIndex { $0.id == selection.id } ?? 0 }

    var body: some View {
        let center = index
        CoverStage(entries: entries, selection: selection, selected: selection.id, height: height,
                   spinning: motion && active, active: active, reduceMotion: reduceMotion, open: open)
            .frame(height: height * 1.24)
            .overlay {
                if side != 0, entries.count > 1 {
                    HStack {
                        if side < 0 { arrow("chevron.left", L("Vorheriges Spiel"), -1).disabled(center == 0) }
                        Spacer()
                        if side > 0 { arrow("chevron.right", L("Nächstes Spiel"), 1).disabled(center >= entries.count - 1) }
                    }
                    .padding(.horizontal, 18)
                    .transition(.opacity)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onContinuousHover { phase in
                var now = 0
                if case .active(let p) = phase { now = Self.arrow(at: p, width: width, height: height) }
                if now != aim { aim = now }
            }
            // A mouse that only passes by, or touches the edge of the screen, makes nothing blink.
            .task(id: aim) {
                guard aim != side, (try? await Task.sleep(for: .milliseconds(aim == 0 ? 600 : 120))) != nil else { return }
                withAnimation(.smooth(duration: 0.26)) { side = aim }
            }
            .keyRow($focused)
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(.leftArrow) { select(index - 1); return .handled }
            .onKeyPress(.rightArrow) { select(index + 1); return .handled }
            .onKeyPress(.return) { openSelected(); return .handled }
            .onAppear { focused = true; settle() }
            .onChange(of: hasKeys) { if hasKeys { focused = true } }
            .onChange(of: entries.map(\.id)) { settle() }
            .accessibilityElement()
            .accessibilityLabel(entries.indices.contains(center) ? entries[center].name : "")
            .accessibilityValue(entries.indices.contains(center) ? entries[center].detail : "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { openSelected() }
            .accessibilityAdjustableAction { select(index + ($0 == .increment ? 1 : -1)) }
    }

    /// The outer fifth of the page, as high as the covers: on the way to the button below, arrows would come and go.
    /// The same rule stands in windows/Medium/Pages/Home.cs.
    nonisolated static func arrow(at p: CGPoint, width: CGFloat, height: CGFloat) -> Int {
        guard p.y >= 0, p.y <= height, p.x >= 0, p.x <= width else { return 0 }
        return p.x < width * 0.2 ? -1 : p.x > width * 0.8 ? 1 : 0
    }

    private func arrow(_ symbol: String, _ title: String, _ step: Int) -> some View {
        ArtCircleButton(title: title, systemImage: symbol) { select(index + step) }
    }

    private func openSelected() { if entries.indices.contains(index) { open(entries[index]) } }

    private func select(_ i: Int) {
        guard entries.indices.contains(i) else { return }
        KeyAim.x = nil   // the chosen one always stands in the middle
        selection.id = entries[i].id
    }

    /// The list changed: stay on the game, or start at the first one.
    private func settle() {
        if !entries.contains(where: { $0.id == selection.id }) { selection.leaps = true; selection.id = entries.first?.id }
    }
}

private struct CoverStage: NSViewRepresentable {
    var entries: [CatalogEntry]
    var selection: FlowSelection
    var selected: String?
    var height: CGFloat
    var spinning: Bool
    var active: Bool
    var reduceMotion: Bool
    var open: (CatalogEntry) -> Void

    func makeNSView(context: Context) -> CoverStageView { CoverStageView() }

    func updateNSView(_ v: CoverStageView, context: Context) {
        v.open = open
        v.choose = { [selection] in if selection.id != $0 { selection.id = $0 } }
        v.report = { [selection] in if selection.moving != $0 { selection.moving = $0 } }
        v.reduceMotion = reduceMotion
        v.disc.setSpinning(spinning)
        v.isActive = active
        v.leaps = selection.leaps; selection.leaps = false
        v.show(entries, selected: selected, coverHeight: height)
        v.leaps = false
    }
}

/// The carousel with the chosen game's name and buttons, lighting the window in its art. A view of
/// its own: the page around it is not drawn again when another cover comes to the middle.
struct GameShowcase<Menu: View>: View {
    @Environment(WindowBackdrop.self) private var backdrop
    var entries: [CatalogEntry]
    var selection: FlowSelection
    var height: CGFloat
    var active = true
    /// Set on the start page, which shows the game larger.
    var pick: (() -> Void)?
    var large = false
    var open: (CatalogEntry) -> Void
    @ViewBuilder var menu: (CatalogEntry) -> Menu
    @Environment(LibraryStore.self) private var store
    @State private var way = FlowWay()

    var body: some View {
        let chosen = entries.first { $0.id == selection.id }
        let _ = way.follow(chosen?.id, in: entries)
        VStack(spacing: large ? -height * 0.07 : 4) {   // the name stands on the end of the reflection
            CoverFlow(entries: entries, selection: selection, height: height, active: active, open: open)
            if let chosen {
                GameCaption(entry: chosen, passing: selection.moving, large: large, note: selection.note, pick: pick, way: way).contextMenu { menu(chosen) }
                    .opacity(active ? 1 : 0).animation(active ? .smooth(duration: 0.35).delay(0.16) : nil, value: active)
            }
        }
        .task(id: large && active ? chosen?.id : nil) {
            guard large, active, (try? await Task.sleep(for: .milliseconds(250))) != nil, let i = entries.firstIndex(where: { $0.id == selection.id }) else { return }
            store.family.need(entries[max(0, i - 20)..<min(entries.count, i + 21)].compactMap(\.appID))   // the ages around here
        }
        .task(id: Follow(art: chosen?.art, active: active)) { if active { await backdrop.follow(chosen?.art) } }
    }
}

private struct Follow: Hashable { var art: ArtSource?; var active: Bool }

extension SteamArt.Assets {
    /// Landscape art does not fill a portrait cover: the store header, or a store that only has wide pictures.
    @MainActor func isWide(_ url: URL, _ image: NSImage) -> Bool {
        header.contains(url) || image.size.width > image.size.height * 1.1
    }
}

/// The tiny blurred copies behind wide art, so that no cover blurs anything while it scrolls.
@MainActor
private enum SoftArt {
    static let cache = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 400
        return c
    }()
}

/// Portrait art filling its frame: the poster, else wide art on a blurred copy of itself, else the name.
struct PosterArt: View {
    var source: ArtSource
    var name: String
    var size: ArtworkCache.Size = .poster
    var onTint: ((Color?) -> Void)? = nil
    @State private var image: NSImage?
    @State private var wide = false
    /// Behind wide art.
    @State private var soft: NSImage?
    @State private var loaded = false
    @State private var shownFor: ArtSource?

    var body: some View {
        let known = image == nil ? ArtworkCache.shared.instant(source, size) : nil
        let picture = image ?? known?.image, wide = known?.wide ?? wide
        let soft = wide ? soft ?? known.flatMap { SoftArt.cache.object(forKey: $0.url as NSURL) } : nil
        Color.white.opacity(0.08)
            .overlay {
                if let image = picture {
                    ZStack {
                        if wide {
                            if let soft { Image(nsImage: soft).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false).scaleEffect(1.1) }
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        } else {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false)
                        }
                    }
                    .transition(.opacity)
                } else if loaded {
                    Text(name).font(.ui(.headline)).multilineTextAlignment(.center).padding(12).foregroundStyle(.white)
                }
            }
            .clipped()
            .task(id: source) { await load() }
    }

    private func load() async {
        guard !source.isEmpty else { image = nil; soft = nil; loaded = true; shownFor = source; return }
        let cache = ArtworkCache.shared
        if let hit = cache.instant(source, size) {
            let backing = hit.wide ? await soft(hit.url, hit.image) : nil
            guard !Task.isCancelled else { return }
            image = hit.image; wide = hit.wide; soft = backing; loaded = true
        } else {
            // The same game keeps its picture while an evicted one is read again.
            if shownFor != source { image = nil; soft = nil; loaded = false }
            let art = await SteamArt.assets(source)
            let found = await cache.first(of: art.portrait + art.header, size)
            guard !Task.isCancelled else { return }
            let isWide = found.map { art.isWide($0.url, $0.image) } ?? false
            var backing: NSImage?
            if let found, isWide { backing = await soft(found.url, found.image) }
            guard !Task.isCancelled else { return }
            if let found { cache.remember(found.url, wide: isWide, for: source, size) }
            withAnimation(.smooth(duration: 0.25)) {
                if let found { image = found.image; wide = isWide; soft = backing }
                loaded = true
            }
        }
        shownFor = source
        if let onTint, let hit = cache.instant(source, size) {
            let tint = await cache.look(for: hit.url, from: hit.image).tint
            if !Task.isCancelled { onTint(tint) }
        }
    }

    private func soft(_ url: URL, _ image: NSImage) async -> NSImage? {
        if let hit = SoftArt.cache.object(forKey: url as NSURL) { return hit }
        guard let made = await ArtworkCache.shared.look(for: url, from: image).backdrop else { return nil }
        SoftArt.cache.setObject(made, forKey: url as NSURL)
        return made
    }
}

extension WindowBackdrop {
    /// Lights the window in a game's art, for pages that show many games. `fallback`: only while no page asked for its own.
    func follow(_ source: ArtSource?, fallback: Bool = false) async {
        guard let source, !source.isEmpty else { return }
        if !fallback { claimed = true }
        do { try await Task.sleep(for: .milliseconds(220)) } catch { return }   // not for covers flying past
        let art = await SteamArt.assets(source)
        // Some stores only have a cover.
        guard let found = await ArtworkCache.shared.first(of: art.hero + art.header + art.portrait, .poster), !Task.isCancelled else { return }
        let look = await ArtworkCache.shared.look(for: found.url, from: found.image)
        guard !Task.isCancelled, !(fallback && claimed) else { return }
        show(look.backdrop, tint: look.tint)
        // The game people rest on is the one they open: have its large picture and logo ready.
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        let large = await ArtworkCache.shared.first(of: art.hero, .hero)
        if !Task.isCancelled, !fallback { setScene(large?.image) }
        if large == nil { _ = await ArtworkCache.shared.first(of: art.header, .hero) }
        _ = await ArtworkCache.shared.first(of: art.logo, .logo)
    }
}
