import AppKit
import SwiftUI

@main
struct MediumApp: App {
    @State private var store = LibraryStore()
    @FocusedValue(\.selectedGameID) private var selectedGameID
    @FocusedValue(\.showAddGame) private var showAddGame
    @FocusedValue(\.showNewBottle) private var showNewBottle
    @FocusedValue(\.showGameSettings) private var showGameSettings

    init() {
        // Hard rule 1: never run translated. Refuse to start under Rosetta.
        precondition(!SystemInfo.selfTranslated, "Medium must not run under Rosetta.")
        // A bare SPM executable starts as a background process; make it a regular app.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Medium", id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Spiel hinzufügen …") { showAddGame?.wrappedValue = true }
                    .keyboardShortcut("o")
                    .disabled(showAddGame == nil)
                Button("Neue Flasche …") { showNewBottle?.wrappedValue = true }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(showNewBottle == nil)
            }
            CommandMenu("Spiel") {
                Button("Spielen") { if let id = selectedGameID { store.play(id) } }
                    .keyboardShortcut("r")
                    .disabled(selectedGameID == nil || store.running[selectedGameID!] != nil)
                Button("Beenden") { if let id = selectedGameID { store.stop(id) } }
                    .keyboardShortcut(".")
                    .disabled(selectedGameID.flatMap { store.running[$0] } == nil)
                Button("Spieleinstellungen …") { showGameSettings?.wrappedValue = true }
                    .keyboardShortcut("i")
                    .disabled(showGameSettings == nil)
                Divider()
                Button("Laufzeit erneut prüfen") { store.refreshSystem() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
            SidebarCommands()
            InspectorCommands()
        }

        Settings {
            SettingsView()
                .environment(store)
        }
    }
}

struct SelectedGameKey: FocusedValueKey { typealias Value = Game.ID }
struct ShowAddGameKey: FocusedValueKey { typealias Value = Binding<Bool> }
struct ShowNewBottleKey: FocusedValueKey { typealias Value = Binding<Bool> }
struct ShowGameSettingsKey: FocusedValueKey { typealias Value = Binding<Bool> }

extension FocusedValues {
    var selectedGameID: Game.ID? {
        get { self[SelectedGameKey.self] }
        set { self[SelectedGameKey.self] = newValue }
    }
    var showAddGame: Binding<Bool>? {
        get { self[ShowAddGameKey.self] }
        set { self[ShowAddGameKey.self] = newValue }
    }
    var showNewBottle: Binding<Bool>? {
        get { self[ShowNewBottleKey.self] }
        set { self[ShowNewBottleKey.self] = newValue }
    }
    var showGameSettings: Binding<Bool>? {
        get { self[ShowGameSettingsKey.self] }
        set { self[ShowGameSettingsKey.self] = newValue }
    }
}
