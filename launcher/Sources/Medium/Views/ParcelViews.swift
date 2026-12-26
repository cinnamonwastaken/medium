import AppKit
import SwiftUI

extension Navigation {
    func share(_ c: GameCollection, _ store: LibraryStore) {
        let games = store.entries(for: .collection(c.id)).map(\.parcelItem)
        guard !games.isEmpty else { store.lastError = L("In dieser Sammlung ist noch kein Spiel."); return }
        sending = Parcel(kind: .list, title: c.name, games: games)
    }
}

/// A few words for a friend; then the disc goes into its sleeve and off as a link or a file.
struct SendSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var parcel: Parcel
    /// On its way: the sleeve is closed.
    @State private var copied = false
    @State private var said: String?
    /// The page that made the gift goes with this one.
    var done: (() -> Void)?

    init(_ parcel: Parcel, done: (() -> Void)? = nil) { _parcel = State(initialValue: parcel); self.done = done }

    private var title: String {
        switch parcel.kind {
        case .game: L("Spiel empfehlen")
        case .list: L("Sammlung teilen")
        case .look: L("Look teilen")
        case .gift: L("Hülle verschenken")
        }
    }
    private var subject: String { parcel.kind == .list || parcel.kind == .look ? parcel.title : parcel.games.first?.name ?? "" }

    var body: some View {
        SheetFrame(title, subtitle: subject, width: 680) {
            HStack(alignment: .center, spacing: 36) {
                DiscMail(parcel: parcel, state: copied ? .sealed : .peeks, side: 196) { EmptyView() }
                    .padding(.top, 64).frame(width: 240, height: 290)
                    .contentShape(Rectangle())
                    .onDrag { (try? parcel.file()).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
                    .help("In einen Chat ziehen")
                VStack(alignment: .leading, spacing: 22) {
                    SheetField(title: parcel.kind == .gift ? L("Deine Widmung") : L("Deine Nachricht")) {
                        TextField("Deine Nachricht", text: $parcel.note, prompt: Text(parcel.kind == .gift ? "Alles Gute zum Geburtstag!" : "Das musst du spielen!"), axis: .vertical)
                            .textFieldStyle(.plain).labelsHidden().lineLimit(3, reservesSpace: true).font(.ui(15))
                            .padding(12).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    SheetField(title: L("Von")) { PlainTextField(title: L("Von"), prompt: L("Dein Name"), text: $parcel.from) }
                    if parcel.kind == .list, parcel.games.count > Parcel.mostGames { Text("Es gehen die ersten \(Parcel.mostGames) Spiele mit.").foregroundStyle(QuietStyle()) }
                }
            }
        } footer: {
            Text(said ?? (parcel.fitsLink ? L("Medium lädt nichts hoch: Alles steckt im Link.") : L("Zu groß für einen Link. Als Datei passt es in jeden Chat.")))
                .foregroundStyle(QuietStyle()).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if copied {
                Button("Fertig") { dismiss(); done?() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            } else if parcel.fitsLink {
                Button("Als Datei …") { save() }.buttonStyle(SoftButtonStyle())
                Button("Link kopieren") { copy() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            } else {
                Button("Als Datei …") { save() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { if parcel.from.isEmpty { parcel.from = store.taste.name } }
        .onChange(of: parcel.note) { if parcel.note.count > Parcel.longNote { parcel.note = String(parcel.note.prefix(Parcel.longNote)) }; copied = false }
        .onChange(of: parcel.from) { copied = false }
        .onChange(of: copied) { if !copied { said = nil } }
    }

    private func copy() {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(parcel.message, forType: .string)
        seal(L("Kopiert. Füge den Link jetzt in einem Chat ein."))
    }
    private func save() {
        let p = NSSavePanel()
        p.nameFieldStringValue = parcel.fileName; p.canCreateDirectories = true
        guard p.runModal() == .OK, let to = p.url else { return }
        do { try Data(parcel.text.utf8).write(to: to, options: .atomic); seal(L("Gespeichert. Schick die Datei deinem Freund.")) } catch { store.lastError = error.localizedDescription }
    }
    private func seal(_ words: String) { Haptics.snap(); withAnimation(.smooth(duration: 0.2)) { said = words; copied = true } }
}

/// What a friend sent: paste it, look at it, take it.
struct ReceiveSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var parcel: Parcel?
    @State private var trouble: String?
    @State private var wishes = false
    @State private var unwrapped = false
    @State private var revealed = false
    @Environment(\.lessMotion) private var lessMotion

    /// text: what arrived by a link or a file.
    init(_ parcel: Parcel? = nil, text: String? = nil) {
        _parcel = State(initialValue: parcel)
        guard let text else { return }
        do throws(Parcel.Trouble) { _parcel = State(initialValue: try Parcel.read(text)) } catch { _trouble = State(initialValue: Self.words(error)) }
    }
    private static func words(_ t: Parcel.Trouble) -> String { t == .broken ? L("Der Link oder die Datei ist nicht vollständig.") : L("Darin steckt nichts von Medium.") }

    var body: some View {
        SheetFrame(parcel.map(title) ?? L("Von einem Freund"), subtitle: parcel.map(subtitle) ?? L("Klick auf den Link in eurem Chat, oder füge ihn hier ein."), width: parcel == nil ? 480 : 620) {
            if let p = parcel { look(p).transition(.opacity) } else {
                VStack(alignment: .leading, spacing: 10) {
                    PlainTextField(title: L("Link"), prompt: L("Link hier einfügen"), text: $text, starts: true)
                    if let trouble { Text(trouble).foregroundStyle(QuietStyle()).transition(.opacity) }
                }
            }
        } footer: {
            if let p = parcel { answers(p) } else {
                Button("Abbrechen") { dismiss() }.buttonStyle(SoftButtonStyle())
                Button("Einfügen") { open(NSPasteboard.general.string(forType: .string) ?? "") }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: text) { if !text.isEmpty { open(text) } }
    }

    private func open(_ s: String) {
        do {
            let p = try Parcel.read(s)
            Haptics.snap()
            withAnimation(.smooth(duration: 0.3)) { parcel = p; trouble = nil }
        } catch {
            withAnimation(.smooth(duration: 0.2)) {
                trouble = Self.words(error)
            }
        }
    }

    private func title(_ p: Parcel) -> String {
        if !revealed { return p.kind == .gift ? L("Ein Geschenk für dich") : L("Eine Disc für dich") }
        return switch p.kind {
        case .game: p.games[0].name
        case .list: p.title
        case .look: p.title.isEmpty ? L("Ein neuer Look") : p.title
        case .gift: L("Eine Hülle für \(p.games[0].name)")
        }
    }
    private func subtitle(_ p: Parcel) -> String {
        let what: String = switch p.kind {
        case .game: L("Eine Empfehlung")
        case .list: p.games.count == 1 ? L("1 Spiel") : L("\(p.games.count) Spiele")
        case .look: L("Ein Look für dein Medium")
        case .gift: L("Nur für dein Regal gemacht")
        }
        return p.from.isEmpty ? what : L("\(what), von \(p.from)")
    }

    private func look(_ p: Parcel) -> some View {
        VStack(spacing: 20) {
            DiscMail(parcel: p, state: unwrapped ? .open : .sealed, goal: goal(p)) { ParcelShow(parcel: p) }
                .frame(width: 440, height: 290).contentShape(Rectangle()).onTapGesture { unwrap() }
            // Its place is kept, so the page does not grow while the disc comes out.
            VStack(spacing: 14) {
                if !p.note.isEmpty { note(p).multilineTextAlignment(.center) }
                if p.kind == .list {
                    let mine = p.games.count { store.mine($0) != nil }, more = p.games.count { store.mine($0) == nil && $0.id != nil }
                    Text(mine == p.games.count ? L("Du hast alle davon.") : mine == 0 ? L("Du hast noch keines davon.") : L("Du hast \(mine) davon.")).foregroundStyle(QuietStyle())
                    if more > 0 { WordSwitch(title: L("Die anderen auf die Wunschliste"), isOn: $wishes) }
                } else if p.kind == .game, store.mine(p.games[0]) != nil { Text("Das hast du schon.").foregroundStyle(QuietStyle()) }
            }
            .opacity(revealed ? 1 : 0).allowsHitTesting(revealed).accessibilityHidden(!revealed)
        }
        .frame(maxWidth: .infinity)
    }
    private func unwrap() {
        guard !unwrapped else { return }
        Haptics.snap(); unwrapped = true
        // Nothing gives away what it is before the disc has turned over.
        Task { if !lessMotion { try? await Task.sleep(for: .seconds(MailPose.shows)); Haptics.thump() }; withAnimation(.smooth(duration: 0.4)) { revealed = true } }
    }
    /// Where the disc goes: beside its case, if that kind has one.
    private func goal(_ p: Parcel) -> (size: CGFloat, x: CGFloat) {
        let d = p.kind == .game ? Designs.shared.of(store.entry(p.games[0])) : p.design ?? CaseDesign(), w = ParcelShow.high * 2 / 3
        return p.kind == .list || !d.style.hasDisc || !(p.shelf ?? Designs.shared.shelf).showsDisc ? (0, 0) : (w * 0.94, w * 0.18)
    }
    private func note(_ p: Parcel) -> some View { Text("„\(p.note)“").font(.ui(18, .semibold)).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private func answers(_ p: Parcel) -> some View {
        if !revealed {
            Button("Auspacken") { unwrap() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction).disabled(unwrapped).opacity(unwrapped ? 0 : 1)
        } else { switch p.kind {
        case .game:
            let i = p.games[0], mine = store.mine(i)
            if mine != nil || i.id != nil { go(L("Ansehen"), first: mine != nil || store.shop.isWished(i.id ?? 0)) { nav.open(store.entry(i)) } }
            if mine == nil, let id = i.id, !store.shop.isWished(id) { go(L("Auf die Wunschliste")) { store.shop.toggleWish(id); nav.go(.wishes) } }
            if mine == nil, i.id == nil { go(L("Fertig")) {} }
        case .list:
            go(L("Sammlung anlegen")) { nav.go(.collection(store.take(list: p, wishes: wishes))) }
        case .look:
            go(L("Nur speichern"), first: false) { save(p) }
            go(L("Look benutzen")) { if let t = save(p) { withAnimation(.smooth(duration: 0.25)) { Designs.shared.use(t) } } }
        case .gift:
            let e = store.entry(p.games[0])
            if e.owned { go(L("Ins Regal stellen")) { keep(p); nav.open(e) } } else {
                let id = e.appID.flatMap { store.shop.isWished($0) ? nil : $0 }
                Text("Die Hülle wartet, bis du das Spiel hast.").foregroundStyle(QuietStyle()).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                if let id { go(L("Auf die Wunschliste"), first: false) { keep(p); store.shop.toggleWish(id) } }
                go(L("Behalten")) { keep(p) }
            }
        } }
    }
    private func keep(_ p: Parcel) { let e = store.entry(p.games[0]), key = Designs.key(e.appID, e.name); Designs.shared.set(p.design, for: key); if let on = p.stickers { Designs.shared.set(stickers: on, for: key) } }
    /// Closes the sheet and does it.
    @ViewBuilder private func go(_ title: String, first: Bool = true, _ act: @escaping () -> Void) -> some View {
        let b = Button(title) { dismiss(); act() }
        if first { b.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction) } else { b.buttonStyle(SoftButtonStyle()) }
    }
    @discardableResult private func save(_ p: Parcel) -> LookTheme? {
        p.design.flatMap { Designs.shared.add(p.title.isEmpty ? L("Neuer Look") : p.title, $0, p.shelf ?? Designs.shared.shelf) }
    }
}

/// What the disc brought, as a picture.
private struct ParcelShow: View {
    static let high: CGFloat = 256
    @Environment(LibraryStore.self) private var store
    var parcel: Parcel

    var body: some View {
        if parcel.kind == .list {
            // A fan: the first game stands in front.
            let some = Array(parcel.games.prefix(5)), step = some.count > 1 ? min(150 / CGFloat(some.count - 1), 52) : 0
            ZStack {
                ForEach(Array(some.enumerated().reversed()), id: \.offset) { n, i in
                    let e = store.entry(i), at = CGFloat(n) - CGFloat(some.count - 1) / 2
                    PosterArt(source: e.art, name: e.name).frame(width: 140, height: 210).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                        .rotationEffect(.degrees(at * 5), anchor: .bottom).offset(x: at * step)
                }
            }
            .accessibilityHidden(true)
        } else {
            let e = parcel.games.first.map { store.entry($0) } ?? store.homeGames.first
            CaseShow(entry: e, design: parcel.design ?? e.map { Designs.shared.of($0) } ?? CaseDesign(), stickers: parcel.stickers ?? (parcel.kind == .game ? e.flatMap { Designs.shared.stickers(of: $0) } : nil), shelf: parcel.shelf, height: Self.high)
        }
    }
}

/// One case with its disc, drawn for this place only.
struct CaseShow: View {
    var entry: CatalogEntry?
    var design: CaseDesign
    var stickers: [Sticker]?
    var shelf: Shelf?
    var height: CGFloat
    @State private var picture: CGImage?
    @State private var print: CGImage?

    var body: some View {
        DesignStage(picture: picture, print: design.style.hasDisc && (shelf ?? Designs.shared.shelf).showsDisc ? print : nil, design: design, height: height)
            .frame(width: height * 2 / 3 * 1.36, height: height)
            .task(id: "\(design.code) \(entry?.id ?? "")") {
                var art: DecodedImage?
                if let entry {
                    let found = await SteamArt.assets(entry.art)
                    art = await ArtworkCache.shared.first(of: found.portrait, .poster)?.image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(DecodedImage.init)
                }
                let a = art, name = entry?.name ?? "Medium", d = design, on = stickers
                let made = await Task.detached(priority: .userInitiated) { CoverPictures.draw(a, wide: false, name: name, height: 360, design: d, stickers: on) }.value?.cg
                let round = if let entry { await DiscPrints.shared.print(entry, d) }
                    else { await Task.detached(priority: .userInitiated) { DiscLayer.printed(art: nil, clean: false, style: d.disc, color: d.color) }.value?.cg }
                guard !Task.isCancelled else { return }
                picture = made; print = round
            }
    }
}

/// A disc from a friend that comes in from outside: a link that was clicked, a file that was opened.
@MainActor @Observable
final class Arrivals {
    static let shared = Arrivals()
    /// Waits until Medium stands and nothing is asked.
    var text: String?

    func take(_ urls: [URL]) {
        for u in urls {
            if u.isFileURL {
                // Read with a limit: a stranger's file may be anything.
                guard let f = try? FileHandle(forReadingFrom: u) else { continue }
                defer { try? f.close() }
                text = String(decoding: (try? f.read(upToCount: Parcel.mostText + 1)) ?? Data(), as: UTF8.self)
            } else if u.scheme?.lowercased() == "medium", u.host()?.lowercased() == "open" { text = u.absoluteString.trimmingCharacters(in: ["/"]) }
        }
        if text != nil { Notices.openWindow?(); NSApp?.activate() }
    }
}
