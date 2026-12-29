import SwiftUI

/// Where the window is, and the way back. One object, so menu commands, the top bar and pages agree.
@MainActor @Observable
final class Navigation {
    /// Counts the changes of page; everything below reads it. SwiftUI may draw in the middle of a change, before a value is
    /// set, and then never hears of the new one: Back was missing, or the library stood where a game should be. Raised
    /// last (`turn`), it has whoever read too early read again.
    private var steps = 0
    private var itemNow: Place = .home
    var item: Place { get { _ = steps; return itemNow } set { itemNow = newValue } }
    private var gameIDNow: Game.ID?
    var gameID: Game.ID? { get { _ = steps; return gameIDNow } set { gameIDNow = newValue } }
    private var steamAppIDNow: SteamApp.ID?
    var steamAppID: SteamApp.ID? { get { _ = steps; return steamAppIDNow } set { steamAppIDNow = newValue } }
    /// In Cover Flow: the selected game's page is open on top of the covers.
    /// The cover in the middle of Home, still there when you come back.
    @ObservationIgnored let homeCovers = FlowSelection()
    private var showsPageNow: Bool = false
    var showsPage: Bool { get { _ = steps; return showsPageNow } set { showsPageNow = newValue } }
    var shopPart = ShopPart.discover
    /// What was looked for in the shop; still there on the way back from a game.
    var shopQuery = Offers.Query()
    var shopFilters = false
    private var settingsPageNow: SettingsPage?
    var settingsPage: SettingsPage? { get { _ = steps; return settingsPageNow } set { settingsPageNow = newValue } }
    /// Covers on the whole screen, for a controller (BigPictureView).
    private var bigPictureNow: Bool = false
    private(set) var bigPicture: Bool { get { _ = steps; return bigPictureNow } set { bigPictureNow = newValue } }
    /// A store's page inside Medium: with a controller in hand no browser helps.
    var web: WebVisit?
    private var madeFullScreen = false
    /// The row and covers Big Picture stood at, for the way back from another page.
    @ObservationIgnored let big = BigShelves()
    var showAddGame = false
    /// Dropped onto the window: the sheet begins with it.
    @ObservationIgnored var dropped: URL?
    /// A program to add, or a disc from a friend. Everything else goes back where it came from.
    func take(dropped urls: [URL]) -> Bool {
        if let disc = urls.first(where: { $0.pathExtension.lowercased() == "medium" }) { Arrivals.shared.take([disc]); return true }
        guard let program = urls.first(where: { ["exe", "msi", "app"].contains($0.pathExtension.lowercased()) }) else { return false }
        dropped = program; showAddGame = true
        return true
    }
    var showNewBottle = false
    /// Something for a friend, or from one.
    var sending: Parcel?
    var gifting: CatalogEntry?
    var receiving = false
    /// The user says what is wrong with Medium.
    var reporting = false
    /// What a link or a file brought.
    var arrived: String?
    var showGameSettings = false
    /// The search over everything lies on top of the page (SearchView).
    private var searchingNow: Bool = false
    private(set) var searching: Bool { get { _ = steps; return searchingNow } set { searchingNow = newValue } }
    private var bottleFilter: Bottle.ID?

    /// One stop on the way back.
    private struct Stop {
        var item: Place
        var gameID: Game.ID?, steamAppID: SteamApp.ID?
        var showsPage = false
        var settingsPage: SettingsPage?

        /// Two stops look the same when nothing visible differs. The chosen cover alone is no step, and
        /// neither is a section of the settings: Back leaves them at once.
        func looksLike(_ o: Stop) -> Bool {
            item == o.item && showsPage == o.showsPage
                && (!showsPage || (gameID == o.gameID && steamAppID == o.steamAppID))
        }
    }
    private var trail: [Stop] = []
    /// The last change of page was a step back.
    private(set) var cameBack = false
    /// The page that shows, for the keys: they find their place on it again.
    var pageKey: String { "\(item) \(showsPage ? "\(gameID?.uuidString ?? "") \(steamAppID ?? 0)" : "") \(searching) \(bigPicture)" }
    /// The last step forward began on the covers: they hand their case to the page.
    private(set) var cameFromCovers = false

    private var here: Stop {
        Stop(item: item, gameID: gameID, steamAppID: steamAppID, showsPage: showsPage, settingsPage: settingsPage)
    }

    /// What the page is called where only times are kept: never which game or collection.
    private var pageWord: String {
        if searching { return "Search" }
        if showsPage { return "Game" }
        return switch item {
        case .home: "Home"; case .shop: "Shop"; case .wishes: "Wishlist"; case .friends: "Friends"; case .settings: "Settings"; case .downloads: "Downloads"
        default: "Library"
        }
    }
    var isHome: Bool { item == .home && !searching }
    var canGoBack: Bool { searching || item != .home }

    private func turn(_ duration: Double = 0.4, _ change: () -> Void) {
        FullScreen.shared.hold()
        withAnimation(.smooth(duration: duration)) { change(); steps += 1 }
        Timing.turned(to: pageWord)
    }

    /// Every step forward goes through here, so that Back always finds its way.
    private func move(_ duration: Double = 0.4, _ change: () -> Void) {
        let before = here
        cameFromCovers = item == .home && !searching
        cameBack = false
        turn(duration) { searching = false; change() }
        guard !before.looksLike(here) else { return }
        if item == .home, !showsPage { trail = [] } else { trail.append(before); trail = trail.suffix(40) }
    }

    /// One step back; from a page nothing led to, Home.
    func back() {
        cameBack = true
        if searching { closeSearch(); return }
        turn {
            guard let s = trail.popLast() else { item = .home; showsPage = false; settingsPage = nil; return }
            item = s.item; gameID = s.gameID; steamAppID = s.steamAppID
            showsPage = s.showsPage; settingsPage = s.settingsPage
        }
    }

    func home() { go(.home) }

    func search() { turn(0.3) { searching = true } }
    func closeSearch() { turn(0.25) { searching = false } }

    func enterBigPicture() {
        guard !bigPicture else { return }
        trail = []
        let screen = (FullScreen.shared.window?.screen ?? .main)?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        Accessible.sofa(true, tv: screen.map { CGDisplayIsBuiltin($0) == 0 } ?? false)
        turn { searching = false; showsPage = false; settingsPage = nil; item = .home; bigPicture = true }
        if !FullScreen.shared.isFull { madeFullScreen = true; FullScreen.shared.toggle(own: true) }
    }

    func leaveBigPicture() {
        guard bigPicture else { return }
        Accessible.sofa(false)
        turn { bigPicture = false }
        if madeFullScreen { FullScreen.shared.leave() }
        madeFullScreen = false
    }

    func go(_ item: Place) {
        move {
            // Home first: drawn in the middle of the change, a game's page would otherwise build its whole catalogue on its way out.
            if item == .home { self.item = item }
            showsPage = false
            settingsPage = nil
            self.item = item
        }
    }

    /// The main places in the order of the bar, for the shoulder buttons of a controller.
    static let places: [Place] = [.home, .allGames, .shop, .wishes, .friends, .downloads, .settings]
    /// The place whose word is lit: a game's page belongs to the library.
    var place: Place { Self.places.contains(item) ? item : .allGames }

    func step(_ n: Int) {
        guard let i = Self.places.firstIndex(of: place), Self.places.indices.contains(i + n) else { return }
        Haptics.tick()
        go(Self.places[i + n])
    }

    func open(game id: Game.ID) { move { item = .allGames; gameID = id; showsPage = true } }
    func open(steam id: SteamApp.ID) { move { item = .steam; steamAppID = id; showsPage = true } }
    func open(settings page: SettingsPage?) { move { item = .settings; settingsPage = page; showsPage = false } }
    /// The setting a search led to: its page scrolls there and lights it up once.
    private(set) var sought: SettingEntry?
    func open(setting s: SettingEntry) {
        if item == .settings, !searching { withAnimation(.smooth(duration: 0.25)) { settingsPage = s.page } } else { open(settings: s.page) }
        sought = s
    }
    func found(_ s: SettingEntry) { if sought == s { sought = nil } }

    func open(_ e: CatalogEntry) {
        if let id = e.gameID { open(game: id) } else if let id = e.appID { open(steam: id) }
    }

    /// Opens a game's page without leaving its catalogue.
    func open(_ e: CatalogEntry, in catalog: Place) { move { select(e); item = catalog; showsPage = true } }

    /// Chooses a game in a catalogue; no step of its own.
    func select(_ e: CatalogEntry) {
        gameID = e.gameID
        if let id = e.appID { steamAppID = id }
    }

    /// The open page's game is gone: its catalogue takes over.
    func closePage() { turn { showsPage = false } }

    func showGames(of bottle: Bottle.ID) { bottleFilter = bottle; go(.allGames) }
    func takeBottleFilter() -> Bottle.ID? { defer { bottleFilter = nil }; return bottleFilter }

    /// The game the "Spiel" menu acts on: the one a page or the covers show.
    func visibleGame(_ store: LibraryStore) -> Game.ID? {
        switch item {
        case .home, .downloads, .settings, .shop, .wishes, .friends: nil
        case .steam: store.games.first { $0.steamAppID != nil && $0.steamAppID == steamAppID }?.id
        default: gameID
        }
    }
}
