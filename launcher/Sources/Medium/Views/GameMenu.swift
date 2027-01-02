import AppKit
import SwiftUI

/// What a game's context menu asks for before it acts; `gameMenuAsks` shows the questions.
@MainActor @Observable
final class GameMenuAsks {
    var removing: Game?
    var collecting: CatalogEntry?
}

/// A right click on a cover.
struct GameMenu: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var entry: CatalogEntry
    var asks: GameMenuAsks

    var body: some View {
        if entry.gameID != nil || (entry.installed && entry.appID != nil) {
            Button("Spielen") { store.play(entry) }
                .disabled(entry.gameID.map { store.isRunning($0) || store.launching.contains($0) } ?? false)
        }
        if store.family.isOn, store.lock(entry) == nil { Button("Für Medium Mini sperren") { store.family.block(entry); store.refreshJunior() } }
        if entry.owned {
            Button(store.isFavorite(entry) ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") { store.toggleFavorite(entry) }
            CollectionMenu(entry: entry) { asks.collecting = entry }
            StageMenu(entry: entry)
        } else if let id = entry.appID {
            Button("Nicht mehr vorschlagen") { store.dislike(id) }
        }
        if !store.family.isOn {
            Menu("Teilen") {
                Button("Spiel empfehlen …") { nav.sending = Parcel(kind: .game, games: [entry.parcelItem]) }
                Button("Hülle verschenken …") { nav.gifting = entry }
            }
        }
        if let g = store.games.first(where: { $0.id == entry.gameID }) {
            if !store.family.isOn { Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: g.exePath)]) } }
            Divider()
            Button("Aus Mediathek entfernen …", role: .destructive) { asks.removing = g }
        } else if let app = entry.appID.flatMap(store.steamApp) {
            Button("Im Steam-Shop öffnen") { NSWorkspace.shared.open(app.storeURL) }
        }
    }
}

extension View {
    /// The dialogs behind `GameMenu`, once per page.
    func gameMenuAsks(_ asks: GameMenuAsks) -> some View { modifier(GameMenuDialogs(asks: asks)) }
}

private struct GameMenuDialogs: ViewModifier {
    @Environment(LibraryStore.self) private var store
    @Bindable var asks: GameMenuAsks

    func body(content: Content) -> some View {
        content
            .sheet(item: $asks.collecting) { NewCollectionSheet(entry: $0) }
            .confirmationDialog("„\(asks.removing?.name ?? "")“ aus der Mediathek entfernen?",
                                isPresented: Binding(get: { asks.removing != nil }, set: { if !$0 { asks.removing = nil } }),
                                presenting: asks.removing) { game in
                Button("Entfernen", role: .destructive) { store.asParent(store.entry(game)) { store.remove([game.id]) } }
            } message: { _ in
                Text("Die Spieldateien bleiben auf deinem Mac.")
            }
    }
}
