import AppKit
import SwiftUI

/// Makes a case: on the left it stands as it will on the shelf and leans towards the pointer, on the right are its parts.
/// For all games, or for one.
struct DesignSheet: View {
    /// nil: the design of all games without one of their own.
    var game: CatalogEntry?
    /// A saved look that is worked on.
    var look: LookTheme?
    /// It is made for a friend, nothing changes on this shelf.
    var isGift = false
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CaseDesign
    @State private var picture: CGImage?
    @State private var print: CGImage?
    @State private var art: DecodedImage?
    @State private var ready = false
    @State private var cases: [CaseStyle: CGImage] = [:]
    @State private var discs: [DiscStyle: CGImage] = [:]
    @State private var note: String?

    @State private var sending: Parcel?
    /// Only of a single game.
    @State private var stickers: [Sticker]?
    @State private var sticking = false

    init(game: CatalogEntry?) {
        self.game = game
        _draft = State(initialValue: game.map { Designs.shared.of($0) } ?? Designs.shared.common)
        _stickers = State(initialValue: game.flatMap { Designs.shared.stickers(of: $0) })
    }
    init(look: LookTheme) { self.look = look; _draft = State(initialValue: look.design) }
    init(gift: CatalogEntry) { game = gift; isGift = true; _draft = State(initialValue: Designs.shared.of(gift)); _stickers = State(initialValue: Designs.shared.stickers(of: gift)) }

    private var shown: CatalogEntry? { game ?? store.homeGames.first }
    private var hasOwn: Bool { !isGift && game.map { Designs.shared.own[Designs.key($0.appID, $0.name)] != nil || Designs.shared.stickers(of: $0) != nil } ?? false }
    private let high: CGFloat = 324

    var body: some View {
        SheetFrame(isGift ? L("Hülle verschenken") : look != nil ? L("Look bearbeiten") : game == nil ? L("Hüllen gestalten") : L("Hülle gestalten"), subtitle: look?.title ?? game?.name ?? L("Für alle Spiele, die keine eigene haben."), width: 880) {
            HStack(alignment: .top, spacing: 40) {
                DesignStage(picture: picture, print: draft.style.hasDisc && Designs.shared.shelf.showsDisc ? print : nil, design: draft, height: high)
                    .frame(width: high * 2 / 3 * 1.36, height: high + 48, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 18) { parts }.frame(maxWidth: .infinity, alignment: .leading)
            }
        } footer: {
            Button("Überrasch mich", icon: "dice") { Haptics.snap(); withAnimation(.smooth(duration: 0.3)) { draft = .surprise(other: draft) } }.buttonStyle(SoftButtonStyle())
            Button("Code kopieren") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(draft.code, forType: .string); say(L("Kopiert. Schick ihn jemandem mit Medium.")) }.buttonStyle(SoftButtonStyle())
            Button("Code einfügen") {
                if let d = CaseDesign(code: NSPasteboard.general.string(forType: .string) ?? "") { withAnimation(.smooth(duration: 0.3)) { draft = d }; note = nil } else { say(L("In der Zwischenablage ist kein Code für eine Hülle.")) }
            }.buttonStyle(SoftButtonStyle())
            if let note { Text(note).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(2).transition(.opacity) }
            Spacer(minLength: 0)
            if hasOwn, let game { Button("Wie alle anderen") { let key = Designs.key(game.appID, game.name); Designs.shared.set(nil, for: key); Designs.shared.set(stickers: nil, for: key); dismiss() }.buttonStyle(SoftButtonStyle()) }
            if isGift { Button("Einpacken") { sending = Parcel(kind: .gift, games: shown.map { [$0.parcelItem] } ?? [], design: draft, stickers: stickers) }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction) }
            else { Button("Fertig") { save(); dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction) }
        }
        .sheet(isPresented: $sticking) { if let game { StickerSheet(entry: game, design: draft, stickers: stickers) { stickers = $0 } } }
        .sheet(item: $sending) { SendSheet($0) { dismiss() } }
        .task { await fetch() }
        .task(id: "\(draft.code) \(ready) \(stickers.map(Sticker.text) ?? "-")") { await draw() }
    }

    @ViewBuilder private var parts: some View {
        part(L("Hülle"), draft.style.title) {
            HStack(spacing: 4) {
                ForEach(CaseStyle.allCases) { s in
                    pick(s.title, s == draft.style) { draft.style = s } label: { CaseFace(image: cases[s], height: 78, reflects: false) }
                }
            }
        }
        part(L("Farbe"), draft.color == nil ? L("Vom Spiel") : nil) {
            HStack(spacing: 2) {
                pick(L("Vom Spiel"), draft.color == nil, inset: 3, dims: false) { draft.color = nil } label: {
                    dot(AnyShapeStyle(AngularGradient(colors: CoverPictures.rainbow.map { Color(cgColor: CoverPictures.color($0)) }, center: .center)), draft.color == nil)
                }
                ForEach(CaseDesign.colors, id: \.self) { c in
                    pick(String(format: "#%06X", c), draft.color == c, inset: 3, dims: false) { draft.color = c } label: { dot(AnyShapeStyle(Color(cgColor: CoverPictures.color(c))), draft.color == c, light: c == 0xF2F2F0 || c == 0xE9BD3C) }
                }
            }
        }
        .disabled(!usesColor).opacity(usesColor ? 1 : 0.4)
        row(L("Oberfläche")) { ChoiceChips(selection: $draft.finish, choices: CaseFinish.allCases.map { ($0, $0.title) }) }
        row(L("Sticker")) {
            if game != nil {
                let n = stickers?.count ?? (draft.sticker == .none ? 0 : 1)
                Button(n == 0 ? L("Aussuchen …") : L("\(n) auf der Hülle …")) { sticking = true }.buttonStyle(SoftButtonStyle())
            } else { HStack(spacing: 2) {
                ForEach(CaseSticker.allCases) { s in
                    pick(s.title, s == draft.sticker, inset: 4) { draft.sticker = s } label: {
                        Icon(s.look?.icon ?? "xmark").font(.system(size: 15)).foregroundStyle(s.look.map { Color(cgColor: CoverPictures.color($0.color)).mix(with: .white, by: 0.2) } ?? .white).frame(width: 26, height: 26)
                    }
                }
            } }
        }
        HStack(spacing: 28) {
            // What a cartridge does not have stays in its place, quiet: the window keeps its size.
            WordSwitch(title: L("Rücken mit Namen"), isOn: $draft.spine).disabled(draft.style == .cartridge).opacity(draft.style == .cartridge ? 0.4 : 1)
            WordSwitch(title: L("Gebraucht"), isOn: $draft.worn)
        }
        part("Disc", draft.disc.title) {
            HStack(spacing: 6) {
                ForEach(DiscStyle.allCases) { s in
                    pick(s.title, s == draft.disc) { draft.disc = s } label: {
                        Color.clear.frame(width: 54, height: 54).overlay { if let p = discs[s] { Image(decorative: p, scale: 1).resizable().interpolation(.high) } }
                    }
                }
            }
        }
        .disabled(!draft.style.hasDisc).opacity(draft.style.hasDisc ? 1 : 0.4)
    }

    /// Whether the colour is seen anywhere.
    private var usesColor: Bool { draft.style != .plain || draft.spine || draft.disc == .colored }

    private func part<C: View>(_ title: String, _ value: String?, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) { Text(title).font(.ui(15, .semibold)); if let value { Text(value).font(.ui(14)).foregroundStyle(QuietStyle()) } }
            content().padding(.leading, -6)
        }
    }
    private func row<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 14) { Text(title).font(.ui(15, .semibold)); Spacer(minLength: 12); content() }
    }
    private func dot(_ style: AnyShapeStyle, _ on: Bool, light: Bool = false) -> some View {
        Circle().fill(style).frame(width: 24, height: 24)
            .overlay { Circle().fill(light ? .black : .white).frame(width: 8, height: 8).opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.3) }
            .scaleEffect(on ? 1.12 : 0.9)
    }
    private func pick<C: View>(_ title: String, _ on: Bool, inset: CGFloat = 6, dims: Bool = true, _ act: @escaping () -> Void, @ViewBuilder label: () -> C) -> some View {
        Button { Haptics.tick(); withAnimation(.smooth(duration: 0.2)) { act() } } label: {
            label().opacity(on || !dims ? 1 : 0.62).scaleEffect(on ? 1.05 : 0.94).padding(inset).contentShape(Rectangle()).keyStop(corner: 10, look: .soft)
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func say(_ text: String) { withAnimation(.smooth(duration: 0.2)) { note = text } }
    private func save() {
        if let game { Designs.shared.set(draft == Designs.shared.common ? nil : draft, for: Designs.key(game.appID, game.name)); Designs.shared.set(stickers: stickers, for: Designs.key(game.appID, game.name)) } else { Designs.shared.set(draft) }
        if let look { Designs.shared.change(look) }
    }

    private func fetch() async {
        if let e = shown {
            let found = await SteamArt.assets(e.art)
            art = await ArtworkCache.shared.first(of: found.portrait, .poster)?.image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(DecodedImage.init)
        }
        ready = true
        let picture = art, name = shown?.name ?? "Medium"
        for s in CaseStyle.allCases { cases[s] = await Task.detached(priority: .userInitiated) { CoverPictures.draw(picture, wide: false, name: name, height: 121, design: CaseDesign(style: s)) }.value?.cg }
        for s in DiscStyle.allCases { discs[s] = await disc(CaseDesign(style: .plain, disc: s)) }
    }
    private func disc(_ d: CaseDesign) async -> CGImage? {
        if let e = shown { return await DiscPrints.shared.print(e, d) }
        return await Task.detached(priority: .userInitiated) { DiscLayer.printed(art: nil, clean: false, style: d.disc, color: d.color) }.value?.cg
    }
    private func draw() async {
        guard ready else { return }
        let picture = art, name = shown?.name ?? "Medium", d = draft, on = game == nil ? nil : stickers
        async let round = disc(d)
        let made = await Task.detached(priority: .userInitiated) { CoverPictures.draw(picture, wide: false, name: name, height: 360, design: d, stickers: on) }.value?.cg
        let p = await round
        guard !Task.isCancelled else { return }
        self.picture = made; print = p
    }
}

/// One case to look at from all sides.
struct DesignStage: View {
    var picture: CGImage?
    var print: CGImage?
    var design: CaseDesign
    var height: CGFloat
    @State private var at = CGPoint.zero
    @Environment(\.lessMotion) private var lessMotion

    var body: some View {
        let w = height * 2 / 3, lean = lessMotion ? .zero : at
        ZStack(alignment: .topLeading) {
            CaseFace(image: picture, height: height)
                .background {
                    if let print {
                        CaseDisc(print: print, way: w * 0.36, rolls: false, style: design.disc).frame(width: w * 0.94, height: w * 0.94).id(design.disc)
                    }
                }
                .overlay {
                    if lean != .zero, let light = design.finish == .foil ? CoverPictures.lights.foil : CoverPictures.lights.white {
                        Image(decorative: light, scale: 1).resizable().frame(width: w * 3, height: height).offset(x: lean.x * w * 1.1)
                            .frame(width: w, height: height).clipShape(RoundedRectangle(cornerRadius: design.style.corner * height / 330, style: .circular))
                            .opacity(Double(CoverPictures.glint(design)) * min(1, hypot(lean.x, lean.y) * 1.6)).allowsHitTesting(false)
                    }
                }
                .rotation3DEffect(.degrees(lean.x * 26), axis: (0, 1, 0), perspective: 0.45)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .onContinuousHover { p in
            switch p {
            case .active(let q): withAnimation(.smooth(duration: 0.18)) { at = CGPoint(x: min(max(q.x / w * 2 - 1, -1), 1), y: min(max(q.y / height * 2 - 1, -1), 1)) }
            case .ended: withAnimation(.smooth(duration: 0.5)) { at = .zero }
            }
        }
        .accessibilityHidden(true)
    }
}
