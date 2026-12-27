import SwiftUI

/// The whole screen for your games, made for a controller on the sofa. The keyboard does the same,
/// so controllers that act as one (the Steam Controller without Steam) work too.
struct BigPictureView: View {
    typealias Shelf = BigShelves.Shelf

    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    /// The keys are on the row on top: where they stand.
    @State private var spot: BigBar.Spot?
    @State private var height: CGFloat = 900
    /// The running game that a second press ends.
    @State private var ending: Game.ID?

    private var shelf: Shelf { nav.big.shelf }
    private var selection: FlowSelection { nav.big.selection }

    private var shelves: [Shelf] {
        var s: [Shelf] = [.recent]
        if store.games.contains(where: \.favorite) || !store.starred.isEmpty { s.append(.favorites) }
        if !store.games.isEmpty { s.append(.library) }
        if !store.steamEntries.isEmpty { s.append(.steam) }
        if !store.picks.isEmpty { s.append(.picks) }
        return s
    }

    private var entries: [CatalogEntry] {
        switch shelf {
        case .recent: store.recentGames
        case .library: store.games(for: .allGames).map(store.entry)
        case .favorites: store.entries(for: .favorites)
        case .steam: store.steamEntries
        case .picks: store.picks
        }
    }

    var body: some View {
        let entries = entries
        VStack(spacing: 0) {
            BigBar(shelves: shelves.map { ($0, title($0)) }, marked: spot) { show($0) }
            Spacer(minLength: 22)
            if entries.isEmpty {
                Text("Deine Spiele fehlen noch").font(.ui(34, .bold)).foregroundStyle(QuietStyle())
            } else {
                BigShowcase(entries: entries, selection: selection, height: min(max((height - 290) / 1.24, 200), 620), hasKeys: spot == nil) { confirm($0) }
                    .padding(.horizontal, -HomeLayout.margin)
                    .id(shelf)
                    .transition(.page)
            }
            Spacer(minLength: 24)
            BigHints(entries: entries, selection: selection, ending: ending != nil) { leaveBar(); press($0) }
        }
        .padding(.horizontal, HomeLayout.margin).padding(.top, 14 + FullScreen.shared.strip).padding(.bottom, 30)
        // The room there is, not what the page takes: covers sized for a television kept it as tall as that on the Mac's own screen.
        .frame(minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onExitCommand { nav.leaveBigPicture() }
        .onAppear {
            PadInput.shared.handler = { press($0) }
            // The last game first, as on the start page.
            if !nav.big.started, let first = store.recentGames.first { nav.big.started = true; selection.leaps = true; selection.id = first.id }
        }
        .onDisappear { PadInput.shared.handler = nil }
        .background { Chosen(selection: selection) { ending = nil } }
        .task(id: ending) { if ending != nil, (try? await Task.sleep(for: .seconds(4))) != nil { ending = nil } }
        // A row that ran empty is gone from the bar: on to the first one.
        .onChange(of: shelves, initial: true) {
            if !shelves.contains(shelf) { show(.recent) }
            if case .shelf(let s) = spot, !shelves.contains(s) { spot = .shelf(shelf) }
        }
    }

    private func title(_ s: Shelf) -> String {
        switch s {
        case .recent: L("Weiterspielen")
        case .library: L("Mediathek")
        case .favorites: L("Favoriten")
        case .steam: "Steam"
        case .picks: L("Für dich")
        }
    }

    private func press(_ p: PadInput.Press) {
        if let at = spot {
            let all = shelves.map(BigBar.Spot.shelf) + BigBar.places.map(BigBar.Spot.place), i = all.firstIndex(of: at) ?? 0
            switch p {
            case .left, .right:
                let n = p == .left ? i - 1 : i + 1
                guard all.indices.contains(n) else { return }
                Haptics.tick(); spot = all[n]
                if case .shelf(let s) = all[n] { show(s) }
            case .confirm:
                leaveBar()
                if case .place(let place) = at { nav.go(place) }
            case .down, .back: leaveBar()
            case .view: break
            case .menu: nav.leaveBigPicture()
            case .previous, .next: leaveBar(); turn(p == .next ? 1 : -1)
            default: break
            }
            return
        }
        let list = entries, i = list.firstIndex { $0.id == selection.id } ?? 0
        switch p {
        case .left: if i > 0 { selection.id = list[i - 1].id }
        case .right: if i + 1 < list.count { selection.id = list[i + 1].id }
        case .up: Haptics.tick(); spot = .shelf(shelf)
        case .down: break
        case .confirm: if list.indices.contains(i) { confirm(list[i]) }
        case .extra:
            guard list.indices.contains(i) else { return }
            guard let id = list[i].gameID, store.isRunning(id) else { nav.open(list[i]); return }
            if ending == id { ending = nil; store.stop(id) } else { Haptics.thump(); ending = id }
        case .back, .menu: nav.leaveBigPicture()
        case .previous, .next: turn(p == .next ? 1 : -1)
        case .mark:
            guard list.indices.contains(i), list[i].owned else { return }
            Haptics.thump()
            let e = list[i]
            // From the row of favourites the next one takes its place.
            if shelf == .favorites { selection.id = list.count > 1 ? list[i + 1 < list.count ? i + 1 : i - 1].id : nil }
            store.toggleFavorite(e)
            if shelf == .favorites, list.count == 1 { show(.recent) }
        case .view, .home: break
        }
    }

    private func leaveBar() { spot = nil }

    /// The shoulder buttons go along the row: through the shelves, then on to the shop and the rest.
    private func turn(_ n: Int) {
        guard let i = shelves.firstIndex(of: shelf) else { return }
        if shelves.indices.contains(i + n) { Haptics.tick(); show(shelves[i + n]) } else if n > 0 { nav.step(1) }
    }

    private func show(_ s: Shelf) {
        guard s != shelf else { return }
        withAnimation(.smooth(duration: 0.4)) { nav.big.show(s) }
    }

    private func confirm(_ e: CatalogEntry) {
        if let id = e.appID, e.runsOnMac { MacGames.shared.bringForward(id); return }
        if let id = e.gameID, store.isRunning(id) || store.launching.contains(id) { return }
        if e.gameID != nil || e.installed { store.play(e); return }
        // Installing starts on the game's page.
        nav.open(e)
    }
}

private struct BigShowcase: View {
    @Environment(LibraryStore.self) private var store
    @Environment(WindowBackdrop.self) private var backdrop
    var entries: [CatalogEntry]
    var selection: FlowSelection
    var height: CGFloat
    var hasKeys = true
    var open: (CatalogEntry) -> Void

    var body: some View {
        let chosen = entries.first { $0.id == selection.id }
        VStack(spacing: 10) {
            CoverFlow(entries: entries, selection: selection, height: height, hasKeys: hasKeys, open: open)
            Text(selection.note ?? chosen?.name ?? " ").font(.ui(46, .bold)).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.identity).padding(.horizontal, 80)
            Text(chosen.map(state) ?? " ").font(.ui(18)).foregroundStyle(QuietStyle()).lineLimit(1)
                .opacity(selection.moving ? 0 : 1)
                .animation(.smooth(duration: 0.25), value: selection.moving)
        }
        .task(id: chosen?.art) { await backdrop.follow(chosen?.art) }
        .task(id: chosen?.gameID) {   // here A plays at once, without the game's page
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            if let id = chosen?.gameID { await store.headStart(id) }
        }
    }

    private func state(_ e: CatalogEntry) -> String {
        if e.runsOnMac || e.gameID.map(store.isRunning) == true { return L("Läuft") }
        if let id = e.gameID, store.launching.contains(id) { return L("Startet …") }
        if let d = store.download(for: e.appID), !d.isUpdate { return d.title }
        return e.gameID != nil || e.installed || !e.owned ? e.detail : e.detail + " · " + L("Nicht installiert")
    }
}

/// Where Big Picture stands: its row of covers and the cover chosen in each.
@MainActor @Observable
final class BigShelves {
    enum Shelf: Hashable { case recent, picks, library, favorites, steam }
    private(set) var shelf: Shelf = .recent
    private(set) var selection = FlowSelection()
    @ObservationIgnored var started = false
    @ObservationIgnored private var remembered: [Shelf: String] = [:]

    func show(_ s: Shelf) {
        remembered[shelf] = selection.id
        shelf = s
        selection = FlowSelection()
        selection.id = remembered[s]
    }
}

/// The one row on top. Left, on the covers: their shelves. Right: Back, the other places as symbols and the clock.
/// The middle stays empty for the camera.
struct BigBar: View {
    enum Spot: Hashable { case shelf(BigShelves.Shelf), place(Place) }
    static let places = Navigation.places.filter { $0 != .home }

    @Environment(Navigation.self) private var nav
    var shelves: [(shelf: BigShelves.Shelf, title: String)] = []
    /// Where the keys stand, in Big Picture itself. Other pages use the panel every control has.
    var marked: Spot?
    var show: (BigShelves.Shelf) -> Void = { _ in }

    var body: some View {
        let onCovers = !shelves.isEmpty
        HStack(spacing: 2) {
            ForEach(shelves, id: \.shelf) { s in
                let here = marked == .shelf(s.shelf)
                Button { Haptics.tick(); show(s.shelf) } label: {
                    Text(s.title).font(.ui(18, .bold)).lineLimit(1).fixedSize()
                        .foregroundStyle(here ? .black : .white.opacity(s.shelf == nav.big.shelf ? 1 : 0.5))
                        .padding(.horizontal, 13).frame(height: 38)
                        .background { if here { Capsule().fill(.white) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).focusable(false)
                .accessibilityAddTraits(s.shelf == nav.big.shelf ? .isSelected : [])
            }
            .padding(.leading, onCovers ? -13 : 0).padding(.trailing, onCovers ? 13 : 0)
            Spacer(minLength: 20)
            if !onCovers {
                BigSymbol(icon: "chevron.left", title: L("Zurück")) { nav.back() }
                BigSymbol(icon: "house", title: L("Spiele")) { nav.home() }
            }
            ForEach(Self.places, id: \.self) { p in
                let on = !onCovers && nav.item == p && !nav.showsPage && !nav.searching
                BigSymbol(icon: Self.symbol(p), title: Self.title(p), marked: marked == .place(p), here: on) { nav.go(p) }
            }
            HStack(spacing: 12) {
                ForEach(ControllerMonitor.shared.pads) { p in
                    if let b = p.battery { Label(b.formatted(.percent.precision(.fractionLength(0))), icon: p.symbol) }
                }
                TimelineView(.everyMinute) { Text($0.date, format: .dateTime.hour().minute()).monospacedDigit() }
            }
            .padding(.leading, 16)
        }
        .frame(height: 38)
        .animation(.smooth(duration: 0.2), value: marked)
        .font(.ui(17, .medium))
    }

    private static func symbol(_ p: Place) -> String {
        switch p {
        case .allGames: "square.grid.2x2"
        case .shop: "storefront"
        case .wishes: "heart"
        case .friends: "person.2"
        case .downloads: "tray.and.arrow.down"
        default: "gearshape"
        }
    }

    private static func title(_ p: Place) -> String {
        switch p {
        case .allGames: L("Alle Spiele")
        case .shop: L("Shop")
        case .wishes: L("Wunschliste")
        case .friends: L("Freunde")
        case .downloads: "Downloads"
        default: L("Einstellungen")
        }
    }
}

/// One place in the bar. Always as wide as the others: its name stands below while it is chosen, so nothing moves.
private struct BigSymbol: View {
    var icon: String
    var title: String
    /// The keys are on it, in Big Picture itself.
    var marked = false
    /// The place one is in.
    var here = false
    var action: () -> Void
    @State private var keyed = false
    @State private var hovering = false

    var body: some View {
        let named = marked || keyed || hovering
        Button { Haptics.tick(); action() } label: {
            Icon(icon).font(.system(size: 18.5))
                .foregroundStyle(marked ? .black : .white.opacity(here || named ? 1 : 0.8))
                .frame(width: 44, height: 38)
                .background { if marked { Capsule().fill(.white) } }
                .contentShape(Capsule())
                .keyStop(corner: here ? KeyStopView.chosenTab : 19, chosen: $keyed)
        }
        .buttonStyle(.plain).focusable(false)
        .onPointer { hovering = $0 }
        .overlay(alignment: .bottom) {
            ZStack {
                if named { Text(title).font(.ui(13, .semibold)).foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 4).fixedSize().transition(.opacity) }
                else if here { Capsule().fill(.white).frame(width: 16, height: 2.5).offset(y: -5).transition(.opacity) }
            }
            .frame(width: 1, height: 18).offset(y: 21).allowsHitTesting(false).accessibilityHidden(true)
        }
        .animation(.smooth(duration: 0.15), value: named)
        .accessibilityLabel(title)
        .accessibilityAddTraits(here ? .isSelected : [])
    }
}

/// One button and what it does, in the words of the controller in your hands.
struct PadHint: View {
    enum Key { case confirm, back, extra, shoulders, menu, stick, rightStick, mark, both }
    var key: Key
    var text: String
    /// Else those of the connected controller.
    var swapped: Bool?
    var style: PadButton.Style?
    /// With it the mouse can press the command too.
    var act: ((PadInput.Press) -> Void)?

    var body: some View {
        let pad = ControllerMonitor.shared.pads.first
        let word = Self.word(key, style: style ?? pad?.style ?? (ControllerMonitor.hasPad ? .xbox : nil), swapped: swapped ?? pad.map { PadInput.shared.swapped.contains($0.name) } ?? false)
        let two = word.split(separator: " ").map(String.init)
        if let act, key == .shoulders, two.count == 2 {
            HStack(spacing: 6) {
                Button { act(.previous) } label: { cap(two[0]) }.accessibilityLabel(L("Vorige Seite"))
                Button { act(.next) } label: { line(two[1]) }.accessibilityLabel(L("Nächste Seite"))
            }
            .buttonStyle(HintButtonStyle()).focusable(false)
        } else if let act, let press = key.press {
            Button { act(press) } label: { line(word) }.buttonStyle(HintButtonStyle()).focusable(false)
        } else { line(word) }
    }

    private func line(_ word: String) -> some View {
        HStack(spacing: 10) { cap(word); Text(text).font(.ui(17, .medium)).foregroundStyle(.white.opacity(0.85)) }
            .accessibilityElement(children: .combine)
    }
    private func cap(_ word: String) -> some View {
        Text(word).font(.system(size: 15, weight: .bold)).foregroundStyle(.black)
            .padding(.horizontal, 10).frame(minWidth: 30, minHeight: 30)
            .background(.white.opacity(0.9), in: Capsule())
    }

    static func word(_ key: Key, style pad: PadButton.Style?, swapped: Bool = false) -> String {
        let sony = pad == .playStation
        return switch swapped && pad != nil ? (key == .confirm ? .back : key == .back ? .confirm : key) : key {
        case .confirm: pad == nil ? "↩" : sony ? "✕" : "A"
        case .back: pad == nil ? "esc" : sony ? "○" : "B"
        case .extra: pad == nil ? L("Leertaste") : sony ? "△" : "Y"
        case .shoulders: sony ? "L1 R1" : "LB RB"
        case .menu: "☰"
        case .stick: L("Stick")
        case .rightStick: L("Rechter Stick")
        case .mark: sony ? "□" : "X"
        case .both: sony ? "Share + Options" : "View + Menu"
        }
    }
}

extension PadHint.Key {
    var press: PadInput.Press? {
        switch self {
        case .confirm: .confirm
        case .back: .back
        case .extra: .extra
        case .mark: .mark
        case .menu: .menu
        case .shoulders, .stick, .rightStick, .both: nil
        }
    }
}

/// Lights up a little under the mouse.
private struct HintButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { Capsule().fill(.white.opacity(configuration.isPressed ? 0.2 : hovering ? 0.12 : 0)).padding(.horizontal, -8).padding(.vertical, -5) }
            .contentShape(Capsule())
            .onPointer { hovering = $0 }
            .animation(.smooth(duration: 0.14), value: hovering)
    }
}

/// Watches the chosen cover on its own, so the page around it is not built anew with every cover that passes.
private struct Chosen: View {
    var selection: FlowSelection
    var changed: () -> Void
    var body: some View { Color.clear.onChange(of: selection.id) { changed() }.accessibilityHidden(true) }
}

private struct BigHints: View {
    @Environment(LibraryStore.self) private var store
    var entries: [CatalogEntry]
    var selection: FlowSelection
    var ending = false
    var act: (PadInput.Press) -> Void

    var body: some View {
        let e = entries.first { $0.id == selection.id }, hasPad = ControllerMonitor.hasPad
        let running = e?.gameID.map(store.isRunning) == true
        HStack(spacing: 30) {
            if running {
                PadHint(key: .extra, text: ending ? L("Zum Beenden noch einmal drücken") : L("Beenden"), act: act)
            } else if let e {
                PadHint(key: .confirm, text: e.gameID != nil || e.installed ? L("Spielen") : L("Zur Spielseite"), act: act)
                if e.gameID != nil || e.installed { PadHint(key: .extra, text: L("Zur Spielseite"), act: act) }
            }
            if hasPad, let e, e.owned { PadHint(key: .mark, text: store.isFavorite(e) ? L("Kein Favorit mehr") : L("Als Favorit merken"), act: act) }
            if hasPad { PadHint(key: .shoulders, text: L("Seite wechseln"), act: act) }
            PadHint(key: .back, text: L("Schließen"), act: act)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The same line under every other page while Big Picture is on.
struct PageHints: View {
    var body: some View {
        let act: (PadInput.Press) -> Void = { PadInput.shared.click($0) }
        let hasPad = ControllerMonitor.hasPad
        HStack(spacing: 30) {
            PadHint(key: .confirm, text: L("Auswählen"), act: act)
            PadHint(key: .back, text: L("Zurück"), act: act)
            if hasPad {
                PadHint(key: .shoulders, text: L("Seite wechseln"), act: act)
                PadHint(key: .menu, text: L("Big Picture schließen"), act: act)
            }
        }
        .frame(maxWidth: .infinity).padding(.top, 14).padding(.bottom, 18)
    }
}
