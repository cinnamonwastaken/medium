import AppKit
import SwiftUI

// MARK: - Runtime

struct RuntimeListView: View {
    @Environment(LibraryStore.self) private var store
    @Binding var selection: RuntimeComponent.ID?

    var body: some View {
        List(selection: $selection) {
            RuntimePackageSection()
            Section("Bestandteile") {
            ForEach(store.runtime) { c in
                HStack(spacing: 10) {
                    Image(systemName: c.symbol).font(.title3).foregroundStyle(.secondary).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title).font(.headline)
                        Text(c.role).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    StatusBadge(status: c.status, needed: store.missingRuntime.contains(c) || c.status == .installed)
                }
                .padding(.vertical, 4)
                .tag(c.id)
            }
            }
        }
        .listStyle(.inset)
        .navigationTitle("Laufzeit")
        .navigationSubtitle(store.missingRuntime.isEmpty ? "Bereit" : "\(store.missingRuntime.count) Komponenten fehlen")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                InstallRuntimeFromFileButton()
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Erneut prüfen", systemImage: "arrow.clockwise") { store.refreshSystem(); Task { await store.checkForRuntime() } }
                    .help("Laufzeit-Ordner erneut prüfen (⇧⌘R)")
            }
        }
        .onAppear { selection = selection ?? store.runtime.first?.id }
    }
}

private struct StatusBadge: View {
    var status: RuntimeComponent.Status
    var needed = true

    var body: some View {
        let (text, symbol, color): (String, String, Color) = switch status {
        case .installed: ("Installiert", "checkmark.circle.fill", .green)
        case .missing where !needed: ("Nicht nötig", "minus.circle", .gray)
        case .missing: ("Fehlt", "arrow.down.circle", .orange)
        case .wrongArch: ("Nicht arm64", "xmark.octagon.fill", .red)
        case .unsupported: ("Nicht für diesen Chip", "minus.circle", .gray)
        }
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
    }
}

struct RuntimeDetailView: View {
    var component: RuntimeComponent?

    var body: some View {
        if let c = component {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: c.symbol).font(.system(size: 34)).foregroundStyle(.tint).frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.title).font(.title2.weight(.semibold))
                            Text(c.role).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Status") {
                    LabeledContent("Zustand") { StatusBadge(status: c.status, needed: needed(c)) }
                    LabeledContent("Version", value: c.version ?? "–")
                    if let a = c.archs { LabeledContent("Architekturen", value: a) }
                    LabeledContent("Erwartet in", value: "Runtime/\(c.probe)")
                }
                Section {
                    Button("Laufzeit-Ordner im Finder zeigen") {
                        try? FileManager.default.createDirectory(at: Paths.runtime, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(Paths.runtime)
                    }
                    Link("Quellcode ansehen", destination: c.upstream)
                } footer: {
                    Text(footer(for: c)).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(c.title)
        } else {
            ContentUnavailableView("Keine Komponente ausgewählt", systemImage: "shippingbox")
        }
    }

    private func needed(_ c: RuntimeComponent) -> Bool {
        switch c.kind {
        case .moltenvk: !SystemInfo.chip.supportsKosmicKrisp
        case .kosmickrisp: SystemInfo.chip.supportsKosmicKrisp
        default: true
        }
    }

    private func footer(for c: RuntimeComponent) -> String {
        if c.kind == .moltenvk && !needed(c) { return "Dieser Mac nutzt KosmicKrisp. MoltenVK wird nur auf M1 und M2 gebraucht." }
        return switch c.status {
        case .installed: "Medium verwendet diese Komponente beim nächsten Spielstart."
        case .missing: "Kommt mit der Medium-Laufzeit (oben in der Liste). Ein eigener arm64-Build im Laufzeit-Ordner geht auch."
        case .wrongArch: "Diese Datei enthält x86-Code. Medium startet nur reine arm64-Programme, ohne Rosetta."
        case .unsupported: "KosmicKrisp braucht einen M3 oder neuer. Auf diesem Mac übernimmt MoltenVK."
        }
    }
}

// MARK: - System check

struct SystemCheckListView: View {
    @Environment(LibraryStore.self) private var store
    @Binding var selection: SystemCheck.ID?

    var body: some View {
        List(selection: $selection) {
            ForEach(store.checks) { check in
                HStack(spacing: 10) {
                    CheckIcon(state: check.state)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(check.title).font(.headline)
                        Text(check.value).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 3)
                .tag(check.id)
            }
        }
        .listStyle(.inset)
        .navigationTitle("Systemcheck")
        .navigationSubtitle(SystemInfo.chip.brand)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Erneut prüfen", systemImage: "arrow.clockwise") { store.refreshSystem() }
            }
        }
        .onAppear { selection = selection ?? store.checks.first?.id }
    }
}

private struct CheckIcon: View {
    var state: SystemCheck.State
    var size: CGFloat = 28

    var body: some View {
        let (symbol, color, label): (String, Color, String) = switch state {
        case .pass: ("checkmark.circle.fill", .green, "In Ordnung")
        case .warn: ("exclamationmark.triangle.fill", .orange, "Hinweis")
        case .fail: ("xmark.octagon.fill", .red, "Problem")
        }
        Image(systemName: symbol)
            .font(.system(size: size * 0.7))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .accessibilityLabel(label)
    }
}

struct SystemCheckDetailView: View {
    var check: SystemCheck?

    var body: some View {
        if let check {
            Form {
                Section {
                    HStack(spacing: 14) {
                        CheckIcon(state: check.state, size: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(check.title).font(.title2.weight(.semibold))
                            Text(check.value).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Warum das wichtig ist") {
                    Text(check.detail)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(check.title)
        } else {
            ContentUnavailableView("Keine Prüfung ausgewählt", systemImage: "checkmark.shield")
        }
    }
}

// MARK: - Settings (⌘,)

struct SettingsView: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage("defaultTSO") private var defaultTSO: TSOMode = .relaxed
    @AppStorage("showHUDByDefault") private var showHUD = false

    var body: some View {
        TabView {
            Tab("Allgemein", systemImage: "gear") {
                Form {
                    Section {
                        Picker("x86-Speicherordnung", selection: $defaultTSO) {
                            ForEach(TSOMode.allCases) { Text($0.title).tag($0) }
                        }
                        Toggle("Metal-Leistungsanzeige einschalten", isOn: $showHUD)
                    } header: {
                        Text("Neue Spiele")
                    } footer: {
                        Text("Am Akku startet Medium Spiele automatisch sparsamer.").foregroundStyle(.secondary)
                    }
                    Section("Speicherort") {
                        LabeledContent("Mediathek") {
                            Text(Paths.support.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        }
                        Button("Im Finder zeigen") {
                            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(Paths.support)
                        }
                    }
                    Section {
                        Button("Willkommensbildschirm erneut zeigen") { UserDefaults.standard.set(false, forKey: "didOnboard") }
                    } footer: {
                        Text("Erscheint beim nächsten Öffnen eines Fensters.").foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
            }
            Tab("Steam", systemImage: "cloud") {
                SteamSettingsPane()
            }
            Tab("Flaschen", systemImage: "shippingbox") {
                Form {
                    Section {
                        ForEach(store.bottles) { b in
                            LabeledContent(b.name, value: b.windowsVersion.title)
                        }
                    } footer: {
                        Text("Flaschen legst du in der Seitenleiste an. Jede Flasche ist eine eigene Windows-Umgebung.")
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
            }
        }
        .frame(width: 560, height: 380)
    }
}
