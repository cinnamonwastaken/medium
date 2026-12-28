import AppKit
import SwiftUI

@main
struct MediumApp: App {
    /// Stands first: whatever goes wrong while the rest is built is in it too.
    private let reports: Void = CrashReports.follow()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = LibraryStore()
    @State private var nav = Navigation()
    /// Opened from the disk image, and it is to stay there.
    @State private var stays = false
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preferences.Key.menuBar) private var menuBar = ProcessInfo.processInfo.environment["MEDIUM_QUIET"] == nil

    init() {
        // Hard rule 1: never run translated. Refuse to start under Rosetta.
        precondition(!SystemInfo.selfTranslated, "Medium must not run under Rosetta.")
        // A bare SPM executable starts as a background process; make it a regular app.
        #if DEBUG
        // Screenshots of test copies: no Dock icon, no focus taken.
        let quiet = ProcessInfo.processInfo.environment["MEDIUM_QUIET"] != nil
        #else
        let quiet = false
        #endif
        NSApplication.shared.setActivationPolicy(quiet ? .accessory : .regular)
        let disc = Designs.shared.common.disc
        Task.detached(priority: .userInitiated) { _ = DiscLayer.still(disc) }
    }

    var body: some Scene {
        // One window: pages, downloads and settings all live in it.
        Window("Medium", id: "main") {
            AccessibleRoot { if MoveIn.needed, !stays { InstallerView { withAnimation { stays = true } } } else { ContentView() } }
                .environment(store)
                .environment(nav)
                .font(.ui(.body))
                .frame(minWidth: 940, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 820)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Einstellungen …") { show { nav.open(settings: nil) } }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("Spiel hinzufügen …") { show { nav.showAddGame = true } }.keyboardShortcut("o")
                Button("Von einem Freund …") { show { nav.receiving = true } }.keyboardShortcut("v", modifiers: [.command, .shift]).disabled(store.family.isOn)
                Button("Neue Flasche …") { show { nav.showNewBottle = true } }.keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(after: .textEditing) {
                Button("Spiele durchsuchen") { show { nav.search() } }.keyboardShortcut("f")
            }
            CommandGroup(before: .sidebar) {
                BackCommand(nav: nav)
                Button("Übersicht") { show { nav.home() } }.keyboardShortcut("h", modifiers: [.command, .shift])
                Divider()
                Button("Mediathek") { show { nav.go(.allGames) } }.keyboardShortcut("1")
                Button("Shop") { show { nav.go(.shop) } }.keyboardShortcut("2")
                Button("Wunschliste") { show { nav.go(.wishes) } }.keyboardShortcut("3")
                Button("Freunde") { show { nav.go(.friends) } }.keyboardShortcut("4")
                Button("Steam") { show { nav.go(.steam) } }.keyboardShortcut("5")
                Button("Downloads") { show { nav.go(.downloads) } }.keyboardShortcut("6")
                Divider()
                Button("Ganzer Bildschirm") { show { FullScreen.shared.toggle() } }.keyboardShortcut("f", modifiers: [.command, .control])
                Button("Big Picture") { show { nav.bigPicture ? nav.leaveBigPicture() : nav.enterBigPicture() } }.keyboardShortcut("b", modifiers: [.command, .shift])
                Divider()
            }
            CommandGroup(before: .help) { Button("Feedback und Probleme …") { show { nav.reporting = true } }.disabled(store.family.isOn) }
            CommandMenu("Spiel") { GameCommands(store: store, nav: nav) }
        }
        MenuBarExtra(isInserted: $menuBar) {
            AccessibleRoot { MenuBarView() }.environment(store).environment(nav).font(.ui(.body))
        } label: {
            Image(nsImage: Icons.menuImage("gamecontroller") ?? NSImage()).accessibilityLabel("Medium")
        }
        .menuBarExtraStyle(.window)
    }

    /// Menu commands work without a window too: they open it first.
    private func show(_ action: () -> Void) {
        openWindow(id: "main")
        action()
    }
}

/// A view of its own: what the app's body reads builds the whole window again when it changes.
private struct BackCommand: View {
    var nav: Navigation
    var body: some View { Button("Zurück") { nav.back() }.keyboardShortcut("[").disabled(!nav.canGoBack) }
}

/// The "Spiel" menu, apart from the app's body for the same reason: it follows the chosen game.
private struct GameCommands: View {
    var store: LibraryStore
    var nav: Navigation

    var body: some View {
        let game = nav.visibleGame(store)
        Group {
            Button("Spielen") { if let game = nav.visibleGame(store), !store.isRunning(game) { store.play(game) } }   // asked again: macOS keeps the menu of an earlier page
                .keyboardShortcut("r")
                .disabled(game.map(store.isRunning) ?? true)
            Button("Beenden") { if let game = nav.visibleGame(store) { store.stop(game) } }
                .keyboardShortcut(".")
                .disabled(game.map { !store.isRunning($0) } ?? true)
            Button("Spieleinstellungen …") {
                if let game = nav.visibleGame(store) {
                    if !nav.showsPage { nav.open(game: game) }
                    nav.showGameSettings = true
                }
            }
            .keyboardShortcut("i")
            .disabled(game == nil)
            Divider()
            Button("Steam schließen") { Task { await store.closeSteam() } }
                .disabled(!store.steamOpen || store.closingSteam || !store.steamRunning.isEmpty || !store.launching.isEmpty)
            Button("Laufzeit erneut prüfen") { store.refreshSystem() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
        }
    }
}
