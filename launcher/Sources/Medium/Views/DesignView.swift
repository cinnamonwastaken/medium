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
    /// The cover that `art` was read for.
    @State private var artOf: URL?
    @State private var cases: [CaseStyle: CGImage] = [:]
    @State private var discs: [DiscStyle: CGImage] = [:]
    @State private var note: String?

    @State private var sending: Parcel?
    enum Side: Hashable { case front, shape, stickers }
    @State private var side: Side
    @State private var board: StickerBoard
    /// The case without stickers, for the time they are being moved on it.
    @State private var bare: CGImage?
    @State private var own: [String] = []
    @State private var picking = false
    /// The game's picture on the front: nil is the game's own art. Medium's copy of a new one goes again if it is not kept.
    @State private var cover: URL?
    @State private var added: String?
    /// The last own picture, so that one can go back and forth between it and the game's.
    @State private var mine: URL?
    @State private var fronts: (game: CGImage?, own: CGImage?)
    @State private var choosing = false
    @State private var kept = false
    @State private var dropping = false
    // Fronts from the net.
    @State private var asked: String
    @State private var hits: [FoundCover] = []
    @State private var faces: [String: CGImage] = [:]
    @State private var seeking = false
    @State private var sought: String?
    @State private var chosen: String?
    @State private var search: Task<Void, Never>?
    private let searches: Bool
    @State private var removing: String?
    @AppStorage("stickerCutOut") private var cutOut = true
    private let begin: [Sticker], first: CaseDesign
    /// These cases have stickers of their own already, not only what the design brings along.
    private let hadOwn: Bool

    init(game: CatalogEntry?, side: Side = .shape, searches: Bool = false) {
        self.init(game, design: game.map { Designs.shared.of($0) } ?? Designs.shared.common, stickers: game.map { Designs.shared.shown(on: $0) } ?? Designs.shared.commonStickers,
                  hadOwn: game.map { Designs.shared.stickers(of: $0) != nil } ?? (Designs.shared.commonStickers != nil), side: side, searches: searches)
    }
    init(look: LookTheme) { self.init(nil, design: look.design, stickers: look.stickers, hadOwn: look.stickers != nil); self.look = look }
    init(gift: CatalogEntry) { self.init(gift, design: Designs.shared.of(gift), stickers: Designs.shared.shown(on: gift), hadOwn: true); isGift = true }
    private init(_ game: CatalogEntry?, design: CaseDesign, stickers: [Sticker]?, hadOwn: Bool, side: Side = .shape, searches: Bool = false) {
        self.searches = searches; _asked = State(initialValue: game?.name ?? "")
        self.game = game; self.hadOwn = hadOwn; first = design
        begin = stickers ?? Sticker(design.sticker).map { [$0] } ?? []
        _draft = State(initialValue: design); _side = State(initialValue: side); _board = State(initialValue: StickerBoard(begin))
        _cover = State(initialValue: game?.cover); _mine = State(initialValue: game?.cover)
    }

    private var shown: CatalogEntry? {
        guard var e = game ?? store.homeGames.first else { return nil }
        if game != nil { e.cover = cover }
        return e
    }
    /// The user's own games can wear a picture of theirs.
    private var hasFront: Bool { !isGift && game.map(store.takesCover) == true }
    private var sides: [(value: Side, title: String)] { (hasFront ? [(.front, L("Front"))] : []) + [(.shape, L("Hülle")), (.stickers, L("Sticker"))] }
    private var hasOwn: Bool { !isGift && game.map { Designs.shared.own[Designs.key($0.appID, $0.name)] != nil || Designs.shared.stickers(of: $0) != nil } ?? false }

    var body: some View {
        WindowFrame(title: isGift ? L("Hülle verschenken") : look != nil ? L("Look bearbeiten") : game == nil ? L("Hüllen gestalten") : L("Hülle gestalten"), subtitle: look?.title ?? game?.name ?? L("Für alle Spiele, die keine eigene haben.")) { room in
            let high = min((room.height - 10) / 1.17, (room.width - 520) / 0.907)   // its reflection stays above the buttons
            HStack(alignment: .center, spacing: 40) {
                stage(high).frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 22) {
                    ChoiceChips(selection: $side, choices: sides).padding(.leading, -4)
                    ZStack(alignment: .topLeading) {
                        switch side {
                        case .front: front.transition(.opacity)
                        case .shape: VStack(alignment: .leading, spacing: 18) { parts }.transition(.opacity)
                        case .stickers: tray.transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(width: 480, height: min(room.height, 540), alignment: .topLeading)
            }
        } footer: {
            if side == .shape {
                Button("Überrasch mich", icon: "dice") { Haptics.snap(); take(.surprise(other: draft)) }.buttonStyle(SoftButtonStyle())
                Button("Code kopieren") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(draft.code, forType: .string); say(L("Kopiert. Schick ihn jemandem mit Medium.")) }.buttonStyle(SoftButtonStyle())
                Button("Code einfügen") {
                    if let d = CaseDesign(code: NSPasteboard.general.string(forType: .string) ?? "") { take(d) } else { say(L("In der Zwischenablage ist kein Code für eine Hülle.")) }
                }.buttonStyle(SoftButtonStyle())
            } else if side == .stickers, !board.on.isEmpty { Button("Alle abziehen") { board.clear() }.buttonStyle(SoftButtonStyle()) }
            if let note { Text(note).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(2).transition(.opacity) }
            Spacer(minLength: 0)
            if hasOwn, let game { Button("Wie alle anderen") { let key = Designs.key(game.appID, game.name); Designs.shared.set(nil, for: key); Designs.shared.set(stickers: nil, for: key); dismiss() }.buttonStyle(SoftButtonStyle()) }
            if isGift { Button("Einpacken") { board.letGo(); sending = Parcel(kind: .gift, games: shown.map { [$0.parcelItem] } ?? [], design: draft, stickers: board.stickers) }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction) }
            else { Button("Fertig") { save(); dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction) }
        }
        .asksBeforeLeaving(draft != first || board.stickers != begin || cover != game?.cover, L("Änderungen verwerfen?"), L("Deine Hülle bleibt dann, wie sie war."))
        .sheet(item: $sending) { SendSheet($0) { dismiss() } }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { items in
            for i in items { _ = i.loadObject(ofClass: URL.self) { u, _ in if let u { Task { @MainActor in if side == .front { wear(u) } else { add(u) } } } } }
            return !items.isEmpty
        }
        .picksFile(isPresented: $picking, kinds: ["png", "jpg", "jpeg", "heic", "webp", "gif", "tiff"], title: L("Eigenes Bild")) { add($0) }
        .background { Color.clear.picksFile(isPresented: $choosing, kinds: ["png", "jpg", "jpeg", "heic", "webp", "tiff"], title: L("Eigenes Titelbild")) { wear($0) } }
        .task { if searches, hits.isEmpty { seek() } }
        .onDisappear { search?.cancel(); if !kept { CoverStore.remove(added) } }
        .confirmationDialog("Dieses Bild wegwerfen?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }) {
            Button("Wegwerfen", role: .destructive) { if let r = removing { throwAway(r) } }
        } message: { Text("Es verschwindet auch von den Hüllen, auf denen es klebt. Dein eigenes Bild bleibt, wo es ist.") }
        .onChange(of: side) { board.letGo(); note = nil }
        .task(id: cover) { await fetch() }
        .task(id: "\(cover?.path ?? "") \(mine?.path ?? "") \(draft.code)") { await drawFronts() }
        .task { own = await Task.detached { StickerBook.own() }.value }
        .task(id: "\(draft.code) \(ready) \(artOf?.path ?? "") \(side != .stickers ? Sticker.text(board.stickers) : "-")") { await draw() }
    }

    // MARK: The case

    private func stage(_ high: CGFloat) -> some View {
        let wide = high * 2 / 3, print = draft.style.hasDisc && Designs.shared.shelf.showsDisc ? print : nil
        return ZStack(alignment: .topLeading) {
            DesignStage(picture: side == .stickers ? bare : picture, print: print, design: draft, height: high, still: side == .stickers)
                .simultaneousGesture(TapGesture().onEnded { board.letGo() })
            if side == .stickers { StickerLayer(board: board, wide: wide, high: high) }
        }
        .frame(width: wide * (print == nil ? 1 : 1.36), height: high + 40, alignment: .topLeading)
        .scaleEffect(dropping ? 1.02 : 1).animation(.smooth(duration: 0.2), value: dropping)
    }

    // MARK: Its front

    private var front: some View {
        VStack(alignment: .leading, spacing: 22) {
            part(L("Titelbild"), cover == nil ? L("Vom Spiel") : L("Eigenes Bild")) {
                HStack(alignment: .top, spacing: 18) {
                    pick(L("Vom Spiel"), cover == nil) { cover = nil } label: { CaseFace(image: fronts.game, height: 176, reflects: false) }
                    pick(L("Eigenes Bild"), cover != nil, dims: mine != nil) { if let mine { cover = mine } else { choosing = true } } label: {
                        if mine != nil { CaseFace(image: fronts.own, height: 176, reflects: false) } else {
                            VStack(spacing: 10) { Icon("plus").font(.system(size: 26)); Text("Eigenes Bild").font(.ui(13.5, .medium)) }
                                .frame(width: 117, height: 176).background(.white.opacity(dropping ? 0.2 : 0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            HStack(spacing: 14) {
                Button(mine == nil ? "Bild auswählen …" : "Anderes Bild auswählen …", icon: "photo") { choosing = true }.buttonStyle(SoftButtonStyle())
                Text("Oder zieh eins hierher.").font(.ui(14)).foregroundStyle(QuietStyle())
            }
            net
        }
    }
    /// Pictures of the same game from Steam and Wikipedia, also for games of other stores.
    private var net: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Online suchen").font(.ui(15, .semibold))
            HStack(spacing: 10) {
                PlainTextField(title: L("Name des Spiels"), prompt: L("Name des Spiels"), text: $asked).onSubmit { seek() }
                Button("Suchen", icon: "magnifyingglass") { seek() }.buttonStyle(SoftButtonStyle()).disabled(asked.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ZStack(alignment: .topLeading) {
                if !hits.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) { ForEach(hits) { hit($0) } }.padding(.vertical, 5).padding(.horizontal, 4)
                    }
                    .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).padding(.horizontal, -4)
                    .opacity(seeking ? 0.45 : 1).id(sought).transition(.opacity)
                } else {
                    Text(seeking ? L("Suche läuft …") : sought ?? L("Medium fragt Steam und Wikipedia nach diesem Namen, sonst nichts."))
                        .font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true).transition(.opacity)
                }
            }
            .frame(height: 164, alignment: .topLeading)
        }
    }
    private func hit(_ f: FoundCover) -> some View {
        let on = chosen == f.id && cover != nil && cover == mine, face = faces[f.id]
        return Button { take(f) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.08))
                    if let face { Image(decorative: face, scale: 1).resizable().interpolation(.high).scaledToFill().frame(width: 80, height: 120).allowsHitTesting(false).transition(.opacity) }
                }
                .frame(width: 80, height: 120).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(alignment: .bottomTrailing) { if on { Icon("checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.black).frame(width: 22, height: 22).background(.white, in: Circle()).padding(6).transition(.scale.combined(with: .opacity)) } }
                Text(f.source.rawValue).font(.ui(12)).foregroundStyle(QuietStyle())
            }
            .contentShape(Rectangle()).keyStop(corner: 10, look: .soft)
        }
        .buttonStyle(.plain).disabled(face == nil).help("\(f.title) · \(f.source.rawValue)").accessibilityLabel("\(f.title), \(f.source.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
        .animation(.smooth(duration: 0.2), value: on)
    }
    private func seek() {
        let name = asked
        search?.cancel()
        withAnimation(.smooth(duration: 0.2)) { seeking = true }
        search = Task {
            let (found, answered) = await CoverSearch.find(name)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.25)) {
                hits = found; seeking = false; faces = [:]
                sought = found.isEmpty ? answered ? L("Nichts gefunden. Versuch es mit einem kürzeren Namen.") : L("Gerade kommt keine Antwort. Bist du online?") : name
            }
            // One after another, the closest first: Wikipedia does not like many questions at once.
            for f in found {
                let picture = await CoverSearch.picture(f)
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.25)) { if let picture { faces[f.id] = picture } else { hits.removeAll { $0.id == f.id } } }
            }
            if hits.isEmpty, !found.isEmpty { withAnimation(.smooth(duration: 0.2)) { sought = L("Nichts gefunden. Versuch es mit einem kürzeren Namen.") } }
        }
    }
    private func take(_ f: FoundCover) {
        guard let face = faces[f.id] else { return }
        Haptics.tick(); chosen = f.id
        wear { try CoverSearch.keep(face) }
    }
    private func wear(_ u: URL) { chosen = nil; wear { try CoverStore.add(u) } }
    private func wear(_ make: @escaping @Sendable () throws -> String) {
        guard hasFront else { return }
        Task {
            do {
                let name = try await Task.detached(priority: .userInitiated, operation: make).value
                CoverStore.remove(added); added = name; note = nil
                withAnimation(.smooth(duration: 0.25)) { mine = CoverStore.url(name); cover = mine }
            } catch { say(L("Das Bild konnte nicht gelesen werden.")) }
        }
    }
    private func drawFronts() async {
        guard hasFront, var e = game else { return }
        var made: [CGImage?] = []
        for c in [nil, mine] {
            e.cover = c
            let art = await picture(of: e), name = e.name, d = draft
            made.append(await Task.detached(priority: .userInitiated) { CoverPictures.draw(art, wide: false, name: name, height: 330, design: d) }.value?.cg)
        }
        guard !Task.isCancelled else { return }
        fronts = (made[0], made[1])
    }
    private func picture(of e: CatalogEntry) async -> DecodedImage? {
        let found = await SteamArt.assets(e.art)
        return await ArtworkCache.shared.first(of: found.portrait, .poster)?.image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(DecodedImage.init)
    }

    // MARK: Stickers

    private var tray: some View {
        VStack(alignment: .leading, spacing: 20) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 3), count: 9), alignment: .leading, spacing: 6) {
                ForEach(StickerBook.all, id: \.id) { k in tile(k.id, k.title) }
            }
            .padding(.leading, -5)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Text("Eigene Bilder").font(.ui(15, .semibold))
                    Spacer(minLength: 0)
                    WordSwitch(title: L("Motiv freistellen"), isOn: $cutOut)
                }
                .frame(height: 30)
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        Button { picking = true } label: {
                            Icon("plus").font(.system(size: 17)).frame(width: 50, height: 50).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous)).contentShape(Rectangle()).keyStop(corner: 12)
                        }
                        .buttonStyle(.plain).help(L("Eigenes Bild …")).accessibilityLabel(L("Eigenes Bild …"))
                        if own.isEmpty { Text("Wähle ein Bild, oder zieh es hierher.").font(.ui(14)).foregroundStyle(QuietStyle()).padding(.leading, 8) }
                        ForEach(own, id: \.self) { tile($0, L("Eigenes Bild")) }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            }
            VStack(alignment: .leading, spacing: 8) {
                StickerTools(board: board).padding(.leading, -8)
                Text(board.hint).font(.ui(14)).foregroundStyle(QuietStyle())
            }
        }
    }
    private func tile(_ kind: String, _ title: String) -> some View {
        StickerTile(kind: kind, title: title, remove: StickerBook.isOwn(kind) ? { removing = kind } : nil) { stick(kind) }
    }
    private func stick(_ kind: String) {
        guard board.on.count < Sticker.most else { say(L("Mehr als \(Sticker.most) Sticker passen nicht auf eine Hülle.")); return }
        board.stick(kind); note = nil
    }
    private func add(_ u: URL) {
        let cut = cutOut
        Task {
            do {
                let kind = try await Task.detached(priority: .userInitiated) { try StickerBook.add(u, cutOut: cut) }.value
                withAnimation(.smooth(duration: 0.25)) { own.removeAll { $0 == kind }; own.insert(kind, at: 0); side = .stickers }
                try? await Task.sleep(for: .milliseconds(50))   // changing sides lets go of what was chosen
                stick(kind)
            } catch { say(L("Das Bild konnte nicht gelesen werden.")) }
        }
    }
    private func throwAway(_ kind: String) {
        withAnimation(.smooth(duration: 0.25)) { board.remove(kind); own.removeAll { $0 == kind } }
        StickerBook.remove(kind); Designs.shared.peel(kind)
    }

    // MARK: Its parts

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
    /// A design brings one sticker along: it only goes on where nothing sticks yet.
    private func take(_ d: CaseDesign) {
        let s = Sticker(d.sticker)
        withAnimation(.smooth(duration: 0.3)) { draft = d; draft.sticker = first.sticker }
        if board.on.isEmpty, let s { board.set([s]) }
        note = nil
    }
    private func save() {
        let on = board.stickers, own = hadOwn || on != begin ? on : nil
        if let game {
            let key = Designs.key(game.appID, game.name)
            if draft != first { Designs.shared.set(draft == Designs.shared.common ? nil : draft, for: key) }
            Designs.shared.set(stickers: own, for: key)
            if cover != game.cover { kept = cover != nil && cover == added.map(CoverStore.url); store.wear(kept ? added : nil, on: game) }
        } else { Designs.shared.set(draft); Designs.shared.set(common: own) }
        if let look { Designs.shared.change(look) }
    }

    private func fetch() async {
        let now = cover
        if let e = shown {
            let found = await picture(of: e)
            guard !Task.isCancelled else { return }
            art = found
        }
        artOf = now; ready = true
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
        let picture = art, name = shown?.name ?? "Medium", d = draft, on = board.stickers
        async let round = disc(d)
        let made = await Task.detached(priority: .userInitiated) { CoverPictures.draw(picture, wide: false, name: name, height: 640, design: d, stickers: on) }.value?.cg
        let plain = await Task.detached(priority: .userInitiated) { CoverPictures.draw(picture, wide: false, name: name, height: 640, design: d, stickers: []) }.value?.cg
        let p = await round
        guard !Task.isCancelled else { return }
        self.picture = made; bare = plain; print = p
    }
}

/// One case to look at from all sides.
struct DesignStage: View {
    var picture: CGImage?
    var print: CGImage?
    var design: CaseDesign
    var height: CGFloat
    /// Stands straight: something is being moved on it.
    var still = false
    @State private var at = CGPoint.zero
    @Environment(\.lessMotion) private var lessMotion

    var body: some View {
        let w = height * 2 / 3, lean = lessMotion || still ? .zero : at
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
