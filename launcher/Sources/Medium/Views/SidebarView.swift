import AppKit
import SwiftUI

/// Finder/Music-style sidebar: plain SF Symbols that take the system accent colour.
struct SidebarView: View {
    @Environment(LibraryStore.self) private var store
    @Binding var selection: SidebarItem?
    @State private var showNewBottle = false
    @State private var bottleToRemove: Bottle?

    var body: some View {
        List(selection: $selection) {
            Section("Mediathek") {
                row("Alle Spiele", "square.grid.2x2", .allGames)
                row("Zuletzt gespielt", "clock", .recent)
                row("Favoriten", "star", .favorites)
                row("Probleme", "exclamationmark.triangle", .problems)
            }

            Section("Quellen") {
                Label("Steam", systemImage: "cloud")
                    .badge(store.steamOwned.isEmpty ? nil : Text("\(store.steamOwned.count)"))
                    .tag(SidebarItem.steam)
            }

            // The add button lives in the section header, not the toolbar: a sidebar toolbar item
            // moves into the list column when the sidebar is hidden and squeezes its title.
            Section {
                ForEach(store.bottles) { bottle in
                    Label(bottle.name, systemImage: "shippingbox")
                        .badge(store.games(for: .bottle(bottle.id)).count)
                        .tag(SidebarItem.bottle(bottle.id))
                        .contextMenu {
                            Button("Flasche im Finder zeigen") {
                                NSWorkspace.shared.activateFileViewerSelecting([bottle.prefixURL])
                            }
                            Divider()
                            Button("Flasche entfernen …", role: .destructive) { bottleToRemove = bottle }
                                .disabled(store.bottles.count <= 1)
                        }
                }
            } header: {
                HStack {
                    Text("Flaschen")
                    Spacer()
                    Button("Neue Flasche", systemImage: "plus") { showNewBottle = true }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Neue Flasche anlegen (⇧⌘N)")
                }
            }

            Section("System") {
                Label("Laufzeit", systemImage: "square.stack.3d.up")
                    .badge(missingRuntimeCount > 0 ? Text("\(missingRuntimeCount) fehlen") : nil)
                    .tag(SidebarItem.runtime)
                Label("Systemcheck", systemImage: "checkmark.shield")
                    .tag(SidebarItem.systemCheck)
            }
        }
        .listStyle(.sidebar)
        .sheet(isPresented: $showNewBottle) {
            NewBottleSheet { selection = .bottle($0) }
        }
        .focusedSceneValue(\.showNewBottle, $showNewBottle)
        .confirmationDialog("Flasche „\(bottleToRemove?.name ?? "")“ entfernen?",
                            isPresented: Binding(get: { bottleToRemove != nil }, set: { if !$0 { bottleToRemove = nil } }),
                            presenting: bottleToRemove) { b in
            Button("In den Papierkorb legen", role: .destructive) {
                if selection == .bottle(b.id) { selection = .allGames }
                store.removeBottle(b.id)
            }
        } message: { _ in
            Text("Die Windows-Umgebung mit allen installierten Programmen wird in den Papierkorb gelegt.")
        }
    }

    private func row(_ title: String, _ symbol: String, _ item: SidebarItem) -> some View {
        let n = store.games(for: item).count
        return Label(title, systemImage: symbol)
            .badge(n)
            .tag(item)
    }

    private var missingRuntimeCount: Int { store.missingRuntime.count }
}
