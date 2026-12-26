import SwiftUI
import UniformTypeIdentifiers

/// Puts stickers on one game's case: click one and it sticks, drag it where it belongs, pull its handle to turn it and make it larger.
struct StickerSheet: View {
    var entry: CatalogEntry
    var design: CaseDesign
    var done: ([Sticker]?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var board: StickerBoard
    @State private var own: [String] = []
    @State private var bare: CGImage?
    @State private var picking = false
    @State private var dropping = false
    @State private var removing: String?
    @State private var note: String?
    @AppStorage("stickerCutOut") private var cutOut = true
    private let begin: [Sticker]
    private let high: CGFloat = 396
    private var wide: CGFloat { high * 2 / 3 }

    init(entry: CatalogEntry, design: CaseDesign, stickers: [Sticker]?, done: @escaping ([Sticker]?) -> Void) {
        self.entry = entry; self.design = design; self.done = done
        begin = stickers ?? Sticker(design.sticker).map { [$0] } ?? []
        hadOwn = stickers != nil
        _board = State(initialValue: StickerBoard(begin))
    }
    private let hadOwn: Bool

    var body: some View {
        SheetFrame(L("Sticker aufkleben"), subtitle: entry.name, width: 900) {
            HStack(alignment: .top, spacing: 44) {
                stage
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 6), count: 9), alignment: .leading, spacing: 6) {
                        ForEach(StickerBook.all, id: \.id) { k in tile(k.id, k.title) }
                    }
                    .padding(.leading, -5)
                    pictures
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        StickerTools(board: board)
                        Text(board.hint).font(.ui(14)).foregroundStyle(QuietStyle()).padding(.leading, 10)
                    }
                    .padding(.leading, -8)
                }
                .frame(maxWidth: .infinity, minHeight: high, alignment: .leading)
            }
        } footer: {
            if !board.on.isEmpty { Button("Alle abziehen") { board.clear() }.buttonStyle(SoftButtonStyle()) }
            if let note { Text(note).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(2).transition(.opacity) }
            Spacer(minLength: 0)
            Button("Fertig") {
                let all = board.stickers
                done(all == begin && !hadOwn ? nil : all); dismiss()
            }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
        }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { items in
            for i in items { _ = i.loadObject(ofClass: URL.self) { u, _ in if let u { Task { @MainActor in take(u) } } } }
            return !items.isEmpty
        }
        .picksFile(isPresented: $picking, kinds: ["png", "jpg", "jpeg", "heic", "webp", "gif", "tiff"], title: L("Eigenes Bild")) { take($0) }
        .confirmationDialog("Dieses Bild wegwerfen?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }) {
            Button("Wegwerfen", role: .destructive) { if let r = removing { throwAway(r) } }
        } message: { Text("Es verschwindet auch von den Hüllen, auf denen es klebt. Dein eigenes Bild bleibt, wo es ist.") }
        .task {
            own = await Task.detached { StickerBook.own() }.value
            let found = await SteamArt.assets(entry.art), name = entry.name, d = { var d = design; d.sticker = .none; return d }()
            let art = await ArtworkCache.shared.first(of: found.portrait + found.header, .poster)
            let wideArt = art.map { found.header.contains($0.url) } ?? false
            let source = art?.image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(DecodedImage.init)
            bare = await Task.detached(priority: .userInitiated) { CoverPictures.draw(source, wide: wideArt, name: name, height: 420, design: d) }.value?.cg
        }
    }

    // MARK: The case

    private var stage: some View {
        ZStack(alignment: .topLeading) {
            CaseFace(image: bare, height: high, reflects: false).contentShape(Rectangle()).onTapGesture { board.letGo() }
            StickerLayer(board: board, wide: wide, high: high)
        }
        .frame(width: wide, height: high, alignment: .topLeading)
        .scaleEffect(dropping ? 1.03 : 1).animation(.smooth(duration: 0.2), value: dropping)
        .padding(.leading, 6)
    }

    private func stick(_ kind: String) {
        guard board.on.count < Sticker.most else { say(L("Mehr als \(Sticker.most) Sticker passen nicht auf eine Hülle.")); return }
        board.stick(kind); note = nil
    }

    // MARK: What there is

    private func tile(_ kind: String, _ title: String) -> some View {
        StickerTile(kind: kind, title: title, remove: StickerBook.isOwn(kind) ? { removing = kind } : nil) { stick(kind) }
    }

    private var pictures: some View {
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
    }

    private func take(_ u: URL) {
        let cut = cutOut
        Task {
            do {
                let kind = try await Task.detached(priority: .userInitiated) { try StickerBook.add(u, cutOut: cut) }.value
                withAnimation(.smooth(duration: 0.25)) { own.removeAll { $0 == kind }; own.insert(kind, at: 0) }
                stick(kind)
            } catch { say(L("Das Bild konnte nicht gelesen werden.")) }
        }
    }
    private func throwAway(_ kind: String) {
        withAnimation(.smooth(duration: 0.25)) { board.remove(kind); own.removeAll { $0 == kind } }
        StickerBook.remove(kind); Designs.shared.peel(kind)
    }
    private func say(_ text: String) { withAnimation(.smooth(duration: 0.2)) { note = text } }
}

/// What sticks on a case or a package while it is being decorated.
@MainActor @Observable
final class StickerBoard {
    struct Placed: Identifiable { let id = UUID(); var sticker: Sticker; var fresh = false }
    var on: [Placed]
    var chosen: UUID?
    /// Follows the arrow keys until Return is pressed again.
    private(set) var carried = false
    /// Where the next ones go, as long as there is room; how much higher than wide it is.
    private let places: [(Int, Int)], ratio: Double, size: Int

    init(_ all: [Sticker], places: [(Int, Int)] = [(500, 620), (270, 780), (740, 780), (270, 420), (740, 420), (500, 240), (270, 160), (760, 160), (500, 880)], ratio: Double = 1.5, size: Int = 300) {
        on = all.map { Placed(sticker: $0) }; (self.places, self.ratio, self.size) = (places, ratio, size)
    }
    var stickers: [Sticker] { on.map(\.sticker) }
    var index: Int? { on.firstIndex { $0.id == chosen } }
    var hint: String {
        chosen == nil ? on.isEmpty ? L("Klick auf einen Sticker, und er klebt.") : L("Klick auf einen Sticker, um ihn zu ändern.") : carried ? L("Die Pfeiltasten schieben ihn. Enter lässt ihn los.") : L("Zieh ihn, wohin du willst.")
    }

    func choose(_ id: UUID?, carry: Bool = false) {
        withAnimation(.smooth(duration: 0.2)) { chosen = id; carried = carry && id != nil }
        Haptics.tick()
        KeyInput.shared.carried = carried ? { [self] step in
            guard let i = index else { return false }
            let s = on[i].sticker, by = 25, down = Int((25 / ratio).rounded())
            withAnimation(.smooth(duration: 0.12)) {
                on[i].sticker = Sticker(s.kind, x: s.x + (step == .left ? -by : step == .right ? by : 0), y: s.y + (step == .up ? -down : step == .down ? down : 0), size: s.size, turn: s.turn)
            }
            return true
        } : nil
    }
    func tapped(_ id: UUID, byKeys: Bool) { if byKeys, chosen == id, carried { choose(id) } else { choose(id, carry: byKeys) } }
    func letGo() { if chosen != nil { choose(nil) } }

    /// Where there is room yet, a little askew, as by hand.
    func stick(_ kind: String) {
        guard on.count < Sticker.most else { return }
        let free = places.first { p in !on.contains { hypot(Double($0.sticker.x - p.0), Double($0.sticker.y - p.1) * ratio) < 210 } } ?? (Int.random(in: 220...780), Int.random(in: 200...800))
        let p = Placed(sticker: Sticker(kind, x: free.0, y: free.1, size: StickerBook.isOwn(kind) ? size * 7 / 5 : size, turn: Int.random(in: -11...11)), fresh: true)
        on.append(p); choose(p.id); Haptics.thump()
    }
    func change(_ how: (inout Sticker) -> Void) {
        guard let i = index else { return }
        var s = on[i].sticker; how(&s)
        withAnimation(.smooth(duration: 0.16)) { on[i].sticker = Sticker(s.kind, x: s.x, y: s.y, size: s.size, turn: s.turn) }
    }
    func toFront() { if let i = index { let p = on.remove(at: i); on.append(p) } }
    func peel() { if let i = index { Haptics.snap(); withAnimation(.smooth(duration: 0.2)) { _ = on.remove(at: i); choose(nil) } } }
    func remove(_ kind: String) { on.removeAll { $0.sticker.kind == kind }; if index == nil { chosen = nil } }
    func clear() { Haptics.snap(); withAnimation(.smooth(duration: 0.25)) { on = []; choose(nil) } }
    func set(_ all: [Sticker]) { choose(nil); on = all.map { Placed(sticker: $0, fresh: true) } }
}

/// The stickers themselves, to be moved, and the handle of the chosen one.
struct StickerLayer: View {
    @Bindable var board: StickerBoard
    var wide: CGFloat, high: CGFloat
    @Environment(\.lessMotion) private var lessMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach($board.on) { $p in
                    StickerOnCase(sticker: $p.sticker, wide: wide, high: high, chosen: board.chosen == p.id, carried: board.carried && board.chosen == p.id, fresh: p.fresh && !lessMotion) { board.tapped(p.id, byKeys: $0) }
                }
            }
            .frame(width: wide, height: high, alignment: .topLeading)
            if let i = board.index { StickerHandle(sticker: $board.on[i].sticker, wide: wide, high: high) }
        }
        .coordinateSpace(.named("case")).frame(width: wide, height: high, alignment: .topLeading)
        .onDisappear { KeyInput.shared.carried = nil }
    }
}

/// For the chosen one. Always in its place, so nothing jumps.
struct StickerTools: View {
    var board: StickerBoard

    var body: some View {
        HStack(spacing: 4) {
            tool(L("Kleiner"), "minus") { $0.size -= 30 }
            tool(L("Größer"), "plus") { $0.size += 30 }
            tool(L("Nach links drehen"), "arrow.counterclockwise") { $0.turn -= 10 }
            tool(L("Nach rechts drehen"), "arrow.clockwise") { $0.turn += 10 }
            IconButton(title: L("Nach vorn holen"), symbol: "square.stack.3d.up") { board.toFront() }.disabled(board.on.count < 2 || board.chosen == nil)
            IconButton(title: L("Abziehen"), symbol: "trash") { board.peel() }.disabled(board.chosen == nil)
        }
    }
    private func tool(_ title: String, _ icon: String, _ change: @escaping (inout Sticker) -> Void) -> some View {
        IconButton(title: title, symbol: icon) { board.change(change) }.disabled(board.chosen == nil)
    }
}

/// One to pick from.
struct StickerTile: View {
    var kind: String
    var title: String
    var side: CGFloat = 50
    var remove: (() -> Void)?
    var act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            Group { if let p = StickerBook.picture(kind) { Image(decorative: p, scale: 1).resizable().interpolation(.high) } else { Color.clear } }
                .frame(width: side - 4, height: side - 4).scaleEffect(hovering ? 1.12 : 1).rotationEffect(.degrees(hovering ? -5 : 0)).frame(width: side, height: side).contentShape(Rectangle()).keyStop(corner: 12, look: .soft)
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
        .overlay(alignment: .topTrailing) {
            if let remove, hovering {
                Button(action: remove) { Icon("xmark").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18).background(.black.opacity(0.75), in: Circle()).contentShape(Circle()) }
                    .buttonStyle(.plain).help(L("Wegwerfen …")).accessibilityLabel(L("Wegwerfen …")).transition(.opacity)
            }
        }
        .contextMenu { if let remove { Button("Wegwerfen …", action: remove) } }
        .onPointer { hovering = $0 }.animation(.smooth(duration: 0.16), value: hovering)
    }
}

/// One that sticks on the case, to be moved. Lifted while it is chosen: only its shadow tells.
private struct StickerOnCase: View {
    @Binding var sticker: Sticker
    var wide: CGFloat, high: CGFloat
    var chosen: Bool, carried: Bool
    var fresh: Bool
    /// true: with a key or a controller.
    var tap: (Bool) -> Void
    @State private var from: Sticker?
    @State private var landed = false
    @State private var pinch: Sticker?

    var body: some View {
        let d = wide * CGFloat(sticker.size) / 1000, lifted = from != nil || carried
        Group { if let p = StickerBook.picture(sticker.kind) { Image(decorative: p, scale: 1).resizable().interpolation(.high) } else { Color.clear } }
            .frame(width: d, height: d)
            .contentShape(Circle().inset(by: d * 0.02))
            .rotationEffect(.degrees(Double(sticker.turn)))
            .shadow(color: .black.opacity(chosen ? 0.55 : 0.45), radius: lifted ? 14 : chosen ? 8 : 2.5, y: lifted ? 9 : chosen ? 4 : 1.5)
            .scaleEffect(fresh && !landed ? 1.7 : lifted ? 1.06 : 1).opacity(fresh && !landed ? 0 : 1)
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("case"))
                .onChanged { g in
                    if from == nil { if !chosen || carried { tap(false) }; withAnimation(.smooth(duration: 0.15)) { from = sticker } }
                    guard let from else { return }
                    sticker = Sticker(from.kind, x: from.x + Int(g.translation.width / wide * 1000), y: from.y + Int(g.translation.height / high * 1000), size: from.size, turn: from.turn)
                }
                .onEnded { _ in Haptics.thump(); withAnimation(.smooth(duration: 0.2)) { from = nil } })
            .simultaneousGesture(MagnifyGesture().simultaneously(with: RotateGesture())
                .onChanged { g in
                    if pinch == nil { if !chosen { tap(false) }; pinch = sticker }
                    guard let pinch else { return }
                    sticker = Sticker(pinch.kind, x: sticker.x, y: sticker.y, size: Int(Double(pinch.size) * (g.first?.magnification ?? 1)), turn: pinch.turn + Int(g.second?.rotation.degrees ?? 0))
                }
                .onEnded { _ in pinch = nil })
            .onTapGesture { tap(KeyInput.shared.onControl) }
            .background { KeyStopHalo() }
            .position(x: wide * CGFloat(sticker.x) / 1000, y: high * CGFloat(sticker.y) / 1000)
            .onAppear { withAnimation(.spring(duration: 0.34, bounce: 0.25)) { landed = true } }
            .accessibilityLabel(StickerBook.all.first { $0.id == sticker.kind }?.title ?? L("Eigenes Bild")).accessibilityAddTraits(.isButton)
    }
}

/// Makes a sticker reachable with the keys, without a panel wider than the sticker.
private struct KeyStopHalo: View { var body: some View { Color.clear.keyStop(corner: 14, look: .soft) } }

/// At the lower right of the chosen sticker: pull it outwards to make it larger, around to turn it.
private struct StickerHandle: View {
    @Binding var sticker: Sticker
    var wide: CGFloat, high: CGFloat
    @State private var from: (s: Sticker, length: CGFloat, angle: CGFloat)?

    var body: some View {
        let r = wide * CGFloat(sticker.size) / 2000 * 1.16, a = (Double(sticker.turn) + 45) * .pi / 180
        let m = CGPoint(x: wide * CGFloat(sticker.x) / 1000, y: high * CGFloat(sticker.y) / 1000)
        Icon("arrow.clockwise").font(.system(size: 11, weight: .bold)).foregroundStyle(.black).frame(width: 24, height: 24).background(.white, in: Circle())
            .shadow(color: .black.opacity(0.4), radius: 4, y: 1).scaleEffect(from == nil ? 1 : 1.15).contentShape(Circle().inset(by: -6))
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("case"))
                .onChanged { g in
                    if from == nil { from = (sticker, max(12, hypot(g.startLocation.x - m.x, g.startLocation.y - m.y)), atan2(g.startLocation.y - m.y, g.startLocation.x - m.x)) }
                    guard let from else { return }
                    let length = hypot(g.location.x - m.x, g.location.y - m.y), angle = atan2(g.location.y - m.y, g.location.x - m.x)
                    var turn = from.s.turn + Int(((angle - from.angle) * 180 / .pi).rounded())
                    if abs(turn % 90) < 4 { turn -= turn % 90 }   // straight is easy to hit
                    sticker = Sticker(sticker.kind, x: sticker.x, y: sticker.y, size: Int(CGFloat(from.s.size) * length / from.length), turn: turn)
                }
                .onEnded { _ in from = nil; Haptics.tick() })
            .help(L("Größe und Drehung")).accessibilityHidden(true)
            .position(x: m.x + cos(a) * r, y: m.y + sin(a) * r)   // last: what comes after it would lie over the whole case
    }
}
