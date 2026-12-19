import AppKit
import SwiftUI

struct SteamListView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(WindowBackdrop.self) private var backdrop
    var search: String
    @Binding var selection: SteamApp.ID?
    @State private var filter: Filter = .all
    @State private var showSignIn = false

    enum Filter: String, CaseIterable, Identifiable {
        case all, installed
        var id: String { rawValue }
        var title: String { self == .all ? "Alle" : "Installiert" }
    }

    private var signedIn: Bool { SteamAuth.isSignedIn || Keychain.exists() }

    private var subtitle: String {
        if store.steamLoading { return "Wird geladen …" }
        if !signedIn { return "Nicht angemeldet" }
        if store.steamError != nil && !store.steamOwned.isEmpty { return "Offline · \(apps.count) Spiele" }
        return apps.count == 1 ? "1 Spiel" : "\(apps.count) Spiele"
    }

    private var apps: [SteamApp] {
        store.steamOwned.filter { app in
            (filter == .all || store.steamInstalled[app.appID] != nil)
                && (search.isEmpty || app.name.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(apps) { app in
                SteamRow(app: app, installed: store.steamInstalled[app.appID] != nil)
                    .tag(app.id)
                    .contextMenu {
                        Button("Im Steam-Shop öffnen") { NSWorkspace.shared.open(app.storeURL) }
                    }
            }
        }
        .listStyle(.inset)
        .artTransparent(backdrop)
        .navigationTitle("Steam")
        .navigationSubtitle(subtitle)
        .overlay {
            if store.steamOwned.isEmpty && !store.steamLoading {
                ContentUnavailableView {
                    Label("Steam verbinden", systemImage: "person.crop.circle.badge.questionmark")
                } description: {
                    Text("Melde dich mit der Steam-App auf deinem Handy an. Medium zeigt dann alle deine Spiele.")
                } actions: {
                    Button("Mit QR-Code anmelden …") { showSignIn = true }
                        .buttonStyle(.borderedProminent)
                }
            } else if apps.isEmpty && !search.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ToolbarItem(placement: .primaryAction) {
                if store.steamLoading {
                    ProgressView().controlSize(.small)
                } else if !signedIn {
                    Button("Anmelden", systemImage: "qrcode") { showSignIn = true }
                        .help("Mit der Steam-App per QR-Code anmelden")
                } else {
                    Button("Aktualisieren", systemImage: "arrow.clockwise") { Task { await store.refreshSteam() } }
                        .help("Spieleliste von Steam neu laden")
                }
            }
        }
        .task { if store.steamOwned.isEmpty { await store.refreshSteam() } }
        .sheet(isPresented: $showSignIn) {
            VStack(spacing: 18) {
                Text("Bei Steam anmelden").font(.title2.weight(.bold))
                SteamSignInView {
                    showSignIn = false
                    Task { await store.refreshSteam() }
                }
                Button("Abbrechen") { showSignIn = false }.keyboardShortcut(.cancelAction)
            }
            .padding(32)
        }
    }
}

private struct SteamRow: View {
    var app: SteamApp
    var installed: Bool

    var body: some View {
        HStack(spacing: 10) {
            AsyncImage(url: app.capsuleURL) { img in
                img.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Rectangle().fill(.quaternary)
            }
            .frame(width: 74, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.headline).lineLimit(1)
                Text(playtime).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if installed {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    .accessibilityLabel("Installiert")
                    .help("In einer Flasche installiert")
            }
        }
        .padding(.vertical, 2)
    }

    private var playtime: String {
        let h = app.playtimeMinutes / 60
        return app.playtimeMinutes == 0 ? "Noch nicht gespielt" : h > 0 ? "\(h) Std. gespielt" : "\(app.playtimeMinutes) Min. gespielt"
    }
}

struct SteamDetailView: View {
    @Environment(LibraryStore.self) private var store
    var app: SteamApp
    var onOpenGame: (Game.ID) -> Void
    @State private var rec: Recommendation?
    @State private var details: SteamStoreDetails?
    @State private var bottleID: Bottle.ID?

    private var installed: InstalledSteamApp? { store.steamInstalled[app.appID] }
    private var inLibrary: Game? { store.games.first { $0.steamAppID == app.appID } }
    private var bottle: Bottle? { bottleID.flatMap(store.bottle) }
    private var needsSteamClient: Bool { bottle.map { !SteamLocal.hasSteam($0) } ?? false }

    var body: some View {
        ArtPage(appID: app.appID, title: app.name) {
            primaryAction
            ArtCircleButton(title: "Im Steam-Shop öffnen", systemImage: "bag") { NSWorkspace.shared.open(app.storeURL) }
        } content: {
            if !store.runtimeReady && installed == nil && inLibrary == nil && rec?.verdict != .native {
                Callout(text: "Zum Installieren braucht Medium Wine und FEX. Unter „Laufzeit“ siehst du, was fehlt.",
                        symbol: "info.circle.fill", tint: .blue)
            }
            InfoStrip(items: infoItems)
            if installed == nil, inLibrary == nil, rec?.verdict != .native, store.bottles.count > 1 {
                Picker("Installieren in", selection: $bottleID) {
                    ForEach(store.bottles) { Text($0.name).tag(Optional($0.id)) }
                }
                .fixedSize()
            }
            if let text = details?.shortDescription, !text.isEmpty {
                Text(text)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 640, alignment: .leading)
            }
            if let rec {
                DisclosureGroup("Warum diese Einschätzung?") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(rec.reasons, id: \.self) { r in
                            Label(r, systemImage: "info.circle").foregroundStyle(.secondary).labelStyle(ReasonLabelStyle())
                        }
                        Divider().padding(.vertical, 2)
                        Text("Empfohlene Einstellungen").font(.headline)
                        LabeledContent("x86-Speicherordnung", value: rec.profile.tso.title)
                        LabeledContent("Direct3D 9–11", value: rec.profile.d3d11.title)
                        LabeledContent("Vulkan-Treiber", value: rec.profile.vulkanDriver.title)
                        if let a = rec.suggestedArguments { LabeledContent("Startargumente", value: a) }
                        Text("Medium übernimmt diese Werte, wenn du das Spiel zur Mediathek hinzufügst.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                    .frame(maxWidth: 640, alignment: .leading)
                }
            }
        }
        .navigationTitle(app.name)
        .task(id: app.appID) {
            rec = nil
            bottleID = bottleID ?? store.bottles.first?.id
            details = await store.details(for: app.appID)
            rec = await store.recommendation(for: app)
        }
    }

    @ViewBuilder private var primaryAction: some View {
        if let g = inLibrary {
            Button("In der Mediathek öffnen", systemImage: "arrow.right") { onOpenGame(g.id) }
                .buttonStyle(PrimaryCapsuleButtonStyle())
        } else if installed != nil {
            Button("Zur Mediathek hinzufügen", systemImage: "plus") {
                Task { if let id = await store.importSteamGame(app) { onOpenGame(id) } }
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())
        } else if rec?.verdict == .native {
            Button("In Steam für Mac öffnen", systemImage: "arrow.up.forward.app") {
                NSWorkspace.shared.open(URL(string: "steam://install/\(app.appID)")!)
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())
            .help("Die Mac-Version läuft ohne Übersetzung")
        } else if let b = bottle, needsSteamClient {
            Button(store.busy.contains("steam-install") ? "Steam wird installiert …" : "Steam für Windows installieren",
                   systemImage: "arrow.down.circle") {
                Task { await store.installSteamClient(in: b.id) }
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())
            .disabled(store.busy.contains("steam-install") || !store.runtimeReady)
            .help("Installiert Steam für Windows in der Flasche „\(b.name)“")
        } else {
            Button("Installieren", systemImage: "arrow.down.circle") {
                if let b = bottleID { Task { await store.installSteamGame(app.appID, in: b) } }
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())
            .disabled(!store.runtimeReady)
            .help("Öffnet den Installationsdialog von Steam für Windows")
        }
    }

    private var infoItems: [InfoItem] {
        let graphics: String = if let v = details?.directXVersion { "DirectX \(v)" }
            else if details?.mentionsVulkan == true { "Vulkan" }
            else { "Unbekannt" }
        let h = app.playtimeMinutes / 60
        let playtime = app.playtimeMinutes == 0 ? "Noch nie" : h > 0 ? "\(h) Std." : "\(app.playtimeMinutes) Min."
        let state: InfoItem = if let installed {
            InfoItem(title: "Status", symbol: "checkmark.circle.fill",
                     value: "In „\(store.bottle(installed.bottleID)?.name ?? "–")“", tint: .green)
        } else {
            InfoItem(title: "Status", symbol: "arrow.down.circle", value: "Nicht installiert")
        }
        return [
            Recommendation.Verdict.infoItem(rec?.verdict, analyzing: rec == nil),
            InfoItem(title: "Grafik", symbol: "cube", value: graphics),
            InfoItem(title: "Spielzeit", symbol: "clock", value: playtime),
            state,
        ]
    }
}

struct VerdictLabel: View {
    var verdict: Recommendation.Verdict
    var title: String

    var body: some View {
        Label(title, systemImage: verdict.symbol).foregroundStyle(verdict.tint).fontWeight(.semibold)
    }
}

/// Multi-line reasons: icon on the first line, text wraps under itself.
struct ReasonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.callout)
            configuration.title.font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SteamSettingsPane: View {
    @Environment(LibraryStore.self) private var store
    @State private var signedIn = SteamAuth.isSignedIn
    @State private var key = Keychain.read() ?? ""
    @State private var steamID = ""

    var body: some View {
        Form {
            if signedIn {
                Section {
                    LabeledContent("Angemeldet als", value: UserDefaults.standard.string(forKey: "steamAccount") ?? "–")
                    LabeledContent("Spiele", value: "\(store.steamOwned.count)")
                    Button("Abmelden", role: .destructive) { SteamAuth.signOut(); signedIn = false }
                }
            } else {
                Section {
                    SteamSignInView {
                        signedIn = true
                        Task { await store.refreshSteam() }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            }
            Section {
                DisclosureGroup("Mit Web-API-Schlüssel anmelden") {
                    SecureField("Schlüssel", text: $key, prompt: Text("32 Zeichen"))
                    TextField("Steam-ID", text: $steamID, prompt: Text(SteamLocal.detectSteamID() ?? "7656119…"))
                    Button("Sichern") {
                        Keychain.write(key.trimmingCharacters(in: .whitespacesAndNewlines))
                        store.steamID = steamID.trimmingCharacters(in: .whitespaces)
                        Task { await store.refreshSteam() }
                    }
                }
            } footer: {
                Text("Nur nötig, wenn die QR-Anmeldung nicht geht. Den Schlüssel gibt es auf steamcommunity.com/dev/apikey.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { steamID = UserDefaults.standard.string(forKey: "steamID") ?? "" }
    }
}
