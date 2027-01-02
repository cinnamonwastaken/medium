import AppKit
import SwiftUI

/// A set of games (library, a store, a collection) as covers, posters or a list. A game's page opens in its place.
struct CatalogView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var item: Place
    @State private var state = CatalogState()
    @State private var last = LastShown()

    var body: some View {
        @Bindable var state = state
        ZStack {
            if let e = shown {
                GameDestination(entry: e)
                    .id(e.id)
                    .transition(.opacity)
                    .onAppear { state.selection.id = e.id }   // back in the catalogue, this one is chosen
            } else {
                CatalogGames(item: item, state: state).geometryGroup().transition(.page)   // moves as one, not poster by poster
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if let b = nav.takeBottleFilter() { state.filter = .bottle(b) } }
        .task {
            if item == .steam || item == .allGames { await store.refreshSteamIfNeeded() }
        }
        .sheet(isPresented: $state.signsIn) { SteamSignInSheet() }
        .sheet(item: $state.collecting) { NewCollectionSheet(entry: $0) }
        .confirmationDialog("„\(state.removing?.name ?? "")“ aus der Mediathek entfernen?",
                            isPresented: Binding(get: { state.removing != nil }, set: { if !$0 { state.removing = nil } }),
                            presenting: state.removing) { game in
            Button("Entfernen", role: .destructive) { store.asParent(store.entry(game)) { store.remove([game.id]) } }
        } message: { _ in
            Text("Die Spieldateien bleiben auf deinem Mac.")
        }
    }

    /// On its way out the page stays what it was: Navigation has moved on by then, and the whole catalogue
    /// was built behind the page that only had to fade.
    private var shown: CatalogEntry? {
        if nav.item == item { last.entry = nav.showsPage ? openEntry : nil }
        return last.entry
    }
    private final class LastShown { var entry: CatalogEntry? }

    /// The game whose page is open, also when a filter hides it from the catalogue.
    private var openEntry: CatalogEntry? {
        if item == .steam {
            guard let id = nav.steamAppID else { return nil }
            if let e = store.steamEntries.first(where: { $0.appID == id }) ?? store.picks.first(where: { $0.appID == id }) { return e }
            if let app = store.steamApp(id) { return store.entry(app) }
            var e = CatalogEntry(SteamApp(appID: id, name: store.shop.items[id]?.name ?? ""), detail: "", installed: false)
            e.owned = false
            return e
        }
        guard let g = store.games.first(where: { $0.id == nav.gameID }) else { return nil }
        return store.entry(g)
    }
}

// MARK: - State

enum CatalogMode: String, CaseIterable {
    case cards, covers, grid, list

    var title: String {
        switch self { case .cards: L("Karten"); case .covers: L("Hüllen"); case .grid: L("Poster"); case .list: L("Liste") }
    }
    /// Several games beside each other, for the arrow keys.
    var isGrid: Bool { self == .cards || self == .grid }
}

private enum CatalogSort: String, CaseIterable {
    case name, lastPlayed, playtime
    var title: String {
        switch self { case .name: "Name"; case .lastPlayed: L("Zuletzt gespielt"); case .playtime: L("Spielzeit") }
    }
}

private enum CatalogFilter: Hashable { case all, recent, favorites, problems, installed, stage(Stage), bottle(Bottle.ID) }

/// What a catalogue remembers while one of its games is open.
@MainActor @Observable
private final class CatalogState {
    var filter: CatalogFilter = .all
    var text = ""
    /// The name filter shows as a field; a click opens it, so it never takes keys by itself.
    var filtering = false
    /// Counts up when the covers should take the keys again.
    var refocus = 0
    var signsIn = false
    var removing: Game?
    var collecting: CatalogEntry?
    /// "Fits my life" and "Speaks my language"; Steam's facts for it, asked when first wanted.
    var comfort = Comfort.Filter()
    var facts: [Int: GameFacts] = [:]
    var asking = false
    var almost = false
    let selection = FlowSelection()
    /// How many posters stand side by side, for the arrow keys.
    @ObservationIgnored var columns = 1
}

/// A game with what the list shows and what sorting needs.
private struct CatalogLine: Identifiable, Equatable {
    var entry: CatalogEntry
    var lastPlayed: Date?
    var minutes: Int
    var id: String { entry.id }
}

// MARK: - The games

/// Header and games. Chosen covers are read only in small views further down: moving through the
/// games never builds the list again.
private struct CatalogGames: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var item: Place
    @Bindable var state: CatalogState

    /// nil until the user picks one.
    @AppStorage("catalogMode") private var chosenMode: CatalogMode?
    @AppStorage("catalogSort") private var chosenSort: CatalogSort?
    @State private var renaming = false
    @State private var filling = false
    @State private var deleting: GameCollection?
    @State private var newName = ""
    private enum Field { case games, filter }
    @FocusState private var focus: Field?
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        let source = source, lines = lines(from: source)
        let mode = chosenMode ?? .cards
        Group {
            if mode == .covers {
                VStack(spacing: 0) {
                    header(lines.count, of: source.count, mode).padding(.horizontal, 40)
                    ZStack {
                        if lines.isEmpty { empty } else {
                            CoversArea(entries: lines.map(\.entry), selection: state.selection) { open($0) } menu: { EntryMenu(entry: $0, state: state) }
                                .id(state.refocus)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.top, 10).padding(.bottom, 18)
            } else {
                scrolling(lines, of: source.count, mode)
            }
        }
        .background { SelectionFollower(selection: state.selection, lines: lines, lights: mode != .covers) }
        .task(id: state.comfort.isOn) {
            guard state.comfort.isOn else { return }
            state.asking = true
            state.facts = await store.pickFacts()
            state.asking = false
        }
        .sheet(isPresented: $state.almost) { AlmostDoneSheet() }
        .sheet(isPresented: $filling) { if let c = collection { FillCollectionSheet(id: c.id) } }
        .collectionRemoval($deleting) { c in nav.home(); store.removeCollection(c.id) }
        .alert("Sammlung umbenennen", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Sichern") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if let c = collection, !name.isEmpty { store.renameCollection(c.id, to: name) }
            }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    // MARK: Which games, in which order

    private var source: [CatalogEntry] {
        if item == .steam { return store.steamEntries }
        // The library is everything the user has, installed or not.
        if item == .allGames, state.filter == .all || state.filter == .installed { return store.allEntries }
        if case .stage(let s) = state.filter { return store.allEntries.filter { store.stage(of: $0) == s } }
        let place: Place = switch state.filter {
        case .recent: .recent
        case .favorites: .favorites
        case .problems: .problems
        case .bottle(let id): .bottle(id)
        case .all, .installed, .stage: item
        }
        return store.entries(for: place)
    }

    /// "Zuletzt gespielt" is an order of its own.
    private var fixedOrder: Bool { item == .recent || state.filter == .recent }
    private var sort: CatalogSort { fixedOrder ? .lastPlayed : chosenSort ?? (item == .steam ? .lastPlayed : .name) }

    private func lines(from source: [CatalogEntry]) -> [CatalogLine] {
        let games = Dictionary(store.games.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let steam = Dictionary(store.steamOwned.map { ($0.appID, $0) }, uniquingKeysWith: { a, _ in a })
        let text = state.text.trimmingCharacters(in: .whitespaces), sort = sort
        let counted = store.countedMinutes
        let comfort = state.comfort, language = comfort.tongue == .off ? 0 : Comfort.ownLanguage
        var list: [CatalogLine] = []
        for e in source {
            if state.filter == .installed, !e.installed { continue }
            if comfort.isOn, !comfort.lets(e.appID.flatMap { state.facts[$0] }, language: language) { continue }
            let game = e.gameID.flatMap { games[$0] }, app = e.appID.flatMap { steam[$0] }
            if !text.isEmpty, !e.name.localizedCaseInsensitiveContains(text), game?.exeName.localizedCaseInsensitiveContains(text) != true { continue }
            list.append(CatalogLine(entry: e, lastPlayed: [game?.lastPlayed, app?.lastPlayed].compactMap(\.self).max(), minutes: max(app?.playtimeMinutes ?? 0, counted[e.playKey] ?? 0)))
        }
        // The page is built anew at every visit, its games seldom change: comparing hundreds of names took some milliseconds each time.
        if let last = Self.last, last.sort == sort, last.from == list { return last.lines }
        let from = list
        list.sort { a, b in
            if sort == .lastPlayed, a.lastPlayed != b.lastPlayed { return (a.lastPlayed ?? .distantPast) > (b.lastPlayed ?? .distantPast) }
            if sort != .name, a.minutes != b.minutes { return a.minutes > b.minutes }
            return a.entry.name.localizedStandardCompare(b.entry.name) == .orderedAscending
        }
        Self.last = (from, sort, list)
        return list
    }
    private static var last: (from: [CatalogLine], sort: CatalogSort, lines: [CatalogLine])?

    // MARK: Posters and list

    private func scrolling(_ lines: [CatalogLine], of all: Int, _ mode: CatalogMode) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(lines.count, of: all, mode)
                    if lines.isEmpty {
                        empty.padding(.top, 90)
                    } else if mode.isGrid {
                        PosterGrid(lines: lines, wide: mode == .cards, state: state, open: open).id(mode)
                    } else {
                        GameTable(lines: lines, inShop: item == .steam, sort: sort, state: state, open: open) { if !fixedOrder { chosenSort = $0 } }
                    }
                }
                .padding(.horizontal, 40).padding(.top, 10).padding(.bottom, 40)
            }
            .scrollEdgeEffectHidden(true, for: .top)   // softEdges dissolves the top
            .softEdges(top: 64, bottom: 28)
            .focusable().focusEffectDisabled().focused($focus, equals: .games)
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .home, .end, .pageUp, .pageDown]) { press in
                guard focus != .filter, !lines.isEmpty else { return .ignored }
                let across = mode.isGrid ? max(state.columns, 1) : 1
                switch press.key {
                case .upArrow where (lines.firstIndex { $0.id == state.selection.id } ?? 0) < across: return .ignored   // on to the bar
                case .upArrow: move(-across, across, lines, proxy)
                case .downArrow: move(across, across, lines, proxy)
                case .pageUp: move(-across * (mode.isGrid ? 2 : 8), across, lines, proxy)
                case .pageDown: move(across * (mode.isGrid ? 2 : 8), across, lines, proxy)
                case .leftArrow where mode.isGrid: move(-1, across, lines, proxy)
                case .rightArrow where mode.isGrid: move(1, across, lines, proxy)
                case .home: choose(0, lines, proxy)
                case .end: choose(lines.count - 1, lines, proxy)
                case .return:
                    guard let l = lines.first(where: { $0.id == state.selection.id }) else { return .ignored }
                    open(l.entry)
                default: return .ignored
                }
                return .handled
            }
            .onAppear {
                focus = .games
                if let id = state.selection.id { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func open(_ e: CatalogEntry) {
        state.selection.id = e.id
        // Never installed: its page belongs to its store.
        if e.gameID == nil, item != .steam { nav.open(e) } else { nav.open(e, in: item) }
    }

    /// `across`: games in one row. Up and down keep the column; past the end of a short last row, its last game.
    private func move(_ step: Int, _ across: Int, _ lines: [CatalogLine], _ proxy: ScrollViewProxy) {
        guard let i = lines.firstIndex(where: { $0.id == state.selection.id }) else { choose(0, lines, proxy); return }
        var target = i + step
        if abs(step) >= across, across > 1 || abs(step) > 1 {
            if target < 0 { target = i % across }
            if target >= lines.count { target = i / across == (lines.count - 1) / across ? i : lines.count - 1 }
        }
        choose(target, lines, proxy)
    }

    private func choose(_ i: Int, _ lines: [CatalogLine], _ proxy: ScrollViewProxy) {
        guard lines.indices.contains(i) else { return }
        state.selection.id = lines[i].id
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { proxy.scrollTo(lines[i].id, anchor: .center) }
    }

    // MARK: Header

    private var collection: GameCollection? {
        if case .collection(let id) = item { store.collections.first { $0.id == id } } else { nil }
    }

    private var title: String {
        switch item {
        case .steam: "Steam"
        case .favorites: L("Favoriten")
        case .recent: L("Zuletzt gespielt")
        case .problems: L("Probleme")
        case .bottle(let id): store.bottle(id)?.name ?? L("Mediathek")
        case .collection: collection?.name ?? L("Sammlung")
        default: L("Mediathek")
        }
    }

    private var connected: Bool { item != .steam || ((SteamAuth.isSignedIn || Keychain.exists()) && !store.steamSignInExpired) }
    private var loading: Bool { item == .steam && store.steamLoading }
    private var problem: String? { item == .steam && connected ? store.steamError : nil }

    private func subtitle(_ n: Int) -> String {
        if loading, n == 0 { return L("Wird geladen …") }
        let games = n == 1 ? L("1 Spiel") : L("\(n) Spiele")
        return item == .steam && problem != nil && !store.steamOwned.isEmpty ? L("Offline · \(games)") : games
    }

    private func header(_ shown: Int, of all: Int, _ mode: CatalogMode) -> some View {
        let signedOut = !connected && all == 0   // nothing to count or filter yet
        return VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: title, subtitle: signedOut ? "" : subtitle(shown)) { actions }
            if !signedOut {
                HStack(spacing: 22) {
                    ScrollView(.horizontal) { words }.scrollIndicators(.never).scrollClipDisabled()
                        // Runs out softly before the menu when a small window or large text leaves too little room.
                        .mask {
                            HStack(spacing: 0) {
                                Color.black.padding(.leading, -20)
                                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                            }
                            .padding(.vertical, -12)
                        }
                    if state.filtering { nameFilter }
                    sortAndFilter(names: all > 12)
                    ChoiceChips(selection: Binding { mode } set: { m in withAnimation(.smooth(duration: 0.35)) { chosenMode = m } },
                                choices: CatalogMode.allCases.map { ($0, $0.title) })
                        .fixedSize().accessibilityElement(children: .contain).accessibilityLabel("Ansicht")
                }
                .frame(height: 30)
            }
            if !filters.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(filters.joined(separator: " · ")).font(.ui(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                        Button("Zurücksetzen") { state.comfort = .init(); if !isWord(state.filter) { state.filter = .all } }.buttonStyle(WordButtonStyle()).font(.ui(14)).fixedSize()
                    }
                    if state.comfort.isOn {
                        Text(state.asking ? L("Medium fragt Steam nach deinen Spielen …") : L("Nur Spiele, bei denen Steam das angibt. Spiele ohne Angaben fehlen."))
                            .font(.ui(13.5)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if all > 0 { notice }
        }
    }

    @ViewBuilder private var actions: some View {
        if loading {
            ProgressView().controlSize(.small).frame(width: 34, height: 34).accessibilityLabel("Wird geladen …")
        } else if item == .steam, connected {
            IconButton(title: L("Spieleliste neu laden"), symbol: "arrow.clockwise") { reload() }
        } else if let c = collection {
            if c.rule == nil { Button("Spiele auswählen", icon: "plus") { filling = true }.buttonStyle(SoftButtonStyle()) }
            ArtCircleMenu(title: L("Sammlung bearbeiten"), systemImage: "ellipsis", items: [
                ArtMenuItem(title: L("Umbenennen …")) { newName = c.name; renaming = true },
                ArtMenuItem(title: L("Teilen …")) { nav.share(c, store) },
                ArtMenuItem(title: L("Sammlung löschen …")) { deleting = c },
            ].filter { !store.family.isOn || $0.title != L("Teilen …") })
        } else if item == .allGames {
            if !store.almostDone.isEmpty, !store.family.isOn { IconButton(title: L("Fast geschafft"), symbol: "trophy") { state.almost = true } }
            IconButton(title: L("Eine Windows-.exe zur Mediathek hinzufügen (⌘O)"), symbol: "plus") { nav.showAddGame = true }
        }
    }

    private func reload() {
        Task { await store.refreshSteam() }
    }

    private func connect() {
        state.signsIn = true
    }

    /// Above a list that shows but may be old or incomplete.
    @ViewBuilder private var notice: some View {
        if !connected || (item == .allGames && store.steamSignInExpired) {
            note(store.steamSignInExpired ? L("Die Anmeldung ist abgelaufen.") : L("Melde dich an, um alle deine Spiele zu sehen."),
                 warns: false, L("Anmelden"), connect)
        }
    }

    private func note(_ text: String, warns: Bool, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if warns { Icon("exclamationmark.triangle").foregroundStyle(.white).accessibilityHidden(true) }
            Text(text).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
            Button(button, action: action).buttonStyle(WordButtonStyle(chosen: true)).fontWeight(.semibold)
        }
        .font(.ui(14))
    }

    private var words: some View {
        HStack(spacing: 20) {
            if item == .steam {
                word(L("Alle"), .all); word(L("Installiert"), .installed)
            } else if item == .allGames {
                word(L("Alle"), .all); word(L("Installiert"), .installed)
                word(L("Favoriten"), .favorites)
            }
        }
        .frame(height: 30)
    }

    private func word(_ title: String, _ f: CatalogFilter) -> some View {
        Button { state.filter = f } label: { Text(title).font(.ui(15, .semibold)).fixedSize().contentShape(Rectangle()) }
            .buttonStyle(WordButtonStyle(chosen: state.filter == f))
            .accessibilityAddTraits(state.filter == f ? .isSelected : [])
    }

    private var nameFilter: some View {
        HStack(spacing: 6) {
            TextField("Nach Name filtern", text: $state.text)
                .textFieldStyle(.plain).font(.ui(14)).frame(width: 150)
                .focused($focus, equals: .filter)
                .onSubmit { state.selection.id = nil; leaveFilter() }
                .onExitCommand { state.text = ""; state.filtering = false; leaveFilter() }
            Button { state.text = ""; state.filtering = false; leaveFilter() } label: {
                Icon("xmark").font(.system(size: 11, weight: .semibold)).frame(width: 20, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(WordButtonStyle()).accessibilityLabel("Filter löschen").help("Filter löschen")
        }
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.25)).frame(height: 1) }
    }

    private func leaveFilter() {
        focus = .games
        state.refocus += 1
    }

    /// The three that stand as words; everything rarer is in the menu and shows as a line while it is on.
    private func isWord(_ f: CatalogFilter) -> Bool { f == .all || f == .installed || f == .favorites }

    private var filters: [String] {
        var out: [String] = []
        switch state.filter {
        case .stage(let s): out.append(s.title)
        case .recent: out.append(L("Zuletzt gespielt"))
        case .problems: out.append(L("Probleme"))
        case .bottle(let id): out.append(store.bottle(id)?.name ?? "")
        case .all, .installed, .favorites: break
        }
        out += Comfort.main.filter(state.comfort.features.contains).map(\.title)
        switch state.comfort.tongue { case .off: break; case .any: out.append(L("In meiner Sprache")); case .voices: out.append(L("Mit Sprachausgabe")) }
        return out
    }

    /// Only what has games.
    private var groups: [(title: String, filter: CatalogFilter)] {
        guard item == .allGames else { return [] }
        var out = Stage.allCases.filter { s in state.filter == .stage(s) || store.stages.contains { $0.value == s.rawValue && store.entry(playKey: $0.key) != nil } }.map { ($0.title, CatalogFilter.stage($0)) }
        if state.filter == .problems || !store.games(for: .problems).isEmpty { out.append((L("Probleme"), .problems)) }
        if store.bottles.count > 1 { out += store.bottles.map { ($0.name, .bottle($0.id)) } }
        return out
    }

    @ViewBuilder private func sortAndFilter(names: Bool) -> some View {
        let comfort = item == .allGames || item == .steam, groups = groups
        if !fixedOrder || comfort || names {
            Menu {
                if !fixedOrder {
                    Picker("Sortieren", selection: Binding(get: { sort }, set: { chosenSort = $0 })) {
                        ForEach(CatalogSort.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
                if !groups.isEmpty {
                    Section("Nur zeigen") {
                        ForEach(groups, id: \.filter) { g in
                            Toggle(g.title, isOn: Binding { state.filter == g.filter } set: { state.filter = $0 ? g.filter : .all })
                        }
                    }
                }
                if comfort {
                    Section("Passt zu mir") {
                        ForEach(Comfort.main, id: \.self) { f in
                            Toggle(f.title, isOn: Binding { state.comfort.features.contains(f) } set: { on in
                                if on { state.comfort.features.insert(f) } else { state.comfort.features.remove(f) }
                            })
                        }
                    }
                    Picker("Sprache", selection: $state.comfort.tongue) {
                        Text("Egal").tag(Comfort.Filter.Tongue.off)
                        Text("In meiner Sprache").tag(Comfort.Filter.Tongue.any)
                        Text("Mit Sprachausgabe").tag(Comfort.Filter.Tongue.voices)
                    }
                    .pickerStyle(.inline)
                }
                if names {
                    Divider()
                    Button("Nach Name filtern") { state.filtering = true; Task { focus = .filter } }   // once the field is there
                }
            } label: {
                HStack(spacing: 5) {
                    Text(comfort || names ? L("Sortieren & Filtern") : L("Sortieren")).font(.ui(14))
                    Icon("chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(WordButtonStyle(chosen: !filters.isEmpty)).menuIndicator(.hidden).fixedSize()
        }
    }

    // MARK: Nothing to show

    private var empty: some View {
        let look = emptyLook
        return VStack(spacing: 10) {
            if loading || state.asking {
                ProgressView().controlSize(.small)
                Text("Wird geladen …").foregroundStyle(QuietStyle())
            } else {
                EmptyIcon(!state.text.isEmpty ? "magnifyingglass" : item == .favorites || state.filter == .favorites ? "star" : "gamecontroller").padding(.bottom, 4)
                Text(look.title).font(.ui(20, .bold))
                Text(look.text).font(.ui(14)).foregroundStyle(QuietStyle()).multilineTextAlignment(.center).frame(maxWidth: 380)
                if let button = look.button {
                    Button(button, action: look.action).buttonStyle(PrimaryCapsuleButtonStyle()).padding(.top, 10)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private struct EmptyLook { var title: String; var text: String; var button: String? = nil; var action: () -> Void = {} }

    private var emptyLook: EmptyLook {
        if state.comfort.isOn { return EmptyLook(title: L("Nichts gefunden"), text: L("Mit diesen Filtern gibt es nichts."), button: L("Filter zurücksetzen")) { state.comfort = .init() } }
        if case .stage = state.filter { return EmptyLook(title: L("Nichts gefunden"), text: L("Hier ist kein Spiel markiert.")) }
        if !state.text.isEmpty { return EmptyLook(title: L("Nichts gefunden"), text: L("Kein Spiel heißt so ähnlich wie „\(state.text)“.")) }
        if state.filter == .installed { return EmptyLook(title: L("Noch nichts installiert"), text: L("Installiere ein Spiel, dann erscheint es hier.")) }
        if item == .steam {
            if !connected {
                return EmptyLook(title: L("Steam verbinden"), text: L("Melde dich mit der Steam-App auf deinem Handy an. Medium zeigt dann alle deine Spiele."), button: L("Anmelden"), action: connect)
            }
            if let problem { return EmptyLook(title: L("Deine Spiele konnten nicht geladen werden"), text: problem, button: L("Erneut versuchen"), action: reload) }
            return EmptyLook(title: L("Noch keine Spiele"), text: L("Steam meldet für dein Konto keine Windows-Spiele."))
        }
        if let collection { return EmptyLook(title: L("Leere Sammlung"), text: collection.rule?.explanation ?? L("Wähle die Spiele aus, die hineingehören."), button: collection.rule == nil ? L("Spiele auswählen") : nil) { filling = true } }
        if item == .favorites || state.filter == .favorites { return EmptyLook(title: L("Keine Favoriten"), text: L("Markiere ein Spiel als Favorit, damit es hier erscheint.")) }
        if fixedOrder { return EmptyLook(title: L("Noch nichts gespielt"), text: L("Gestartete Spiele erscheinen hier.")) }
        if item == .problems || state.filter == .problems { return EmptyLook(title: L("Keine Probleme"), text: L("Spiele, die nicht starten, erscheinen hier.")) }
        return EmptyLook(title: L("Noch keine Spiele"), text: L("Füge eine Windows-.exe hinzu oder übernimm Spiele aus Steam."), button: L("Spiel hinzufügen …")) { nav.showAddGame = true }
    }
}

/// Words and plain symbols you can choose: white when chosen, else dimmed until the pointer is there.
struct WordButtonStyle: ButtonStyle {
    var chosen = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(chosen ? 1 : hovering ? 0.85 : 0.5))
            .padding(.horizontal, 8).padding(.vertical, 5).keyStop(corner: 8).padding(.horizontal, -8).padding(.vertical, -5)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onPointer { hovering = $0 }
            .animation(.smooth(duration: 0.15), value: hovering)
    }
}

// MARK: - Covers

/// Cover Flow as large as the space below the header allows. Measured here, so that resizing the
/// window does not build the list again.
private struct CoversArea<Menu: View>: View {
    var entries: [CatalogEntry]
    var selection: FlowSelection
    var open: (CatalogEntry) -> Void
    @ViewBuilder var menu: (CatalogEntry) -> Menu
    @State private var space = PageSize.height - 170

    var body: some View {
        // The stage is 1.24 covers high; name, facts and buttons need about 130 points below it.
        GameShowcase(entries: entries, selection: selection, height: min(max((space - 130) / 1.24, 200), 600), open: open, menu: menu)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { space = $0 }
    }
}

// MARK: - Posters

/// Posters, or wide cards as in the shop.
private struct PosterGrid: View {
    var lines: [CatalogLine]
    var wide: Bool
    var state: CatalogState
    var open: (CatalogEntry) -> Void
    @State private var columns: Int
    /// What the last grid of each kind had, so the next one is right in its first frame.
    private static var last = [true: 4, false: 6]
    private static let gap: CGFloat = 22

    init(lines: [CatalogLine], wide: Bool, state: CatalogState, open: @escaping (CatalogEntry) -> Void) {
        self.lines = lines; self.wide = wide; self.state = state; self.open = open
        _columns = State(initialValue: Self.last[wide] ?? 4)
    }

    var body: some View {
        let wide = wide
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap, alignment: .top), count: columns), spacing: 26) {
            ForEach(lines) { l in
                PosterCell(entry: l.entry, note: wide ? Self.note(l) : nil, selection: state.selection, open: open)
                    .contextMenu { EntryMenu(entry: l.entry, state: state) }
            }
        }
        // Counts only: the grid is laid out again when a column fits more or less, not for every point.
        .onGeometryChange(for: Int.self) { Self.columns(in: $0.size.width, wide: wide) } action: { columns = $0; Self.last[wide] = $0; state.columns = $0 }
        .onAppear { state.columns = columns }
    }

    private static func note(_ l: CatalogLine) -> String {
        let parts = [l.entry.installed ? L("Installiert") : nil, l.minutes > 0 ? playtimeText(l.minutes) : nil].compactMap(\.self)
        return parts.isEmpty ? L("Noch nicht gespielt") : parts.joined(separator: " · ")
    }

    private nonisolated static func columns(in width: CGFloat, wide: Bool) -> Int {
        let cover = wide ? min(max(width / 5.5, 220), 330) : min(max(width / 8, 146), 230), gap: CGFloat = 22
        return max(2, Int((width + gap) / (cover + gap)))
    }
}

private struct PosterCell: View {
    var entry: CatalogEntry
    /// The second line of a wide card; nil = a poster.
    var note: String?
    var selection: FlowSelection
    var open: (CatalogEntry) -> Void
    @State private var hovering = false
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button { open(entry) } label: {
            VStack(alignment: .leading, spacing: 9) {
                Color.clear.aspectRatio(note == nil ? 2 / 3 : 460 / 215, contentMode: .fit)
                    .overlay {
                        if note == nil { PosterArt(source: entry.art, name: entry.name) }
                        else { SteamArtImage(source: entry.art).overlay { if entry.art.isEmpty { Icon("gamecontroller").font(.system(size: 26)).foregroundStyle(.white.opacity(0.7)) } } }
                    }
                    .juniorLock(entry)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.12)) }
                    .scaleEffect(hovering && !reduceMotion ? 1.025 : 1)
                    .modifier(ChosenGrows(id: entry.id, selection: selection))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        ChosenName(name: entry.name, id: entry.id, selection: selection, hovering: hovering).font(.ui(note == nil ? 13 : 15, .semibold))
                        Spacer(minLength: 0)
                        EntryMark(entry: entry)
                    }
                    if let note { Text(note).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(1) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onPointer { h in withAnimation(.smooth(duration: 0.18)) { hovering = h } }
        .help(entry.name)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.name)
    }
}

/// Alone in reading the choice, like `ChosenGrows`.
private struct ChosenName: View {
    var name: String
    var id: String
    var selection: FlowSelection
    var hovering: Bool
    var body: some View { GlidingName(name, on: hovering || selection.id == id) }
}

/// The game the arrow keys are on stands out by its size. Alone in reading the choice, so a step redraws no posters.
private struct ChosenGrows: ViewModifier {
    var id: String
    var selection: FlowSelection
    func body(content: Content) -> some View {
        let on = selection.id == id
        content.scaleEffect(on ? 1.07 : 1).shadow(color: .black.opacity(on ? 0.45 : 0), radius: 14, y: 8)
            .animation(.smooth(duration: 0.2), value: on)
    }
}

// MARK: - List

private struct GameTable: View {
    var lines: [CatalogLine]
    var inShop: Bool
    var sort: CatalogSort
    var state: CatalogState
    var open: (CatalogEntry) -> Void
    var setSort: (CatalogSort) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                column(.name).frame(maxWidth: .infinity, alignment: .leading)
                column(.lastPlayed).frame(width: Self.played, alignment: .leading)
                column(.playtime).frame(width: Self.time, alignment: .trailing)
                Text(inShop ? "Status" : "Quelle").foregroundStyle(.white.opacity(0.5)).padding(.leading, 18).frame(width: Self.place + 18, alignment: .leading)
            }
            .font(.ui(13)).padding(.horizontal, 10).padding(.bottom, 8)
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
            LazyVStack(spacing: 0) {
                ForEach(lines) { l in
                    TableRow(line: l, inShop: inShop, selection: state.selection, open: open)
                        .contextMenu { EntryMenu(entry: l.entry, state: state) }
                }
            }
        }
    }

    static let played: CGFloat = 150, time: CGFloat = 80, place: CGFloat = 130

    private func column(_ s: CatalogSort) -> some View {
        Button { setSort(s) } label: { Text(s.title).contentShape(Rectangle()) }
            .buttonStyle(WordButtonStyle(chosen: s == sort))
            .accessibilityAddTraits(s == sort ? .isSelected : [])
    }
}

private struct TableRow: View {
    var line: CatalogLine
    var inShop: Bool
    var selection: FlowSelection
    var open: (CatalogEntry) -> Void
    @State private var hovering = false

    var body: some View {
        let e = line.entry
        Button { open(e) } label: {
            HStack(spacing: 16) {
                HStack(spacing: 14) {
                    SteamArtImage(source: e.art)
                        .overlay { if e.art.isEmpty { Icon("gamecontroller").foregroundStyle(.white) } }
                        .frame(width: 92, height: 43)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    ChosenName(name: e.name, id: e.id, selection: selection, hovering: hovering).font(.ui(15, .semibold))
                    EntryMark(entry: e)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(line.lastPlayed?.formatted(.relative(presentation: .named)) ?? "–").frame(width: GameTable.played, alignment: .leading)
                Text(line.minutes > 0 ? playtimeText(line.minutes) : "–").monospacedDigit().frame(width: GameTable.time, alignment: .trailing)
                Text(place).padding(.leading, 18).frame(width: GameTable.place + 18, alignment: .leading)
            }
            .font(.ui(14)).foregroundStyle(QuietStyle()).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 59)
            .background { RowLight(id: e.id, selection: selection, hovering: hovering) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onPointer { hovering = $0 }
        .accessibilityElement(children: .combine)
    }

    private var place: String {
        let e = line.entry
        if inShop { return e.installed ? L("Installiert") : L("Nicht installiert") }
        return e.appID == nil ? L("Selbst hinzugefügt") : "Steam"
    }
}

private struct RowLight: View {
    var id: String
    var selection: FlowSelection
    var hovering: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(selection.id == id ? 0.14 : hovering ? 0.07 : 0)).padding(.vertical, 1)
    }
}

// MARK: - Shared parts

/// One sign next to a name: loading, running, a problem, a favourite. Colour only for a real warning.
private struct EntryMark: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    /// Its download has just ended.
    @State private var finished = false

    var body: some View {
        let game = entry.gameID.flatMap { id in store.games.first { $0.id == id } }
        let loading = store.download(for: entry.appID)
        ZStack {
            if let d = loading { ProgressRing(fraction: d.fraction) } else if finished { RingToTick() } else { mark(game) }
        }
        .onChange(of: loading == nil) {
            // Gone from the list may also mean cancelled.
            guard loading == nil, let id = entry.appID, store.finishedDownloads.contains(id) else { return }
            finished = true
            Task { try? await Task.sleep(for: .seconds(RingToTick.stays)); finished = false }
        }
    }

    @ViewBuilder private func mark(_ game: Game?) -> some View {
        if let game, store.isRunning(game.id) {
            symbol("play.fill", .white, L("Läuft"))
        } else if let lock = store.lock(entry) {
            symbol("lock.fill", .white, lock.title)
        } else if case .failed? = game?.lastResult {
            symbol("exclamationmark.triangle", .orange, L("Letzter Start fehlgeschlagen"))
        } else if let game, store.ranHot.contains(game.id) {
            symbol("thermometer.high", .orange, L("Der Mac wurde beim Spielen sehr warm"))
        } else if store.isFavorite(entry) {
            symbol("star.fill", .white.opacity(0.6), L("Favorit"))
        }
    }

    private func symbol(_ name: String, _ color: Color, _ label: String) -> some View {
        Icon(name).font(.system(size: 11, weight: .medium)).foregroundStyle(color).accessibilityLabel(label).help(label)
    }
}

/// The right-click menu of a game, wherever the catalogue shows it.
private struct EntryMenu: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var entry: CatalogEntry
    var state: CatalogState

    var body: some View {
        if entry.gameID != nil || entry.installed {
            Button("Spielen") { store.play(entry) }.disabled(entry.gameID.map { store.isRunning($0) || store.launching.contains($0) } ?? false)
        }
        Button("Zur Spielseite") { nav.open(entry) }
        if entry.owned {
            Divider()
            Button(store.isFavorite(entry) ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") { store.toggleFavorite(entry) }
            CollectionMenu(entry: entry) { state.collecting = entry }
            StageMenu(entry: entry)
        }
        if !store.family.isOn, let g = store.games.first(where: { $0.id == entry.gameID }) {
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: g.exePath)]) }
        }
        if let app = entry.appID.flatMap(store.steamApp) {
            Button("Im Steam-Shop öffnen") { NSWorkspace.shared.open(app.storeURL) }
        }
        if let g = store.games.first(where: { $0.id == entry.gameID }) {
            Divider()
            Button("Aus Mediathek entfernen …", role: .destructive) { state.removing = g }
        }
    }
}

/// Tells the rest of the app (menu bar) which game is chosen, once it has been for a moment, and lights
/// the window in its art where no Cover Flow does.
private struct SelectionFollower: View {
    @Environment(Navigation.self) private var nav
    @Environment(WindowBackdrop.self) private var backdrop
    var selection: FlowSelection
    var lines: [CatalogLine]
    var lights: Bool

    var body: some View {
        let chosen = lines.first { $0.id == selection.id }?.entry
        Color.clear
            .task(id: chosen?.id) {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                if let chosen { nav.select(chosen) }
            }
            .task(id: lights ? (chosen ?? lines.first?.entry)?.art : nil) {
                if lights { await backdrop.follow((chosen ?? lines.first?.entry)?.art) }
            }
    }
}

/// A game's page: the library's when it is there, else its store's.
private struct GameDestination: View {
    var entry: CatalogEntry
    @Environment(LibraryStore.self) private var store

    var body: some View {
        if let id = entry.gameID {
            GameDetailView(gameID: id)
        } else if !entry.owned, entry.appID != nil {
            SteamSuggestionView(entry: entry)
        } else if let id = entry.appID {
            SteamDetailView(app: store.steamApp(id) ?? SteamApp(appID: id, name: entry.name))
        }
    }
}

/// A plain symbol button; a soft circle shows under the pointer.
struct IconButton: View {
    var title: String
    var symbol: String
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Icon(symbol).font(.system(size: 15, weight: .medium)).frame(width: 34, height: 34)
                .foregroundStyle(.white.opacity(!isEnabled ? 0.3 : hovering ? 1 : 0.75))
                .background(.white.opacity(hovering && isEnabled ? 0.12 : 0), in: Circle()).contentShape(Circle()).keyStop()
        }
        .buttonStyle(.plain)
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
        .accessibilityLabel(title)
        .help(title)
    }
}

struct SteamSignInSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Text("Bei Steam anmelden").font(.ui(20, .bold))
            SteamSignInView {
                dismiss()
                Task { await store.refreshSteam() }
            }
            Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(32)
    }
}
