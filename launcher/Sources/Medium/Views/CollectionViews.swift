import SwiftUI

/// Tick the games that belong to a collection, from everything the user has.
struct FillCollectionSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var id: GameCollection.ID
    @State private var text = ""
    @State private var all: [CatalogEntry] = []

    var body: some View {
        let c = store.collections.first { $0.id == id }
        let shown = text.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(text) }
        SheetFrame(c?.name ?? "", subtitle: L("Wähle alle Spiele, die hineingehören."), width: 620, height: 640) {
            PlainTextField(title: L("Suchen"), prompt: L("Spiel suchen"), text: $text)
            LazyVStack(spacing: 2) {
                if let c { ForEach(shown) { e in row(e, c) } }
            }
            if shown.isEmpty { Text("Kein Spiel heißt so.").foregroundStyle(QuietStyle()) }
        } footer: {
            if let c { Text(c.count == 1 ? L("1 Spiel") : L("\(c.count) Spiele")).rolls(Double(c.count)).foregroundStyle(QuietStyle()).frame(maxWidth: .infinity, alignment: .leading) }
            Button("Fertig") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle())
        }
        .onAppear {
            var seen: Set<String> = []
            all = (store.games.map { store.entry($0) } + store.steamCatalog.map { store.entry($0) })
                .filter { seen.insert($0.playKey).inserted }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private func row(_ e: CatalogEntry, _ c: GameCollection) -> some View {
        let on = store.isIn(e, c)
        return Button { Haptics.tick(); withAnimation(.smooth(duration: 0.15)) { store.toggle(e, in: id) } } label: {
            HStack(spacing: 14) {
                SteamArtImage(source: e.art)
                    .overlay { if e.art.isEmpty { Icon("gamecontroller").foregroundStyle(.white) } }
                    .frame(width: 92, height: 43).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .lifts(e.art)
                Text(e.name).font(.ui(15, .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Icon(on ? "checkmark.circle.fill" : "circle").font(.system(size: 18)).opacity(on ? 1 : 0.4)
            }
            .padding(.horizontal, 10).frame(height: 55).contentShape(Rectangle()).keyStop(corner: 14, look: .soft)
        }
        .buttonStyle(.plain).padding(.horizontal, -10)
        .accessibilityLabel(e.name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Star beside a game's other buttons, also for one that was never installed.
struct FavoriteButton: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    var body: some View {
        let on = store.isFavorite(entry)
        ArtCircleButton(title: on ? L("Aus Favoriten entfernen") : L("Zu Favoriten hinzufügen"), systemImage: on ? "star.fill" : "star") { Haptics.tick(); store.toggleFavorite(entry) }
    }
}

/// Beside the star: where the game stands. Shows the word once one is set.
struct StageButton: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    @State private var anchor = AnchorView.Box()

    var body: some View {
        let now = store.stage(of: entry)
        let items = Stage.allCases.map { s in
            ArtMenuItem(title: s.title, symbol: s.symbol, checked: s == now) { store.setStage(s == now ? nil : s, for: entry) }
        }
        Group {
            if let now {
                Button(now.title, icon: now.symbol) { ArtMenuPopup.show(items, below: anchor.view) }.buttonStyle(SoftButtonStyle())
            } else {
                ArtCircleButton(title: L("Markieren"), systemImage: "bookmark") { ArtMenuPopup.show(items, below: anchor.view) }
            }
        }
        .background(AnchorView(box: anchor))
    }
}

/// The same choice in a right click.
struct StageMenu: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    var body: some View {
        Menu("Markieren") {
            ForEach(Stage.allCases, id: \.self) { s in
                Toggle(s.title, isOn: Binding { store.stage(of: entry) == s } set: { store.setStage($0 ? s : nil, for: entry) })
            }
        }
    }
}

extension View {
    /// Asks before a collection goes.
    func collectionRemoval(_ asked: Binding<GameCollection?>, remove: @escaping (GameCollection) -> Void) -> some View {
        confirmationDialog("Sammlung „\(asked.wrappedValue?.name ?? "")“ löschen?", isPresented: Binding(get: { asked.wrappedValue != nil }, set: { if !$0 { asked.wrappedValue = nil } }),
                           presenting: asked.wrappedValue) { c in
            Button("Löschen", role: .destructive) { remove(c) }
        } message: { _ in Text("Die Spiele selbst bleiben.") }
    }
}
