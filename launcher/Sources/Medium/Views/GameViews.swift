import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct GameListView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(WindowBackdrop.self) private var backdrop
    var item: SidebarItem
    var search: String
    @Binding var selection: Game.ID?
    @Binding var showAddGame: Bool
    @State private var pendingRemoval: Game?

    private var games: [Game] {
        let all = store.games(for: item)
        guard !search.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.exeName.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(games) { game in
                GameRow(game: game, isRunning: store.running[game.id] != nil, ranHot: store.ranHot.contains(game.id))
                    .tag(game.id)
                    .contextMenu {
                        Button("Spielen") { store.play(game.id) }
                            .disabled(store.running[game.id] != nil)
                        Button(game.favorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") {
                            var g = game; g.favorite.toggle(); store.update(g)
                        }
                        Button("Im Finder zeigen") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: game.exePath)])
                        }
                        Divider()
                        Button("Aus Mediathek entfernen …", role: .destructive) { pendingRemoval = game }
                    }
            }
        }
        .listStyle(.inset)
        .artTransparent(backdrop)
        .navigationTitle(title)
        .navigationSubtitle(games.count == 1 ? "1 Spiel" : "\(games.count) Spiele")
        .overlay {
            if games.isEmpty {
                if !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else {
                    ContentUnavailableView {
                        Label(emptyTitle, systemImage: emptySymbol)
                    } description: {
                        Text(emptyText)
                    } actions: {
                        if item == .allGames || isBottle {
                            Button("Spiel hinzufügen …") { showAddGame = true }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Spiel hinzufügen", systemImage: "plus") { showAddGame = true }
                    .help("Eine Windows-.exe zur Mediathek hinzufügen (⌘O)")
            }
        }
        .onDeleteCommand { pendingRemoval = games.first { $0.id == selection } }
        .confirmationDialog("„\(pendingRemoval?.name ?? "")“ aus der Mediathek entfernen?",
                            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
                            presenting: pendingRemoval) { game in
            Button("Entfernen", role: .destructive) {
                store.remove([game.id])
                if selection == game.id { selection = nil }
            }
        } message: { _ in
            Text("Die Spieldateien bleiben auf deinem Mac.")
        }
    }

    private var isBottle: Bool { if case .bottle = item { true } else { false } }

    private var title: String {
        switch item {
        case .allGames: "Alle Spiele"
        case .recent: "Zuletzt gespielt"
        case .favorites: "Favoriten"
        case .problems: "Probleme"
        case .bottle(let id): store.bottle(id)?.name ?? "Flasche"
        default: ""
        }
    }

    private var emptyTitle: String {
        switch item {
        case .favorites: "Keine Favoriten"
        case .recent: "Noch nichts gespielt"
        case .problems: "Keine Probleme"
        default: "Noch keine Spiele"
        }
    }
    private var emptySymbol: String {
        switch item {
        case .favorites: "star"
        case .recent: "clock"
        case .problems: "checkmark.circle"
        default: "gamecontroller"
        }
    }
    private var emptyText: String {
        switch item {
        case .favorites: "Markiere ein Spiel als Favorit, damit es hier erscheint."
        case .recent: "Gestartete Spiele erscheinen hier."
        case .problems: "Spiele, die nicht starten, erscheinen hier."
        default: "Füge eine Windows-.exe hinzu oder übernimm Spiele aus Steam."
        }
    }
}

private struct GameRow: View {
    var game: Game
    var isRunning: Bool
    var ranHot: Bool

    var body: some View {
        HStack(spacing: 12) {
            GameArtwork(game: game, size: .row)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(game.name).font(.headline).lineLimit(1)
                    if game.favorite {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                            .accessibilityLabel("Favorit")
                    }
                }
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if isRunning {
                Image(systemName: "play.circle.fill").foregroundStyle(.green)
                    .accessibilityLabel("Läuft").help("Läuft")
            } else if case .failed = game.lastResult {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    .accessibilityLabel("Letzter Start fehlgeschlagen").help("Letzter Start fehlgeschlagen")
            } else if ranHot {
                Image(systemName: "thermometer.high").foregroundStyle(.orange)
                    .accessibilityLabel("Wurde sehr warm").help("Der Mac wurde beim Spielen sehr warm")
            }
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        if let d = game.lastPlayed { return "Gespielt " + d.formatted(.relative(presentation: .named)) }
        return game.steamAppID != nil ? "Steam" : game.exeName
    }
}

// MARK: - Detail

struct GameDetailView: View {
    @Environment(LibraryStore.self) private var store
    var gameID: Game.ID

    var body: some View {
        if let game = store.games.first(where: { $0.id == gameID }) {
            GamePage(game: Binding(get: { store.games.first { $0.id == gameID } ?? game },
                                   set: { store.update($0) }))
                .id(gameID)
        }
    }
}

/// The game page: key art first, one white Play button, a short info strip.
/// Everything technical lives in the settings sheet.
private struct GamePage: View {
    @Environment(LibraryStore.self) private var store
    @Binding var game: Game
    @State private var rec: Recommendation?
    @State private var details: SteamStoreDetails?
    @State private var showSettings = false

    private var isRunning: Bool { store.running[game.id] != nil }

    var body: some View {
        ArtPage(appID: game.steamAppID, title: game.name) {
            if isRunning {
                Button("Beenden", systemImage: "stop.fill") { store.stop(game.id) }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                    .help("Spiel beenden (⌘.)")
            } else {
                Button("Spielen", systemImage: "play.fill") { store.play(game.id) }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                    .help(store.runtimeReady ? "Spiel starten (⌘R)" : "Wine und FEX fehlen noch – siehe „Laufzeit“")
            }
            ArtCircleButton(title: game.favorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen",
                            systemImage: game.favorite ? "star.fill" : "star",
                            tint: game.favorite ? .yellow : nil) { game.favorite.toggle() }
            ArtCircleButton(title: "Spieleinstellungen", systemImage: "slider.horizontal.3",
                            help: "Spieleinstellungen (⌘I)") { showSettings = true }
        } content: {
            status
            InfoStrip(items: infoItems)
            if let text = details?.shortDescription, !text.isEmpty {
                Text(text)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 640, alignment: .leading)
            }
        }
        .navigationTitle(game.name)
        .focusedSceneValue(\.showGameSettings, $showSettings)
        .sheet(isPresented: $showSettings) {
            GameSettingsSheet(game: $game, rec: $rec)
        }
        .task(id: game.id) {
            // Cheap verdict from what we already know; the full analysis only on request.
            if rec == nil, game.analysis != nil {
                rec = ProfileAdvisor.recommend(analysis: game.analysis, store: nil, appID: game.steamAppID, chip: SystemInfo.chip)
            }
            if let id = game.steamAppID { details = await store.details(for: id) }
        }
    }

    private var infoItems: [InfoItem] {
        let graphics = game.analysis?.graphics.max()
        return [
            Recommendation.Verdict.infoItem(rec?.verdict),
            InfoItem(title: "Grafik", symbol: "cube", value: graphics?.title ?? "Unbekannt"),
            PowerState.current.infoItem,
            InfoItem(title: "Zuletzt", symbol: "clock",
                     value: game.lastPlayed.map { $0.formatted(.relative(presentation: .named)) } ?? "Noch nie"),
        ]
    }

    @ViewBuilder private var status: some View {
        if isRunning {
            Callout(text: "Läuft gerade.", symbol: "play.circle.fill", tint: .green)
        } else if case .failed(let msg)? = game.lastResult {
            Callout(text: msg, symbol: "exclamationmark.triangle.fill", tint: .red)
        } else if store.ranHot.contains(game.id) {
            Callout(text: "Der Mac wurde beim Spielen sehr warm. Eine Bildraten-Grenze in den Einstellungen hilft.",
                    symbol: "thermometer.high", tint: .orange)
        } else if !store.runtimeReady {
            Callout(text: "Wine und FEX fehlen noch. Unter „Laufzeit“ siehst du, was zu tun ist.",
                    symbol: "info.circle.fill", tint: .blue)
        }
    }

}

/// Per-game settings: the everyday ones first, the technical ones behind "Erweitert".
private struct GameSettingsSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var game: Game
    @Binding var rec: Recommendation?
    @State private var analyzing = false
    @AppStorage("showAdvanced") private var showAdvanced = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    GameArtwork(game: game, size: .row)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(game.name).font(.headline)
                        Text(game.exeName).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Allgemein") {
                TextField("Name", text: $game.name)
                Picker("Flasche", selection: $game.bottleID) {
                    ForEach(store.bottles) { Text($0.name).tag($0.id) }
                }
                TextField("Startargumente", text: $game.arguments, prompt: Text("z. B. -dx11 -windowed"))
                Picker("Bildrate begrenzen", selection: $game.profile.fpsLimit) {
                    Text("Aus").tag(0)
                    ForEach([30, 40, 60, 90, 120], id: \.self) { Text("\($0) FPS").tag($0) }
                }
                LabeledContent("Programm") {
                    Button("Im Finder zeigen") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: game.exePath)])
                    }
                }
            }
            Section {
                LabeledContent("Kompatibilität") {
                    if let rec { VerdictLabel(verdict: rec.verdict, title: rec.verdictTitle) }
                    else if analyzing { ProgressView().controlSize(.small) }
                    else { Text("Noch nicht geprüft").foregroundStyle(.secondary) }
                }
                if let rec, !rec.reasons.isEmpty {
                    DisclosureGroup("Begründung") {
                        ForEach(rec.reasons, id: \.self) { r in
                            Label(r, systemImage: "info.circle").foregroundStyle(.secondary)
                                .labelStyle(ReasonLabelStyle()).padding(.vertical, 2)
                        }
                    }
                }
                Button {
                    Task {
                        analyzing = true
                        rec = await store.applyRecommendation(to: game.id)
                        analyzing = false
                    }
                } label: {
                    Label("Beste Einstellungen wählen", systemImage: "wand.and.sparkles")
                }
                .disabled(analyzing)
            } header: {
                Text("Automatisch")
            } footer: {
                Text("Medium liest die Spieldateien und stellt die passenden Optionen ein.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("Erweiterte Einstellungen", isOn: $showAdvanced.animation(.smooth))
            }
            if showAdvanced { advanced }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 600)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Fertig") { dismiss() }
            }
        }
    }

    @ViewBuilder private var advanced: some View {
        Section {
            Picker("x86-Speicherordnung", selection: $game.profile.tso) {
                ForEach(TSOMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Multiblock-JIT", isOn: $game.profile.multiblock)
                .help("Übersetzt größere Code-Blöcke auf einmal. Selten instabil.")
        } header: {
            Text("Prozessor")
        } footer: {
            Text(game.profile.tso.help).foregroundStyle(.secondary)
        }
        Section {
            Picker("Direct3D 9–11", selection: $game.profile.d3d11) {
                ForEach(D3D11Backend.allCases) { Text($0.title).tag($0) }
            }
            Picker("Vulkan-Treiber", selection: $game.profile.vulkanDriver) {
                ForEach(VulkanDriver.allCases) { Text($0.title).tag($0) }
            }
            Toggle("MetalFX-Hochskalierung", isOn: $game.profile.metalFXUpscaling)
            Toggle("Metal-Leistungsanzeige", isOn: $game.profile.metalHUD)
            Toggle("Retina-Auflösung", isOn: $game.profile.retina)
        } header: {
            Text("Grafik")
        } footer: {
            Text("Direct3D 12 läuft über vkd3d-proton. Am Akku gelten automatisch ein FPS-Limit und keine Retina-Auflösung.")
                .foregroundStyle(.secondary)
        }
        Section("System") {
            Toggle("Msync (Mach-Semaphoren)", isOn: $game.profile.msync)
            Button("Profil im Finder zeigen") {
                NSWorkspace.shared.activateFileViewerSelecting([Paths.profiles.appending(path: "\(game.exeName).toml")])
            }
            Button("Einstellungen zurücksetzen") { game.profile = GameProfile() }
        }
    }
}

// MARK: - Sheets

struct AddGameSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onAdd: (Game.ID) -> Void

    @State private var exe: URL?
    @State private var name = ""
    @State private var bottleID: Bottle.ID?
    @State private var picking = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Programm") {
                    HStack {
                        Text(exe?.lastPathComponent ?? "Keine Datei").foregroundStyle(exe == nil ? .secondary : .primary)
                        Button("Auswählen …") { picking = true }
                    }
                }
                TextField("Name", text: $name, prompt: Text("Name des Spiels"))
                Picker("Flasche", selection: $bottleID) {
                    ForEach(store.bottles) { Text($0.name).tag(Optional($0.id)) }
                }
            } footer: {
                Text("Wähle die .exe-Datei des Spiels, zum Beispiel aus einem Steam- oder GOG-Ordner.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Hinzufügen") {
                    guard let exe, let bottleID else { return }
                    let g = store.addGame(name: name.isEmpty ? exe.deletingPathExtension().lastPathComponent : name,
                                          exe: exe, bottleID: bottleID)
                    onAdd(g.id)
                    dismiss()
                }
                .disabled(exe == nil || bottleID == nil)
            }
        }
        .fileImporter(isPresented: $picking,
                      allowedContentTypes: [UTType(filenameExtension: "exe") ?? .item]) { result in
            if case .success(let url) = result {
                exe = url
                if name.isEmpty { name = url.deletingPathExtension().lastPathComponent }
            }
        }
        .onAppear { bottleID = bottleID ?? store.bottles.first?.id }
    }
}

struct NewBottleSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onCreate: (Bottle.ID) -> Void
    @State private var name = ""
    @State private var version: WindowsVersion = .win10

    var body: some View {
        Form {
            TextField("Name", text: $name, prompt: Text("z. B. Steam"))
            Picker("Windows-Version", selection: $version) {
                ForEach(WindowsVersion.allCases) { Text($0.title).tag($0) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Erstellen") {
                    let b = store.addBottle(name: name, version: version)
                    onCreate(b.id)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Steam art for Steam games, a neutral glass tile for everything else.
struct GameArtwork: View {
    enum Size { case row, icon, hero }
    var game: Game
    var size: Size

    var body: some View {
        switch size {
        case .hero:
            image(SteamApp(appID: game.steamAppID ?? 0, name: game.name).headerURL)
                .aspectRatio(460.0 / 215.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
        case .row, .icon:
            let (w, h): (CGFloat, CGFloat) = size == .row ? (74, 28) : (48, 48)
            Group {
                if let id = game.steamAppID, size == .row {
                    image(SteamApp(appID: id, name: game.name).capsuleURL)
                } else {
                    ZStack {
                        Rectangle().fill(.quaternary.opacity(0.6))
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: h * 0.42))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: size == .row ? 5 : 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size == .row ? 5 : 11, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
            .accessibilityHidden(true)
        }
    }

    private func image(_ url: URL) -> some View {
        AsyncImage(url: url, transaction: Transaction(animation: .smooth(duration: 0.2))) { phase in
            if let img = phase.image { img.resizable().aspectRatio(contentMode: .fill) }
            else { Rectangle().fill(.quaternary.opacity(0.6)) }
        }
    }
}
