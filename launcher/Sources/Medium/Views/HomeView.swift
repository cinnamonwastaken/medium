import SwiftUI

/// The one page that holds everything: your games as covers to swipe through, then a
/// shelf for each part of the library. Up and down go from row to row, left and right move inside one.
struct HomeView: View {
    /// The page stays alive behind the others: building it again made going back stutter. Whether it shows is read
    /// only by the covers, else every change of page would work out all games again.
    var presence = KeptHome.Presence()
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var height = PageSize.height
    /// What is below the covers is built once the page has slid in.
    @State private var settled = false
    /// The row the arrow keys are in, and the last one, for when a sheet or the search took the focus.
    @FocusState private var row: HomeRow?
    @State private var lastRow = HomeRow.showcase
    @State private var moving: Task<Void, Never>?
    @State private var asks = GameMenuAsks()
    @State private var picksOne = false
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    // The first screen belongs to the games themselves; everything else starts below it.
                    VStack(alignment: .leading, spacing: 0) {
                        HomeSetupLine().padding(.horizontal, HomeLayout.margin).arrive(0)
                        if store.family.isOn { JuniorTopicBar().padding(.bottom, 14).arrive(0) }
                        Spacer(minLength: 12)
                        HomeShowcase(selection: nav.homeCovers, asks: asks, picks: $picksOne, height: min(max((height - (store.family.isOn ? 292 : 226)) / 1.2, 240), 820), presence: presence)
                            .focused($row, equals: .showcase)
                        Spacer(minLength: 12)
                    }
                    .frame(minHeight: max(height - 30, 440))
                    if settled {
                        HomeShelves(row: $row, asks: asks)
                        HomeActions()
                            .focused($row, equals: .actions).id(HomeRow.actions)
                            .padding(.horizontal, HomeLayout.margin)
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 40)
                .id(HomeRow.showcase)   // its top is the page's top
            }
            .onKeyPress(.downArrow) { step(1, proxy) }
            .onKeyPress(.upArrow) { step(-1, proxy) }
        }
        .task {
            // A disc on its way back to its case has the page to itself.
            try? await Task.sleep(for: .milliseconds(DiscHandover.isPending ? 800 : 480)); settled = true
        }
        .scrollIndicators(.never)
        .scrollClipDisabled()
        .keyScrolls()   // Space, Page Up and Down, Home and End
        .softEdges(top: 64, bottom: 30)
        .gameMenuAsks(asks)
        .sheet(isPresented: $picksOne) { PickOneSheet() }
        .onChange(of: row) { if let row { lastRow = row } }
        .background { HomeReturn(row: $row, last: lastRow) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0; PageSize.height = $0 }
    }

    /// Only the keys scroll the page to a row; a click just moves the focus.
    private func step(_ by: Int, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        guard settled else { return .handled }
        let rows = [.showcase] + store.homeRows + [.actions]
        let now = rows.firstIndex(of: row ?? lastRow) ?? 0
        // From the covers: down to Play first, up to the bar.
        if now == 0, let keys = NSApp.keyWindow.flatMap(PageKeys.existing) ?? NSApp.windows.lazy.compactMap(PageKeys.existing).first, keys.walk(by < 0 ? .up : .down) { return .handled }
        guard rows.indices.contains(now + by) else { return .handled }
        let next = rows[now + by]
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { proxy.scrollTo(next, anchor: next == .showcase ? .top : .center) }
        KeyAim.entering = true
        row = next
        // A row further down may only exist once the page has begun to scroll.
        moving?.cancel()
        moving = Task {
            for _ in 0..<6 {
                do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
                if row == next { return }
                row = next
            }
        }
        return .handled
    }
}

enum HomeLayout {
    static let margin: CGFloat = 40
    /// More than this is for the catalogue.
    static let covers = 30
}

extension Array {
    /// The first one in the middle, the others alternating around it.
    var aroundFirst: [Element] {
        let e = enumerated()
        return e.filter { $0.offset % 2 == 1 }.map(\.element).reversed() + e.filter { $0.offset % 2 == 0 }.map(\.element)
    }
}

/// Gives the keys back to the row they were in. Apart from the page: read there, every change of page drew it again.
private struct HomeReturn: View {
    @Environment(Navigation.self) private var nav
    var row: FocusState<HomeRow?>.Binding
    var last: HomeRow
    var body: some View {
        Color.clear.onChange(of: nav.isHome) { if nav.isHome, row.wrappedValue == nil { row.wrappedValue = last } }
    }
}

/// The covers in the middle of the page. A view of its own: only a change of the games draws it again.
private struct HomeShowcase: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var selection: FlowSelection
    var asks: GameMenuAsks
    /// A binding, not an action: SwiftUI can tell that it is the same and leaves the covers alone.
    @Binding var picks: Bool
    var height: CGFloat
    var presence: KeptHome.Presence

    var body: some View {
        // The first one stands in the middle, the others alternate around it, so both sides are full.
        // A few wishes stand at the far ends.
        let ranked = store.juniorTopic.flatMap { store.juniorGames[$0] } ?? store.homeGames + store.homeWishes, games = ranked.aroundFirst
        Group {
            if games.isEmpty {
                HomeWelcome().padding(.horizontal, HomeLayout.margin).arrive(1)
            } else {
                Awake(presence: presence) { active in
                    GameShowcase(entries: games, selection: selection, height: height, active: active, pick: store.steamCatalog.isEmpty ? nil : { picks = true }, large: true) { nav.open($0) } menu: { GameMenu(entry: $0, asks: asks) }
                }
            }
        }
        .onChange(of: ranked.first?.id, initial: true) { old, new in
            if selection.id == nil || selection.id == old { selection.leaps = true; selection.id = new }
        }
    }
}

/// The one part of the page that is drawn again when it comes and goes.
private struct Awake<Content: View>: View {
    var presence: KeptHome.Presence
    @ViewBuilder var content: (Bool) -> Content
    var body: some View { content(presence.active) }
}

/// One line while Windows games cannot start, or could start with something newer. Empty otherwise.
private struct HomeSetupLine: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav

    var body: some View {
        let r = store.rosetta
        if r.isBusy {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                if let p = r.progress {
                    Text("Windows-Unterstützung wird geladen: \(p.formatted(.percent.precision(.fractionLength(0))))").rolls(p)
                } else {
                    Text("Windows-Unterstützung wird eingerichtet …")
                }
                Button("Ansehen") { nav.open(settings: .runtime) }.buttonStyle(QuietButtonStyle())
            }
            .font(.ui(14))
        } else if !store.canRunWindows || r.needsUpdate {
            HStack(spacing: 12) {
                Icon("exclamationmark.triangle").foregroundStyle(.white).accessibilityHidden(true)
                Text(text(r)).lineLimit(2)
                RosettaInstallButton().buttonStyle(SoftButtonStyle())
            }
            .font(.ui(14))
        }
    }

    private func text(_ r: RosettaRuntime) -> String {
        if case .failed(let why) = r.phase { return why }
        return store.canRunWindows ? L("Die Windows-Unterstützung ist veraltet.") : L("Zum Spielen fehlt noch die Windows-Unterstützung.")
    }
}

/// Nothing here yet: the first steps.
private struct HomeWelcome: View {
    @Environment(Navigation.self) private var nav

    var body: some View {
        VStack(spacing: 14) {
            EmptyIcon("gamecontroller")
            Text("Hier kommen deine Spiele hin").font(.ui(20, .bold))
            Text("Melde dich bei Steam an, dann erscheinen alle deine Spiele von selbst. Eigene Windows-Programme gehen auch.")
                .font(.ui(14)).foregroundStyle(QuietStyle()).multilineTextAlignment(.center).frame(maxWidth: 460)
            HStack(spacing: 10) {
                Button("Mit Steam verbinden") { nav.go(.steam) }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
                Button("Spiel hinzufügen …") { nav.showAddGame = true }.buttonStyle(SoftButtonStyle())
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 70)
        .focusable().focusEffectDisabled()
    }
}

/// Plain text that brightens under the pointer.
struct QuietButtonStyle: ButtonStyle {
    /// Chosen with the arrow keys.
    var chosen = false
    /// false beside a shelf's title: up and down go from shelf to shelf.
    var stops = true
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        look(configuration).padding(.horizontal, stops ? 9 : 0).padding(.vertical, stops ? 5 : 0)
            .modifier(StopIf(on: stops))
            .padding(.horizontal, stops ? -9 : 0).padding(.vertical, stops ? -5 : 0)
    }

    private struct StopIf: ViewModifier {
        var on: Bool
        func body(content: Content) -> some View { if on { content.keyStop(corner: 8) } else { content } }
    }

    private func look(_ configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(14))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.5 : hovering || chosen ? 1 : 0.62))
            .contentShape(Rectangle())
            .onPointer { hovering = $0 }
            .animation(.smooth(duration: 0.15), value: hovering)
    }
}

struct ShelfTitle: View {
    var title: String
    var all: String
    var showAll: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.ui(20, .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(all, action: showAll).buttonStyle(QuietButtonStyle(stops: false))
        }
    }
}

/// Name, facts and the main action of the game in the middle of a Cover Flow.
struct GameCaption: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var entry: CatalogEntry
    /// Covers are flying past.
    var passing = false
    /// The start page: larger, and with a way to get games that are not here yet.
    var large = false
    /// Instead of the name, for a moment.
    var note: String?
    /// "Pick for me", beside the main action.
    var pick: (() -> Void)?
    var way = FlowWay()

    var body: some View {
        VStack(spacing: 6) {
            PassingTitle(id: note ?? entry.id, text: note ?? entry.name, way: way, size: large ? 44 : 28)
            PassingTitle(id: entry.id, text: facts, way: way, size: large ? 15 : 12, weight: .regular).foregroundStyle(QuietStyle())
            HStack(spacing: 10) {
                if let act = MainAction(entry, store, buys: large) {
                    MainButton(entry: entry, act: act, way: way)
                    if act.kind == .starting, let id = entry.gameID, store.steamStarts[id] != nil { Button("Abbrechen") { store.cancelStart(id) }.buttonStyle(SoftButtonStyle()).transition(.opacity) }
                }
            }
            .overlay(alignment: .trailing) {
                // Hangs on the side, so that the main action stays in the middle.
                if let pick {
                    ArtCircleButton(title: L("Such mir was aus"), systemImage: "dice") { Haptics.tick(); pick() }.frame(width: 34).offset(x: 48)
                }
            }
            .overlay(alignment: .leading) { if large { AgeSealButton(entry: entry, way: way).frame(width: 40).offset(x: -54) } }
            .controlSize(large ? .large : .regular)
            .animation(MainButton.change, value: MainAction(entry, store, buys: large)?.title)   // what stands beside it moves along
            .frame(height: large ? 48 : 40)   // the same for every game: the covers above must not move
            .padding(.top, large ? 12 : 8)
            .allowsHitTesting(!passing)   // the next game is on its way
        }
        .frame(maxWidth: .infinity)
    }

    private var facts: String {
        // The price stands here, so the button only says "Buy".
        let price = !entry.owned && entry.gameID == nil ? entry.tag.flatMap { $0.soon || $0.free || $0.price.isEmpty ? nil : $0.price } : nil
        var parts = [entry.detail]
        if let price, !entry.detail.contains(price) { parts = entry.detail.isEmpty ? [price] : [price, entry.detail] }
        if let id = entry.gameID, store.games.first(where: { $0.id == id })?.lastPlayed != nil, let m = entry.appID.flatMap(store.steamPlaytime), m > 0 { parts.append(L("\(playtimeText(m)) Spielzeit")) }
        return parts.joined(separator: " · ")
    }
}

/// Which way the covers go. Read by a name while it leaves, so not part of the view's own values.
@MainActor final class FlowWay {
    private var last: String?
    private(set) var forward = true
    func follow(_ id: String?, in entries: [CatalogEntry]) {
        guard id != last else { return }
        if let a = entries.firstIndex(where: { $0.id == last }), let b = entries.firstIndex(where: { $0.id == id }) { forward = b > a }
        last = id
    }
}

/// The name turns over letter by letter when the covers move on, in the direction they go. The same as in the Windows edition (Turning.cs).
/// Everything stays within its own line, away from the covers above and the words below.
struct PassingTitle: View {
    @Environment(\.lessMotion) private var reduceMotion
    var id: String
    var text: String
    var way: FlowWay
    var size: CGFloat
    var weight = Font.Weight.bold

    var body: some View {
        ZStack {
            Text(text).font(.ui(size, weight)).lineLimit(1).minimumScaleFactor(0.62)
                .id(id)
                .transition(reduceMotion ? .identity : AnyTransition(LetterTurn.Change(way: way, size: size, joined: LetterTurn.joins(text))))
        }
        .frame(maxWidth: .infinity)
        .animation(.linear(duration: LetterTurn.lasts), value: id)
        .clipped()
    }
}

/// Each letter turns around its upright axis, as the covers do; the one that leads goes first.
struct LetterTurn: TextRenderer {
    /// How far a letter is turned.
    static func tilt(_ came: Double, _ gone: Double) -> Double { (((1 - came) - gone * gone) * 10).rounded() / 10 * 1.45 }
    static let come = 0.34, go = 0.17, spread = 0.15, pause = 0.06
    /// Seconds since the text began to come, and to leave (0: it does not).
    var coming: Double
    var leaving: Double
    var way: Double
    var size: CGFloat
    /// Scripts whose letters join stay in one piece.
    var joined: Bool
    var animatableData: AnimatablePair<Double, Double> {
        get { .init(coming, leaving) }
        set { coming = newValue.first; leaving = newValue.second }
    }

    static func joins(_ s: String) -> Bool { s.unicodeScalars.contains { (0x590..<0x1100).contains($0.value) } }

    /// How far letter `i` of `n` is, `t` seconds after the start.
    static func part(_ t: Double, _ i: Int, _ n: Int, _ way: Double, spread: Double, takes: Double) -> Double {
        let place = n < 2 ? 0 : Double(way > 0 ? i : n - 1 - i) / Double(n - 1)
        return min(max((t - spread * place) / takes, 0), 1)
    }

    /// In real seconds: the animation around it has to be linear and `lasts` long.
    static let lasts = come + spread + pause

    struct Change: Transition {
        var way: FlowWay
        var size: CGFloat
        var joined: Bool
        // One for both directions: of two renderers on one text only the inner one draws.
        func body(content: Content, phase: TransitionPhase) -> some View {
            content.textRenderer(LetterTurn(coming: phase == .willAppear ? -LetterTurn.pause : LetterTurn.come + LetterTurn.spread,
                                            leaving: phase == .didDisappear ? LetterTurn.lasts : 0, way: way.forward ? 1 : -1, size: size, joined: joined))
        }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            if leaving <= 0, coming >= Self.come + Self.spread { context.draw(line); continue }
            if joined {
                turn(line.typographicBounds.rect, 0, 1, context) { $0.draw(line) }
                continue
            }
            let letters = line.flatMap { Array($0) }.filter { $0.typographicBounds.width > 0 }
            for (i, one) in letters.enumerated() { turn(one.typographicBounds.rect, i, letters.count, context) { $0.draw(one) } }
        }
    }

    private func turn(_ r: CGRect, _ i: Int, _ n: Int, _ context: GraphicsContext, _ draw: (inout GraphicsContext) -> Void) {
        func smooth(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
        let came = 1 - pow(1 - Self.part(coming, i, n, way, spread: Self.spread, takes: Self.come), 3)
        let gone = leaving <= 0 ? 0 : Self.part(leaving, i, n, way, spread: Self.spread * 0.6, takes: Self.go)
        let seen = smooth(came * 1.25) * (1 - smooth(gone))
        guard seen > 0.01 else { return }
        // In steps nobody sees at this speed: macOS keeps a drawing of every letter at every tilt it ever had, 4 MB more with each new game.
        let angle = Self.tilt(came, gone) * way
        var c = context
        c.opacity = seen
        c.concatenate(CGAffineTransform(a: cos(angle), b: sin(angle) * 0.1, c: 0, d: 1,
                                        tx: r.midX + way * size * 0.62 * ((1 - came) - gone * gone), ty: r.midY))
        c.translateBy(x: -r.midX, y: -r.midY)
        draw(&c)
    }
}

/// The age as Medium's coloured seal, left of the main action as the dice is on its right. A click tells how and why.
private struct AgeSealButton: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    var way: FlowWay
    @State private var opened = false

    var body: some View {
        let age = store.rating(entry)?.age
        ZStack {
            if age != nil {
                Button { Haptics.tick(); opened = true } label: {
                    AgeBadge(age: age, size: 40, way: way).contentShape(Rectangle()).keyStop(corner: 14, look: .soft)
                }
                .buttonStyle(.plain).help("Warum dieses Alter?").transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: age == nil)
        .sheet(isPresented: $opened) { AgeWhySheet(entry: entry) }
    }
}

/// Gets a game the user has. Its page takes over where there is something to decide first.
struct InstallButton: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var entry: CatalogEntry
    var also: () -> Void = {}

    var body: some View {
        let busy = store.busy.contains("steam-install")
        Button(busy ? "Steam wird installiert …" : "Installieren", icon: "tray.and.arrow.down") {
            Haptics.thump(); also()
            Self.install(entry, store, nav)
        }
        .buttonStyle(PrimaryCapsuleButtonStyle())
        .disabled(busy)
    }
    static func install(_ entry: CatalogEntry, _ store: LibraryStore, _ nav: Navigation) {
        Task {
            guard let id = entry.appID, store.canRunWindows, let bottle = store.steamHome?.id,
                  await store.details(for: id)?.nativeMac != true else { return nav.open(entry) }
            nav.open(entry)   // there the download shows, and what Steam asks for
            await store.installSteamGame(id, in: bottle)
        }
    }
}

/// What the one button under the covers does for a game.
@MainActor struct MainAction {
    enum Kind { case loads, locked, stop, runs, starting, play, installing, install, buy }
    var kind: Kind
    var title: String
    var icon: String

    init?(_ e: CatalogEntry, _ store: LibraryStore, buys: Bool) {
        let runs = e.gameID.map(store.isRunning) == true
        (kind, title, icon) = if let d = store.download(for: e.appID), !d.isUpdate { (.loads, d.title, "tray.and.arrow.down") }
        else if store.lock(e) != nil, !runs { (.locked, L("Eltern fragen"), "lock.fill") }
        else if runs { (.stop, L("Beenden"), "stop.fill") }
        else if e.appID != nil, e.runsOnMac { (.runs, L("Läuft"), "play.fill") }
        else if e.gameID.map(store.launching.contains) == true { (.starting, L("Startet …"), "hourglass") }
        else if e.gameID != nil || e.installed { (.play, L("Spielen"), "play.fill") }
        else if !buys { (.play, "", "") }
        else if e.owned { store.busy.contains("steam-install") ? (.installing, L("Steam wird installiert …"), "tray.and.arrow.down") : (.install, L("Installieren"), "tray.and.arrow.down") }
        else if let t = e.tag, t.free, !t.soon { (.buy, L("Kostenlos holen"), "tray.and.arrow.down") }
        else if let t = e.tag, !t.soon, !t.price.isEmpty { (.buy, L("Kaufen"), "bag") }
        else { (.buy, L("Auf Steam ansehen"), "bag") }
        if title.isEmpty { return nil }
    }
}

/// It stays the same button from cover to cover: only its words turn over, in the covers' direction, while it grows or shrinks to them.
/// The same as in the Windows edition (Turning.cs, Wording).
private struct MainButton: View {
    static let change = Animation.smooth(duration: 0.34)
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(\.lessMotion) private var lessMotion
    var entry: CatalogEntry
    var act: MainAction
    var way: FlowWay
    @State private var buying: CatalogEntry?
    /// The triangle goes ahead and comes back before the hourglass takes its place.
    @State private var nudge = false
    @State private var nudges = 0

    var body: some View {
        Button(action: press) {
            words.hidden().overlay {
                ZStack {
                    words.fixedSize().id(nudge ? "play" : act.kind == .loads ? "loads" : act.title).transition(lessMotion ? AnyTransition.opacity : AnyTransition(Turn(way: way)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Nothing leaves the button. The soft ends lie in its empty sides: on the words they ate the icon and the last letter.
                .mask { HStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 16); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 16) }.padding(.horizontal, -22) }
            }
        }
        .buttonStyle(PrimaryCapsuleButtonStyle())
        .disabled(act.kind == .starting || act.kind == .installing)
        .animation(Self.change, value: act.title)
        .help(act.kind == .stop ? L("Spiel beenden (⌘.)") : act.kind == .runs ? L("Spiel nach vorn holen") : "")
        .accessibilityLabel(act.title)
        .sheet(item: $buying) { SteamShopSheet($0) }
    }

    private var words: some View {
        Label { Text(act.title) } icon: {
            Icon(nudge ? "play.fill" : act.icon)
                .keyframeAnimator(initialValue: 0.0, trigger: nudges) { c, x in c.offset(x: x) } keyframes: { _ in
                    CubicKeyframe(3, duration: 0.12)
                    CubicKeyframe(0, duration: 0.2)
                }
        }
    }

    private struct Turn: Transition {
        var way: FlowWay
        func body(content: Content, phase: TransitionPhase) -> some View {
            let w: Double = way.forward ? 1 : -1
            content.opacity(phase.isIdentity ? 1 : 0)
                .scaleEffect(x: phase.isIdentity ? 1 : 0.7, anchor: .center)
                .offset(x: phase == .willAppear ? 22 * w : phase == .didDisappear ? -22 * w : 0)
                // The old words are gone before the new ones can be read.
                .animation(phase == .didDisappear ? .easeIn(duration: 0.11) : .smooth(duration: 0.27).delay(0.07), value: phase)
        }
    }

    private func press() {
        Haptics.thump()
        switch act.kind {
        case .loads: nav.go(.downloads)
        case .locked: if let lock = store.lock(entry) { store.family.question = .init(entry: entry, lock: lock) {} }
        case .stop: if let id = entry.gameID { store.stop(id) }
        case .runs: if let id = entry.appID { MacGames.shared.bringForward(id) }
        case .play:
            if !lessMotion {
                nudge = true; nudges += 1
                Task { try? await Task.sleep(for: .milliseconds(320)); withAnimation(Self.change) { nudge = false } }
            }
            store.play(entry)
        case .install: InstallButton.install(entry, store, nav)
        case .buy: buying = entry
        case .starting, .installing: break
        }
    }
}

/// Play, starting, or stop: the one button for a game wherever it shows.
struct PlayButton: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    var help = ""
    /// The triangle goes ahead and comes back before the hourglass takes its place.
    @State private var nudge = false
    @State private var nudges = 0
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        if let lock = store.lock(entry), entry.gameID.map(store.isRunning) != true {
            AskParentsButton(entry: entry, lock: lock)
        } else if let id = entry.gameID, store.isRunning(id) {
            Button("Beenden", icon: "stop.fill") { store.stop(id) }
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .help("Spiel beenden (⌘.)")
        } else if let id = entry.appID, entry.runsOnMac {
            Button("Läuft", icon: "play.fill") { MacGames.shared.bringForward(id) }
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .help("Spiel nach vorn holen")
        } else {
            let starting = entry.gameID.map(store.launching.contains) == true
            Button {
                Haptics.thump()
                if !reduceMotion {
                    nudge = true; nudges += 1
                    Task { try? await Task.sleep(for: .milliseconds(320)); nudge = false }
                }
                store.play(entry)
            } label: {
                Label { Text(starting ? "Startet …" : "Spielen") } icon: {
                    Icon(starting && !nudge ? "hourglass" : "play.fill")
                        .keyframeAnimator(initialValue: 0.0, trigger: nudges) { c, x in c.offset(x: x) } keyframes: { _ in
                            CubicKeyframe(3, duration: 0.12)
                            CubicKeyframe(0, duration: 0.2)
                        }
                }
            }
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .disabled(starting)
                .help(help)
            if starting, let id = entry.gameID, store.steamStarts[id] != nil { Button("Abbrechen") { store.cancelStart(id) }.buttonStyle(SoftButtonStyle()) }
        }
    }
}
