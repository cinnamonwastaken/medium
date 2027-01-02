import SwiftUI

/// A stop for the up and down keys on the start page.
enum HomeRow: Hashable {
    case showcase, loading, playing, secondChance, later, almost, picks, picked(PickRow.Kind), favorites, collection(GameCollection.ID), library, mostPlayed, steam, store(GameStore), problems, actions, junior(String)
}

/// One row of covers on the start page.
struct HomeShelf: Identifiable {
    var id: HomeRow
    var title = ""
    var entries: [CatalogEntry] = []
    /// The catalogue behind "Alle anzeigen".
    var place: Place?
}

extension LibraryStore {
    /// The start page's shelves from top to bottom, each only when it has something to show.
    /// An empty collection stays: it could not be renamed or deleted otherwise.
    var homeShelves: [HomeShelf] {
        var list: [HomeShelf] = []
        func add(_ id: HomeRow, _ title: String, _ entries: some Sequence<CatalogEntry>, _ place: Place?) {
            let shown = Array(entries.prefix(HomeLayout.covers))
            if !shown.isEmpty { list.append(HomeShelf(id: id, title: title, entries: shown, place: place)) }
        }
        if family.isOn {
            add(.favorites, L("Favoriten"), entries(for: .favorites), .favorites)
            return list + juniorShelves
        }
        for section in homeOrder.shown {
            switch section {
            case .playing:
                add(.playing, L("Spiele ich gerade"), staged(.playing).sorted { (lastPlayed($0) ?? .distantPast) > (lastPlayed($1) ?? .distantPast) }, nil)
            case .secondChance:
                if let e = secondEntry { list.append(HomeShelf(id: .secondChance, entries: [e])) }
            case .later:
                add(.later, L("Für später"), staged(.later).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, nil)
            case .almost:
                add(.almost, L("Fast geschafft"), almostEntries, nil)
            case .picks:
                if PicksShelf.hasContent(self, inviteHidden: UserDefaults.standard.bool(forKey: Preferences.Key.hidesPicksInvite)) { list.append(HomeShelf(id: .picks)) }
                for p in pickRows.prefix(2) { add(.picked(p.kind), p.title, p.entries, nil) }
            case .favorites:
                add(.favorites, L("Favoriten"), entries(for: .favorites), .favorites)
            case .collections:
                for c in collections {
                    list.append(HomeShelf(id: .collection(c.id), title: c.name,
                                          entries: Array(entries(for: .collection(c.id)).prefix(HomeLayout.covers)), place: .collection(c.id)))
                }
            case .library:
                add(.library, L("Mediathek"), games(for: .allGames).prefix(HomeLayout.covers).map(entry), .allGames)
            case .morePicks:
                for p in pickRows.dropFirst(2) { add(.picked(p.kind), p.title, p.entries, nil) }
            case .mostPlayed:
                let played = steamOwned.filter { $0.playtimeMinutes > 0 }.sorted { $0.playtimeMinutes > $1.playtimeMinutes }
                if played.count > 2 { add(.mostPlayed, L("Meistgespielt auf Steam"), played.prefix(12).map(entry), nil) }
            case .steam:
                add(.steam, "Steam", steamEntries, .steam)
            }
        }
        add(.problems, L("Probleme beim Start"), games(for: .problems).prefix(HomeLayout.covers).map(entry), .problems)
        return list
    }

    func staged(_ s: Stage) -> [CatalogEntry] {
        stages.compactMap { key, word in word == s.rawValue ? entry(playKey: key) : nil }
    }
    var secondEntry: CatalogEntry? {
        secondChance.week == SecondChance.week(.now) ? secondChance.appID.flatMap(steamApp).map(entry) : nil
    }
    var almostEntries: [CatalogEntry] {
        almostDone.compactMap { a in
            guard var e = steamApp(a.appID).map(entry) else { return nil }
            e.detail = L("\(a.record.unlocked) von \(a.record.total) Erfolgen")
            return e
        }
    }

    /// The same rows for the keys.
    var homeRows: [HomeRow] {
        (steamDownloads.isEmpty ? [] : [.loading]) + homeShelves.map(\.id)
    }
}

/// Everything below the covers.
struct HomeShelves: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var row: FocusState<HomeRow?>.Binding
    var asks: GameMenuAsks
    @State private var renaming: GameCollection?
    @State private var deleting: GameCollection?
    @State private var filling: GameCollection?
    @State private var newName = ""
    @State private var showsAlmost = false

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 34) {
            HomeLoading(row: row)
            ForEach(store.homeShelves) { s in
                shelf(s).focused(row, equals: s.id).id(s.id)
            }
        }
        .sheet(item: $filling) { FillCollectionSheet(id: $0.id) }
        .sheet(isPresented: $showsAlmost) { AlmostDoneSheet() }
        .task(id: "\(store.steamOwned.count) \(store.homeOrder.shown.contains(.secondChance))") {
            guard store.homeOrder.shown.contains(.secondChance), await Calm.after(3, idle: 2) else { return }
            await store.lookForSecondChance()
        }
        .collectionRemoval($deleting) { store.removeCollection($0.id) }
        .alert("Sammlung umbenennen", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { c in
            TextField("Name", text: $newName)
            Button("Sichern") { store.renameCollection(c.id, to: newName.trimmingCharacters(in: .whitespaces)) }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    @ViewBuilder private func shelf(_ s: HomeShelf) -> some View {
        if s.id == .picks {
            PicksShelf()
        } else if s.id == .secondChance, let e = s.entries.first {
            SecondChanceCard(entry: e)
        } else if s.id == .almost {
            PosterShelf(title: s.title, entries: s.entries, all: { showsAlmost = true }) { nav.open($0) } menu: { GameMenu(entry: $0, asks: asks) }
        } else if case .collection(let id) = s.id {
            if s.entries.isEmpty { emptyCollection(s, id) } else { covers(s).overlay(alignment: .topLeading) { collectionTitle(s.title, id) } }
        } else {
            covers(s)
        }
    }

    private func covers(_ s: HomeShelf) -> some View {
        PosterShelf(title: s.title, entries: s.entries, all: s.place.map { p in { nav.go(p) } }) { nav.open($0) } menu: { GameMenu(entry: $0, asks: asks) }
    }

    /// The menu button behind the shelf's own title, and a right click on that title. The hidden copy of
    /// the title is as wide as the shelf's.
    private func collectionTitle(_ title: String, _ id: GameCollection.ID) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.ui(20, .bold)).lineLimit(1).hidden()
                .overlay { Color.clear.contentShape(Rectangle()).contextMenu { collectionActions(title, id) } }
            collectionMenu(title, id)
        }
        .padding(.leading, HomeLayout.margin).padding(.trailing, 130)   // room for "Alle anzeigen"
    }

    private func emptyCollection(_ s: HomeShelf, _ id: GameCollection.ID) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(s.title).font(.ui(20, .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                    .contextMenu { collectionActions(s.title, id) }
                collectionMenu(s.title, id)
            }
            Text(store.collections.first { $0.id == id }?.rule == nil
                 ? L("Noch leer. Über die drei Punkte wählst du Spiele aus.") : L("Zurzeit passt kein Spiel."))
                .font(.ui(14)).foregroundStyle(QuietStyle())
        }
        .padding(.horizontal, HomeLayout.margin)
    }

    private func collectionMenu(_ title: String, _ id: GameCollection.ID) -> some View {
        Menu { collectionActions(title, id) } label: {
            Icon("ellipsis").font(.system(size: 14, weight: .semibold)).frame(width: 28, height: 24).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(QuietButtonStyle(stops: false)).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(L("Sammlung „\(title)“ bearbeiten"))
        .help("Spiele wählen, umbenennen oder löschen")
    }

    @ViewBuilder private func collectionActions(_ title: String, _ id: GameCollection.ID) -> some View {
        Button("Umbenennen …") { newName = title; renaming = store.collections.first { $0.id == id } }
        if store.collections.first(where: { $0.id == id })?.rule == nil { Button("Spiele wählen …") { filling = store.collections.first { $0.id == id } } }
        if !store.family.isOn, let c = store.collections.first(where: { $0.id == id }) { Button("Teilen …") { nav.share(c, store) } }
        Button("Sammlung löschen …", role: .destructive) { deleting = store.collections.first { $0.id == id } }
    }
}

/// What Steam and the other stores are loading. A view of its own: the progress changes every few seconds.
private struct HomeLoading: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var row: FocusState<HomeRow?>.Binding

    private struct Item: Identifiable {
        var id: String
        var name: String, state: String
        var art: ArtSource
        var fraction: Double?
        var moving = true, failed = false
        var target: CatalogEntry
    }

    var body: some View {
        let items = items
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ShelfTitle(title: L("Wird geladen"), all: L("Alle anzeigen")) { nav.go(.downloads) }
                ArrowRow(ids: items.map(\.id)) { id in
                    if let i = items.first(where: { $0.id == id }) { nav.open(i.target) }
                } content: { chosen in
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 420), spacing: 28)], alignment: .leading, spacing: 18) {
                        ForEach(items) { i in cell(i, chosen: chosen == i.id) }
                    }
                }
            }
            .padding(.horizontal, HomeLayout.margin)
            .focused(row, equals: .loading).id(HomeRow.loading)
        }
    }

    private var items: [Item] {
        let steam = store.steamDownloads.map { d in
            Item(id: "s\(d.appID)", name: d.name, state: d.title, art: ArtSource(appID: d.appID), fraction: d.fraction,
                 moving: d.stage != .paused && d.stage != .queued,
                 target: store.steamApp(d.appID).map(store.entry) ?? CatalogEntry(SteamApp(appID: d.appID, name: d.name), detail: d.title, installed: false))
        }
        return Array(steam.prefix(4))
    }

    private func cell(_ i: Item, chosen: Bool) -> some View {
        Button { nav.open(i.target) } label: {
            HStack(spacing: 14) {
                PosterArt(source: i.art, name: "", size: .row)
                    .frame(width: 48, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.12)) }
                VStack(alignment: .leading, spacing: 5) {
                    Text(i.name).font(.ui(15, .semibold)).lineLimit(1)
                    HStack(spacing: 6) {
                        if i.failed { Icon("exclamationmark.triangle").foregroundStyle(.white).accessibilityHidden(true) }
                        Text(i.state).lineLimit(1)
                        Spacer(minLength: 4)
                        if let f = i.fraction, !i.failed { Text(f.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit() }
                    }
                    .font(.ui(13)).foregroundStyle(QuietStyle())
                    if !i.failed { ProgressBar(fraction: i.fraction, moving: i.moving) }
                }
            }
            .contentShape(Rectangle())
            .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(chosen ? 0.16 : 0)).padding(-9) }
            .animation(.smooth(duration: 0.18), value: chosen)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// The end of the page: what one does now and then, as plain words.
struct HomeActions: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var showNewCollection = false

    private enum Action: CaseIterable {
        case addGame, newCollection, steam
        var title: String {
            switch self {
            case .addGame: L("Spiel hinzufügen …")
            case .newCollection: L("Neue Sammlung …")
            case .steam: L("Mit Steam verbinden")
            }
        }
    }

    var body: some View {
        // Without games Steam has no shelf that leads to its page.
        let shown = Action.allCases.filter { $0 != .steam || store.steamEntries.isEmpty }
        VStack(alignment: .leading, spacing: 18) {
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
            ArrowRow(ids: shown) { run($0) } content: { chosen in
                HStack(spacing: 28) {
                    ForEach(shown, id: \.self) { a in
                        Button(a.title) { run(a) }.buttonStyle(QuietButtonStyle(chosen: chosen == a))
                    }
                }
            }
        }
        .sheet(isPresented: $showNewCollection) { NewCollectionSheet { nav.go(.collection($0)) } }
    }

    private func run(_ a: Action) {
        switch a {
        case .addGame: nav.showAddGame = true
        case .newCollection: showNewCollection = true
        case .steam: nav.go(.steam)
        }
    }
}

/// A row that takes the focus as a whole, like a shelf: left and right choose, Return opens.
struct ArrowRow<ID: Hashable, Content: View>: View {
    var ids: [ID]
    var act: (ID) -> Void
    /// Gets the chosen one while the row has the focus.
    @ViewBuilder var content: (ID?) -> Content
    @State private var choice: ID?
    @FocusState private var focused: Bool

    private var current: ID? { choice.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first }

    var body: some View {
        content(focused ? current : nil)
            .keyRow($focused)
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(.leftArrow) { move(-1) }
            .onKeyPress(.rightArrow) { move(1) }
            .onKeyPress(keys: [.return, .space], phases: .down) { _ in
                if let current { act(current) }
                return .handled
            }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        if let i = ids.firstIndex(where: { $0 == current }), ids.indices.contains(i + step) { choice = ids[i + step] }
        return .handled
    }
}
