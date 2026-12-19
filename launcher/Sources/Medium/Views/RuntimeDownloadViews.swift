import SwiftUI
import UniformTypeIdentifiers

/// Status of the runtime package: what is installed, the download's progress, or what went wrong.
/// Used on the welcome screen and at the top of "Laufzeit".
struct RuntimePackageStatus: View {
    @Environment(LibraryStore.self) private var store
    var centered = false

    var body: some View {
        let phase = store.runtimeInstall
        VStack(alignment: centered ? .center : .leading, spacing: 8) {
            switch phase {
            case .checking, .downloading, .verifying, .installing:
                HStack(spacing: 10) {
                    if let f = phase.fraction {
                        ProgressView(value: f)
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    Button("Abbrechen", systemImage: "xmark.circle.fill") { store.cancelRuntimeInstall() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Download abbrechen")
                }
                Text(phase.title).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            case .failed(let msg):
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(centered ? .center : .leading)
            case .done(let v):
                Label("Laufzeit \(v) ist installiert.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .idle:
                Text(idleText)
                    .font(.callout).foregroundStyle(.secondary)
                    .multilineTextAlignment(centered ? .center : .leading)
            }
        }
        .animation(.smooth(duration: 0.25), value: phase)
    }

    private var idleText: String {
        if let installed = store.installedRuntime, !store.runtimeUpdateAvailable {
            return "Version \(installed.version) ist installiert."
        }
        if let offer = store.runtimeOffer {
            let size = offer.size.formatted(.byteCount(style: .file))
            return store.installedRuntime == nil
                ? "Version \(offer.version) · \(size). Medium prüft die Datei vor dem Installieren."
                : "Version \(offer.version) ist verfügbar · \(size)."
        }
        if store.runtimeReady { return "Die Laufzeit ist installiert." }
        return store.runtimeSourceConfigured
            ? "Die Laufzeit ist gerade nicht erreichbar. Prüfe deine Internetverbindung."
            : "Für den Download ist noch keine Adresse eingerichtet. Eine selbst gebaute Laufzeit kannst du unter „Laufzeit“ aus einer Datei installieren."
    }
}

extension LibraryStore {
    /// True when a "Laden"/"Aktualisieren" button makes sense right now.
    var canDownloadRuntime: Bool {
        runtimeSourceConfigured && !runtimeInstall.isBusy && (runtimeUpdateAvailable || (!runtimeReady && runtimeOffer != nil))
    }

    var downloadButtonTitle: String {
        guard let offer = runtimeOffer else { return "Laden" }
        let size = offer.size.formatted(.byteCount(style: .file))
        return installedRuntime == nil ? "Laden (\(size))" : "Aktualisieren (\(size))"
    }
}

/// The package section at the top of the runtime list.
struct RuntimePackageSection: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "shippingbox.fill")
                    .font(.title2).foregroundStyle(.tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Medium-Laufzeit").font(.headline)
                    RuntimePackageStatus()
                    if store.canDownloadRuntime {
                        Button(store.downloadButtonTitle) { store.downloadRuntime() }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, 2)
                    } else if case .failed = store.runtimeInstall, store.runtimeSourceConfigured {
                        Button("Erneut versuchen") { store.downloadRuntime() }.padding(.top, 2)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .selectionDisabled()
    }
}

/// "Aus Datei installieren …": for a package built with ci/build-runtime.sh.
struct InstallRuntimeFromFileButton: View {
    @Environment(LibraryStore.self) private var store
    @State private var picking = false

    var body: some View {
        Button("Aus Datei installieren …", systemImage: "tray.and.arrow.down") { picking = true }
            .help("Eine selbst gebaute Laufzeit installieren (manifest.json muss daneben liegen)")
            .disabled(store.runtimeInstall.isBusy)
            .fileImporter(isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "xz") ?? .data]) { result in
                guard case let .success(url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                store.installRuntime(from: url)
                if access {
                    // Keep access until the install finished reading the file.
                    Task { while store.runtimeInstall.isBusy { try? await Task.sleep(for: .seconds(1)) }; url.stopAccessingSecurityScopedResource() }
                }
            }
    }
}
