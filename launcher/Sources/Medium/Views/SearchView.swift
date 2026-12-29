import AppKit
import SwiftUI

/// Search over all games, pages and settings, on top of the current page (⌘F). Show it only while `nav.searching`.
struct SearchView: View {
    @Environment(Navigation.self) private var nav
    @Environment(LibraryStore.self) private var store
    @State private var model = SearchModel()

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { nav.closeSearch() }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                SearchBar(model: model, open: { open(model.chosen) }, play: play)
                SearchResults(model: model, open: open)
            }
            .frame(maxWidth: 720)
            .padding(.horizontal, 40)
            .padding(.top, 34)
        }
        .background { SearchFeed(model: model) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { nav.closeSearch() }
        .onDisappear { model.stop() }
    }

    private func open(_ row: SearchRow?) {
        guard let row else { return }
        if case .recent(let text) = row { model.type(text); return }
        model.remember()
        switch row {
        case .recent: break
        case .game(let g): nav.open(g.entry)
        case .steam(let h): nav.open(h.entry)
        case .place(let p):
            switch p.target {
            case .page(let place): nav.go(place)
            case .settings(let page): nav.open(settings: page)
            case .setting(let s): nav.open(setting: s)
            case .bigPicture: nav.closeSearch(); nav.enterBigPicture()
            case .addGame: nav.closeSearch(); nav.showAddGame = true
            }
        }
    }

    /// ⌘Return: the game's page opens too, as it shows how the start goes.
    private func play() {
        guard case .game(let g)? = model.chosen, g.entry.installed else { return open(model.chosen) }
        open(model.chosen)
        store.play(g.entry)
    }
}

/// One line of the list; the arrow keys walk through all of them.
enum SearchRow: Identifiable, Hashable {
    case recent(String), game(SearchGame), place(SearchPlace), steam(SteamStoreSearch.Hit)

    var id: String {
        switch self {
        case .recent(let t): "r \(t)"
        case .game(let g): "g \(g.id)"
        case .place(let p): "p \(p.id)"
        case .steam(let h): "s \(h.id)"
        }
    }

    var title: String {
        switch self {
        case .recent(let t): t
        case .game(let g): g.entry.name
        case .place(let p): p.title
        case .steam(let h): h.entry.name
        }
    }
}

@MainActor @Observable
final class SearchModel {
    private(set) var text = ""
    private(set) var recent: [SearchRow] = []
    private(set) var games: [SearchRow] = []
    private(set) var places: [SearchRow] = []
    private(set) var steam: [SearchRow] = []
    /// Steam's answer is still to come (or the pause before asking).
    private(set) var asking = false
    /// The lists belong to `text`.
    private(set) var settled = false
    private(set) var selected: String?

    @ObservationIgnored private var gameIndex = SearchIndex<SearchGame>()
    @ObservationIgnored private var placeIndex = SearchIndex<SearchPlace>()
    @ObservationIgnored private var played: [SearchRow] = []
    @ObservationIgnored private var owned: Set<Int> = []
    /// What Steam answered last, with everything.
    @ObservationIgnored private var hits: [SteamStoreSearch.Hit] = []
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var finding: Task<Void, Never>?
    @ObservationIgnored private var askingTask: Task<Void, Never>?
    @ObservationIgnored private var speaking: Task<Void, Never>?

    var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }
    var rows: [SearchRow] { recent + games + places + steam }
    var chosen: SearchRow? { selected.flatMap { id in rows.first { $0.id == id } } }

    // MARK: Lists

    /// New lists: names are made ready once, away from the main thread.
    func prepare(_ list: [SearchGame], _ pages: [SearchPlace]) {
        owned = Set(list.compactMap(\.entry.appID))
        preparing?.cancel()
        preparing = Task {
            let (g, p, last) = await Self.ready(list, pages)
            guard !Task.isCancelled else { return }
            gameIndex = g; placeIndex = p; played = last
            find(keeping: true)
        }
    }

    @concurrent private static func ready(_ games: [SearchGame], _ places: [SearchPlace]) async
        -> (SearchIndex<SearchGame>, SearchIndex<SearchPlace>, [SearchRow]) {
        let last = games.filter { $0.lastPlayed != nil }.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        return (SearchIndex(games.map { .init(item: $0, title: $0.entry.name, installed: $0.entry.installed, lastPlayed: $0.lastPlayed) }),
                SearchIndex(places.map { .init(item: $0, title: $0.title, also: $0.also) }),
                last.prefix(6).map(SearchRow.game))
    }

    // MARK: Typing

    func type(_ new: String) {
        guard new != text else { return }
        let same = SearchName(new).same(SearchName(text))
        text = new
        find(keeping: same)
        if !same { askSteam() }
    }

    private func find(keeping: Bool) {
        finding?.cancel()
        let typed = SearchName(text)
        guard !typed.isEmpty else {
            recent = isEmpty ? Self.history.map(SearchRow.recent) : []
            games = isEmpty ? played : []
            places = []; steam = []; settled = true
            choose(keeping: keeping, first: false)
            return
        }
        settled = false
        finding = Task {
            let (g, p) = await Self.search(typed, gameIndex, placeIndex)
            guard !Task.isCancelled else { return }
            recent = []; games = g; places = p; settled = true
            showSteam(typed)
            choose(keeping: keeping, first: true)
            speak()
        }
    }

    @concurrent private static func search(_ typed: SearchName, _ games: SearchIndex<SearchGame>, _ places: SearchIndex<SearchPlace>) async
        -> ([SearchRow], [SearchRow]) {
        (games.find(typed, limit: 12).map(SearchRow.game), places.find(typed, limit: 4).map(SearchRow.place))
    }

    /// One question per pause in typing; the next key takes it back.
    private func askSteam() {
        askingTask?.cancel()
        let term = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard term.count > 1, !SearchName(term).isEmpty else { asking = false; hits = []; return }
        asking = true
        askingTask = Task {
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            let found = await SteamStoreSearch.find(term)
            guard !Task.isCancelled else { return }
            asking = false; hits = found
            guard settled else { return }   // the search under way shows them
            showSteam(nil)
            choose(keeping: true, first: true)
            speak()
        }
    }

    /// While the next answer is on its way (`typed`), the last one stays as far as it still fits.
    private func showSteam(_ typed: SearchName?) {
        let new = hits.filter { h in
            !(h.entry.appID.map(owned.contains) ?? false) && (!asking || typed == nil || typed?.rank(in: SearchName(h.entry.name)) != nil)
        }
        steam = new.map(SearchRow.steam)
    }

    /// The search closes: nothing goes on behind it.
    func stop() {
        for t in [preparing, finding, askingTask, speaking] { t?.cancel() }
    }

    // MARK: Choosing

    func move(_ step: Int) {
        let rows = rows
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex { $0.id == selected }.map { min(max($0 + step, 0), rows.count - 1) } ?? 0
        guard rows[i].id != selected else { return }
        selected = rows[i].id
        speaking?.cancel()
        AccessibilityNotification.Announcement(rows[i].title).post()   // the focus stays in the field
    }

    private func choose(keeping: Bool, first: Bool) {
        if keeping, chosen != nil { return }
        selected = first ? rows.first?.id : nil
    }

    /// Says how much was found once the list is quiet.
    private func speak() {
        speaking?.cancel()
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        speaking = Task {
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            let n = rows.count
            AccessibilityNotification.Announcement(n == 0 ? L("Nichts gefunden") : L("Treffer: \(n)")).post()
        }
    }

    // MARK: Last searches

    private static var history: [String] {
        get { UserDefaults.standard.stringArray(forKey: Preferences.Key.recentSearches) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Preferences.Key.recentSearches) }
    }

    func remember() { Self.history = SearchHistory.adding(text, to: Self.history) }

    func forget() {
        Self.history = []
        recent = []
        choose(keeping: true, first: false)
    }
}

/// Hands the lists on when they change. A view of its own, so typing never collects them again.
private struct SearchFeed: View {
    @Environment(LibraryStore.self) private var store
    var model: SearchModel

    private struct Lists: Equatable { var games: [SearchGame]; var places: [SearchPlace] }

    var body: some View {
        Color.clear.onChange(of: Lists(games: store.searchGames, places: store.searchPlaces), initial: true) { _, new in
            model.prepare(new.games, new.places)
        }
    }
}

// MARK: - Field

private struct SearchBar: View {
    @Environment(Navigation.self) private var nav
    var model: SearchModel
    var open: () -> Void
    var play: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                SearchField(text: model.text, prompt: L("Wonach suchst du?"), changed: model.type, move: model.move,
                            open: open, play: play, close: nav.closeSearch)
                    .frame(height: 44)
                if !model.text.isEmpty {
                    Button { model.type("") } label: {
                        Icon("xmark").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                            .frame(width: 32, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Suche löschen")
                    .help("Suche löschen")
                }
            }
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {}   // beside the text is not outside
    }
}

/// AppKit's own field: it gives the arrow keys, Return and Esc only after an input method (Japanese,
/// Chinese) is done with them, and has the focus from the first moment.
struct SearchField: NSViewRepresentable {
    var text: String
    var prompt: String
    var changed: (String) -> Void
    var move: (Int) -> Void
    var open: () -> Void
    var play: () -> Void
    var close: () -> Void
    var size: CGFloat = 28
    /// Has the keys as soon as it is there.
    var starts = true

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let f = Field()
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = Typeface.font(size, .medium)
        f.starts = starts
        f.textColor = .white
        f.placeholderAttributedString = NSAttributedString(string: prompt, attributes: [
            .font: Typeface.font(size, .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.4)])
        f.cell?.wraps = false   // usesSingleLineMode cuts this typeface off at the top
        f.cell?.isScrollable = true
        f.isAutomaticTextCompletionEnabled = false
        f.setAccessibilityLabel(L("Suchen"))
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.delegate = context.coordinator
        return f
    }

    func updateNSView(_ f: Field, context: Context) {
        context.coordinator.view = self
        f.play = play
        if f.stringValue != text {
            f.stringValue = text
            f.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        }
    }

    final class Field: NSTextField {
        var play: () -> Void = {}
        var starts = true

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard starts else { return }
            // After the page behind has settled its own focus.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window, currentEditor() == nil else { return }
                window.makeFirstResponder(self)
            }
        }

        override func performKeyEquivalent(with e: NSEvent) -> Bool {
            let flags = e.modifierFlags.intersection([.command, .shift, .option, .control])
            guard flags == .command, e.keyCode == 36 || e.keyCode == 76, currentEditor() != nil else { return super.performKeyEquivalent(with: e) }
            play()
            return true
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var view: SearchField
        init(_ v: SearchField) { view = v }

        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSTextField { view.changed(f.stringValue) }
        }

        func control(_ c: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveUp(_:)): view.move(-1)
            case #selector(NSResponder.moveDown(_:)): view.move(1)
            case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): view.move(-6)
            case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): view.move(6)
            case #selector(NSResponder.insertNewline(_:)): view.open()
            case #selector(NSResponder.cancelOperation(_:)): view.close()
            default: return false
            }
            return true
        }
    }
}

// MARK: - List

private struct SearchResults: View {
    @Environment(Navigation.self) private var nav
    @Environment(\.lessMotion) private var reduceMotion
    var model: SearchModel
    var open: (SearchRow) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if model.isEmpty {
                        section(L("Zuletzt gesucht"), model.recent) {
                            Button("Leeren") { model.forget() }.buttonStyle(QuietTextButtonStyle()).accessibilityLabel("Letzte Suchen löschen")
                        }
                        section(L("Zuletzt gespielt"), model.games)
                        note
                    } else {
                        section(L("Deine Spiele"), model.games)
                        section("Medium", model.places)
                        section(L("Im Steam-Shop"), model.steam)
                        if !model.steam.isEmpty { note } else if model.rows.isEmpty, model.settled { nothing }
                    }
                }
                .padding(.top, 6)
                .padding(.bottom, 40)
                .padding(.horizontal, 14)   // the marked line reaches past the headings; the list must not cut it
                .contentShape(Rectangle())
                .onTapGesture {}   // between two lines is not outside
            }
            .padding(.horizontal, -14)
            .contentShape(Rectangle())
            .onTapGesture { nav.closeSearch() }
            .onChange(of: model.selected) { _, id in
                guard let id else { return }
                // The first line brings its heading along.
                let first = id == model.rows.first?.id
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.18)) {
                    if first { proxy.scrollTo("top \(id)", anchor: .top) } else { proxy.scrollTo(id) }
                }
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ rows: [SearchRow], @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        if let first = rows.first {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.ui(20, .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                trailing()
            }
            .padding(.top, 22)
            .padding(.bottom, 6)
            .id("top \(first.id)")
            ForEach(rows) { row in
                SearchLine(row: row, model: model) { open(row) }.id(row.id)
            }
        }
    }

    private var note: some View {
        Text("Medium sucht auch im Steam-Shop. An Steam geht dabei nur, was du eintippst.")
            .font(.ui(12.5)).foregroundStyle(QuietStyle())
            .padding(.top, 14)
    }

    private var nothing: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.asking ? L("Medium sucht noch im Steam-Shop …") : L("Nichts gefunden")).font(.ui(15, .semibold))
            if !model.asking { Text("Versuch es mit einem anderen Wort oder nur dem Anfang des Namens.").foregroundStyle(QuietStyle()) }
        }
        .font(.ui(14))
        .padding(.top, 24)
    }
}

/// Reads the selection itself, so moving it draws two lines and not the whole list.
private struct SearchLine: View {
    @Environment(Navigation.self) private var nav
    var row: SearchRow
    var model: SearchModel
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        let selected = model.selected == row.id
        Button(action: action) {
            HStack(spacing: 14) {
                switch row {
                case .recent(let text):
                    symbol("clock")
                    Text(text).font(.ui(15, .semibold)).lineLimit(1)
                case .game(let g):
                    picture(g.entry.art)
                    label(g.entry.name, g.detail)
                case .place(let p):
                    symbol(p.symbol)
                    label(p.title, p.detail)
                case .steam(let h):
                    picture(ArtSource(cover: h.thumbnail))
                    label(h.entry.name, L("Steam · Noch nicht in deiner Sammlung"))
                }
                Spacer(minLength: 8)
                if selected { hint }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.white.opacity(selected ? 0.14 : hovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -14)   // the text lines up with the headings
        .onPointer { hovering = $0 }.animation(.smooth(duration: 0.15), value: hovering)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var hint: some View {
        let plays = if case .game(let g) = row { g.entry.installed } else { false }
        return Text(nav.bigPicture ? "" : plays ? L("⌘↩ Spielen") : "↩").font(.ui(12.5)).foregroundStyle(QuietStyle()).accessibilityHidden(true)
    }

    private func label(_ name: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.ui(15, .semibold))
            Text(detail).font(.ui(12.5)).foregroundStyle(QuietStyle())
        }
        .lineLimit(1)
    }

    private func symbol(_ name: String) -> some View {
        Icon(name).font(.system(size: 16)).foregroundStyle(.white).frame(width: 122).accessibilityHidden(true)
    }

    private func picture(_ art: ArtSource) -> some View {
        SteamArtImage(source: art, small: true)
            .overlay { if art.isEmpty { Icon("gamecontroller").foregroundStyle(.white) } }
            .frame(width: 122, height: 46)   // the shape of Steam's small pictures, so no name is cut
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Plain text that brightens under the pointer.
private struct QuietTextButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.ui(14)).foregroundStyle(hovering ? .primary : .secondary)
            .opacity(configuration.isPressed ? 0.7 : 1).contentShape(Rectangle()).onPointer { hovering = $0 }.animation(.smooth(duration: 0.15), value: hovering)
    }
}
