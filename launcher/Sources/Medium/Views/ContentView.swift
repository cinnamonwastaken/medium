import AppKit
import SwiftUI

/// The window: one page under a slim bar, a game's art behind everything.
struct ContentView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @AppStorage("didOnboard") private var didOnboard = false
    /// The game that is starting, and where its case stood.
    @State private var asksForReports = false
    @State private var offered: ReportDraft?
    @State private var recap: Recap?
    @State private var starting: Game?
    @State private var startedFrom: DiscHandover.Disc?
    @State private var backdrop = WindowBackdrop()
    @State private var opening = Opening.plays
    /// The opening is over, but its word may still be on its way out.
    @State private var curtain = Opening.plays
    /// A test copy asked for the introduction (`Showing`).
    @State private var asked = Showing.introduction
    private var eggs: Eggs { .shared }
    /// The page is there, still behind the opening.
    @State private var built = !Opening.plays
    @State private var homeBuilt = false
    @AppStorage(Preferences.Key.textSize) private var textSize = Accessible.TextSize.normal
    @AppStorage(Preferences.Key.boldText) private var boldText = false
    /// Medium was replaced by a newer copy: the welcome shows again, short this time.
    @State private var renewed = false
    @Environment(\.lessMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow
    @State private var updater = Updater.shared

    var body: some View {
        @Bindable var store = store
        @Bindable var nav = nav
        @Bindable var updater = updater
        // Fonts are made when a view is drawn: another text size builds the pages anew.
        let fonts = "\(textSize.rawValue) \(boldText) \(nav.bigPicture)"
        ZStack {
            if !built {
                Color.black
            } else if welcomes {
                WelcomeView(renewed: isShort) { renewed = false; asked = false }.id(fonts).font(.ui(.body)).transition(.opacity)
            } else if nav.bigPicture, nav.item == .home, !nav.searching {
                BigPictureView().id(fonts).font(.ui(.body))
                    .transition(.asymmetric(insertion: DiscHandover.isPending ? .identity : .opacity, removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else {
                // Pages lie over an empty colour: the window would otherwise measure them once more for their ideal size.
                Color.clear.overlay {
                    ZStack {
                        let home = nav.item == .home
                        if !nav.bigPicture, home || homeBuilt {
                            KeptHome(active: home && !nav.searching).ignoresSafeArea().zIndex(home ? 1 : 0)   // on the way back the case flies over the fading page
                                .accessibilityHidden(!home).onAppear { homeBuilt = true }
                        }
                        if !home { page.geometryGroup().id(pageID).transition(nav.showsPage ? .asymmetric(insertion: nav.cameFromCovers ? .identity : .opacity, removal: .opacity.animation(.easeOut(duration: 0.12))) : .page) }   // a game's art stays put, only its case comes in
                    }
                }
                .modifier(PageEnds(nav: nav))
                .opacity(nav.searching ? 0 : 1)   // search stands on the blurred art alone
                .disabled(nav.searching)
                .accessibilityHidden(nav.searching)
                .overlay { if nav.searching { SearchView().transition(.opacity) } }
                .safeAreaInset(edge: .top, spacing: 0) {
                    ZStack { if nav.bigPicture { BigBar().padding(.horizontal, HomeLayout.margin).padding(.top, FullScreen.shared.isOn ? FullScreen.shared.strip + 14 : 42).padding(.bottom, 24) } else { TopBar(place: nav.item, searching: nav.searching) } }.background(alignment: .top) {
                        // The words stay readable on bright art.
                        LinearGradient(colors: [.black.opacity(0.6), .black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: (nav.bigPicture ? 120 : 66) + FullScreen.shared.strip).allowsHitTesting(false)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { if nav.bigPicture, ControllerMonitor.hasPad { PageHints() } }
                .ignoresSafeArea(edges: .top)   // the bar takes the title bar's place
                .background { escape }
                .id(fonts).font(.ui(.body))
                .transition(nav.bigPicture && nav.showsPage ? .asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.12))) : .opacity)
            }
        }
        .overlay {
            if curtain {
                OpeningView(reduceMotion: reduceMotion) {
                    build()
                    Task {   // after Home's shelves, before the word goes
                        try? await Task.sleep(for: .milliseconds(750))
                        if opening, !welcomes { Rehearsal.now(store, nav) }
                    }
                } done: {
                    build()
                    if !welcomes, nav.isHome { CoverStageView.comeIn() }
                    opening = false
                    Calm.isOpen()
                } gone: { curtain = false }
                .ignoresSafeArea()
            }
        }
        .overlay { if didOnboard, !opening, !renewed, !asked { CouchMode() } }
        .overlay {
            if let g = starting {
                LaunchView(game: g, from: startedFrom) { withAnimation(.smooth(duration: 0.35)) { starting = nil } }
                    .id(g.id).ignoresSafeArea().transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .overlay { if eggs.disc { DiscEgg { withAnimation(.smooth(duration: 0.3)) { eggs.disc = false } }.ignoresSafeArea().transition(.opacity) } }
        .onChange(of: nav.pageKey) { old, new in
            guard !nav.searching, let w = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain && PageKeys.existing($0) != nil }) else { return }
            PageKeys.of(w).arrive(from: old, to: new, back: nav.cameBack)
        }
        .onChange(of: starting == nil) { if starting == nil { DiscHandover.putBack() } }
        .onChange(of: store.launching) { old, new in
            if let id = new.subtracting(old).first, let g = store.games.first(where: { $0.id == id }), !store.usesVM {
                startedFrom = DiscHandover.spot(store.entry(g).art)
                starting = g
            } else if let g = starting, !new.contains(g.id) {
                Task {   // the process is there, its window follows
                    if store.isRunning(g.id) { try? await Task.sleep(for: .seconds(2.5)) }
                    if starting?.id == g.id, !store.launching.contains(g.id) { withAnimation(.smooth(duration: 0.5)) { starting = nil } }
                }
            }
        }
        .animation(.smooth(duration: 0.4), value: didOnboard)
        .background { WindowWatcher().frame(width: 0, height: 0).accessibilityHidden(true) }
        .background { WindowBackdropView(backdrop: backdrop, onHome: didOnboard && nav.isHome && !nav.bigPicture).ignoresSafeArea() }
        // Always dark: every page sits on game art, and switching looks between pages flickered.
        .preferredColorScheme(.dark)
        .environment(backdrop)
        .task {
            PadInput.shared.start(nav)
            eggs.start(nav)
            PhoneLink.shared.start(store)
            Notices.ready(store, nav) { openWindow(id: "main") }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in nav.leaveBigPicture() }
        .task { if !Opening.plays { Calm.isOpen() } }
        .task { if await Calm.after(4) { await store.checkForRuntime() } }
        .task { if await Calm.after(4) { await FriendWatch.shared.run(store) } }
        .task { DiscordStatus.shared.follow(store) }
        .task(id: store.steamID) { if !store.steamID.isEmpty, await Calm.after(5) { await store.shop.refreshWishes(store, force: store.shop.fromSteam.isEmpty) } }
        .task { if await Calm.after(1.5) { await store.refreshSteamIfNeeded() } }
        .task { await SteamPicks.shared.restore(store) }
        .task { await store.loadSessions() }
        .task { await Rehearsal.run(store, nav) }
        .task { if await Calm.after(3) { await store.free.watch(store) } }
        .task { if await Calm.after(3) { await store.shop.watch(store) } }
        // The shop's first list is there before somebody opens it.
        .task { if await Calm.after(6), !store.anyGameRunning, store.launching.isEmpty { await store.shop.load(.top) } }
        .task { MacPrograms.add(to: store); await store.adoptRunningGames() }
        .task { await store.loadJunior() }
        .task {
            guard await Calm.after(2) else { return }
            await updater.watch(calm: { !store.anyGameRunning && store.launching.isEmpty }, free: { isFree })
        }
        .onChange(of: store.family.ages) { store.refreshJunior() }
        .sheet(item: Binding { store.family.question } set: { store.family.question = $0 }) { JuniorQuestionSheet(question: $0) }
        .task {
            guard await Calm.after(4) else { return }
            await store.refreshPicks()
            // Its cold start keeps the processor busy for ten seconds and more: not while somebody looks through the covers.
            guard await Calm.after(8, idle: 3), store.launching.isEmpty, !store.anyGameRunning else { return }
            await store.prestartSteam()
        }
        .task { await backdrop.follow(store.playedGames.first?.art, fallback: true) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.watchSteam()
            Task { await store.collectSessions() }
        }
        .sheet(item: $nav.web) { SteamShopSheet($0) }
        .dropDestination(for: URL.self) { urls, _ in if didOnboard, !opening { _ = nav.take(dropped: urls) } }
        .sheet(isPresented: $nav.showAddGame) { AddGameSheet { nav.open(game: $0) } }
        .sheet(isPresented: $nav.showNewBottle) { NewBottleSheet { _ in nav.open(settings: .bottles) } }
        .sheet(isPresented: $updater.offering) { UpdateSheet() }
        .sheet(isPresented: $asksForReports) { CrashReportSheet() }
        .task { await askForReports() }
        .sheet(isPresented: $nav.reporting) { ProblemSheet() }
        .sheet(item: $offered) { ReportOfferSheet(draft: $0) }
        .task { await Reports.lookForCrash(sample: store.games.first { $0.steamAppID != nil }) }
        .task(id: ReportOffer.shared.pending?.id) { await offerReport() }
        .sheet(item: $recap) { RecapSheet(recap: $0) }
        .task(id: store.recap?.id) { await showRecap() }
        .sheet(item: $nav.sending) { SendSheet($0) }
        .sheet(item: $nav.gifting) { DesignSheet(gift: $0) }
        .sheet(isPresented: $nav.receiving, onDismiss: { nav.arrived = nil }) { ReceiveSheet(text: nav.arrived) }
        .onChange(of: arrivalReady, initial: true) { if arrivalReady { receive() } }
        .environment(backdrop)   // once more: the sheets above take their colours from it
        .alert("Etwas hat nicht geklappt",
               isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.lastError ?? "")
        }
    }

    /// Nothing is in the way of a pop-up that nobody asked for.
    private var isFree: Bool {
        guard let window = FullScreen.shared.window, window.isVisible, window.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
        return didOnboard && !opening && !renewed && !asked && !eggs.disc && !nav.bigPicture && starting == nil
    }

    /// Once, after a quiet moment; not in the same round as the introduction, and never to a child.
    private func askForReports() async {
        guard !CrashReports.wasAsked, didOnboard, CrashReports.mayAsk else { return }
        var quiet = 0
        while quiet < 1 {   // right after the start, but not in the middle of something
            guard (try? await Task.sleep(for: .seconds(2))) != nil, !CrashReports.wasAsked else { return }
            quiet = isFree && NSApp.isActive && !store.family.isOn && !store.anyGameRunning && store.launching.isEmpty ? quiet + 1 : 0
        }
        asksForReports = true
    }

    /// Something went wrong just now: asked once the view is free again.
    private func offerReport() async {
        while ReportOffer.shared.pending != nil {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            if ReportOffer.shared.isStale || store.family.isOn { ReportOffer.shared.drop(); return }
            guard CrashReports.wasAsked || ProcessInfo.processInfo.environment["MEDIUM_REPORTS"] == "offer", isFree, NSApp.isActive, !store.anyGameRunning, store.launching.isEmpty, let d = ReportOffer.shared.pending else { continue }
            offered = d; ReportOffer.shared.drop()
        }
    }

    /// The card of the round that just ended: once, when the view is free, and after a report's question.
    private func showRecap() async {
        while let card = store.recap {
            guard !card.isStale(), Preferences.recap, !store.family.isOn, store.games.contains(where: { $0.id == card.game }) else { store.recap = nil; return }
            if isFree, NSApp.isActive, !asksForReports, offered == nil, ReportOffer.shared.pending == nil, !store.anyGameRunning, store.launching.isEmpty {
                recap = card; store.recap = nil; return
            }
            guard (try? await Task.sleep(for: .seconds(NSApp.isActive ? 1 : 3), tolerance: .milliseconds(500))) != nil else { return }
        }
    }

    /// The introduction shows, or after an update its short form.
    private var welcomes: Bool { !didOnboard || renewed || asked }
    private var isShort: Bool { asked ? Showing.what?.name == "news" : renewed && didOnboard }

    /// A friend's disc has come, and nothing is in its way.
    private var arrivalReady: Bool { Arrivals.shared.text != nil && built && !opening && !welcomes && starting == nil }
    private func receive() {
        guard let text = Arrivals.shared.text else { return }
        Arrivals.shared.text = nil
        guard !store.family.isOn else { store.lastError = L("In Medium Mini kommen keine Discs von Freunden an."); return }
        guard nav.receiving || nav.sending != nil || nav.gifting != nil else { nav.arrived = text; nav.receiving = true; return }
        nav.receiving = false; nav.sending = nil; nav.gifting = nil
        Task { try? await Task.sleep(for: .milliseconds(450)); nav.arrived = text; nav.receiving = true }
    }

    private func build() {
        guard !built else { return }
        renewed = didOnboard && Changelog.fresh != nil
        WordHandover.shared.spot = nil
        WordHandover.shared.isComing = welcomes && !isShort && !(asked && !Showing.startsAtHello)
        built = true
        Timing.homeStands()
    }

    /// Pages that share one view (the settings pages, a catalogue's games) switch inside it.
    private var pageID: Place { nav.item }

    /// Esc goes back from everywhere, whatever has the focus.
    private var escape: some View {
        Button("Zurück") { nav.back() }
            .keyboardShortcut(.cancelAction)
            .disabled(!nav.canGoBack || eggs.disc)
            .opacity(0)
            .focusable(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var page: some View {
        switch nav.item {
        case .home: EmptyView()
        case .downloads: DownloadsView()
        case .settings: SettingsPageView()
        case .shop: ShopView()
        case .wishes: WishesView()
        case .friends: FriendsView()
        default: CatalogView(item: nav.item)
        }
    }
}

extension View {
    /// Fades the view out towards its top and bottom edges, so scrolled content dissolves instead of
    /// being cut. A static mask: composited on the GPU, no cost at rest.
    func softEdges(top: CGFloat, bottom: CGFloat) -> some View {
        mask {
            VStack(spacing: 0) {
                // Nothing shines through behind the words in the bar.
                Color.clear.frame(height: FullScreen.shared.strip)
                // Ends above a page's title, which stands right below the bar.
                LinearGradient(stops: [.init(color: .clear, location: 0.68), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: top)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: bottom)
            }
            .ignoresSafeArea()
        }
    }
}

/// In Big Picture a page ends above the line of buttons, and below the bar unless a game's art lies behind it.
/// Elsewhere nothing: a mask has the whole page drawn a second time.
private struct PageEnds: ViewModifier {
    var nav: Navigation

    func body(content: Content) -> some View {
        if nav.bigPicture {
            let under = !nav.showsPage
            content.mask {
                VStack(spacing: 0) {
                    if under { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12) }
                    Color.black
                    if ControllerMonitor.hasPad {
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 44)
                        Color.clear.frame(height: 52)
                    }
                }
                .ignoresSafeArea(edges: under ? [.horizontal, .bottom] : .all)
            }
        } else { content }
    }
}
