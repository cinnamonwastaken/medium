import SwiftUI
import UniformTypeIdentifiers

/// A state in plain words: title, one sentence, and the control that fits. Centred on the welcome screen.
struct SetupRow<Control: View>: View {
    var title: String
    var text: String
    var warning = false
    var centered = false
    @ViewBuilder var control: Control

    var body: some View {
        if centered {
            VStack(spacing: 14) { words; control }.frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 20) { words; Spacer(minLength: 0); control }
        }
    }

    private var words: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 3) {
            HStack(spacing: 7) {
                if warning { Icon("exclamationmark.triangle").accessibilityLabel("Problem") }
                Text(title)
            }
            .font(.ui(15, .semibold)).foregroundStyle(warning ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
            Text(text).font(.ui(14)).foregroundStyle(QuietStyle()).monospacedDigit()
                .multilineTextAlignment(centered ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

/// A thin line with rounded ends. Without a fraction it only shows that something is going on.
struct ProgressLine: View {
    var fraction: Double?
    var color: Color = .white

    var body: some View {
        if let fraction {
            let part = min(max(fraction, 0), 1)
            ZStack {
                Capsule().fill(.white.opacity(0.12))
                Part(fraction: part).fill(color).animation(.smooth(duration: 0.5), value: part)
            }
            .frame(height: 4)
            .accessibilityElement()
            .accessibilityValue(part.formatted(.percent.precision(.fractionLength(0))))
        } else {
            ProgressView().progressViewStyle(.linear).tint(color).controlSize(.small)
        }
    }

    private struct Part: Shape {
        var fraction: Double
        var animatableData: Double { get { fraction } set { fraction = newValue } }
        func path(in r: CGRect) -> Path {
            let w = max(r.height, r.width * fraction)
            return Path(roundedRect: CGRect(x: r.minX, y: r.minY, width: w, height: r.height), cornerRadius: r.height / 2)
        }
    }
}

/// Status of the runtime package: what is installed, the download's progress, or what went wrong.
/// Used on the welcome screen and under "Laufzeit".
struct RuntimePackageStatus: View {
    @Environment(LibraryStore.self) private var store
    var centered = false

    var body: some View {
        let phase = store.runtimeInstall
        VStack(spacing: 12) {
            switch phase {
            case .installing:   // a matter of seconds, and whole or not at all
                SetupRow(title: L("Laufzeit wird installiert"), text: phase.title, centered: centered) {}
                ProgressLine(fraction: phase.fraction)
            case .checking, .downloading, .verifying:
                SetupRow(title: L("Laufzeit wird installiert"), text: phase.title, centered: centered) {
                    if !centered { cancel }
                }
                ProgressLine(fraction: phase.fraction)
                if centered { cancel }
            case .failed(let msg):
                SetupRow(title: L("Die Installation hat nicht geklappt"), text: msg, warning: true, centered: centered) { download }
            case .done(let v):
                SetupRow(title: L("Laufzeit \(v) ist installiert"), text: L("Spiele nutzen sie ab dem nächsten Start."), centered: centered) {}
            case .idle:
                SetupRow(title: idleTitle, text: idleText, centered: centered) { download }
            }
        }
        .animation(.smooth(duration: 0.25), value: phase.isBusy)
    }

    private var cancel: some View {
        Button("Abbrechen") { store.cancelRuntimeInstall() }.buttonStyle(SoftButtonStyle()).help("Download abbrechen")
    }

    @ViewBuilder private var download: some View {
        if !centered, store.canDownloadRuntime {
            Button(store.downloadButtonTitle) { store.downloadRuntime() }.buttonStyle(SoftButtonStyle())
        }
    }

    private var idleTitle: String {
        if store.installedRuntime != nil, store.runtimeUpdateAvailable { return L("Aktualisierung verfügbar") }
        return store.installedRuntime != nil || store.runtimeReady ? L("Die Laufzeit ist installiert") : L("Die Laufzeit fehlt noch")
    }

    private var idleText: String {
        if let installed = store.installedRuntime, !store.runtimeUpdateAvailable {
            return L("Version \(installed.version). Mit diesem Paket laufen Windows-Spiele auf deinem Mac.")
        }
        if let offer = store.runtimeOffer {
            let size = offer.size.formatted(.byteCount(style: .file))
            return store.installedRuntime == nil
                ? L("Mit diesem Paket laufen Windows-Spiele auf deinem Mac. Version \(offer.version), \(size). Medium prüft es vor dem Installieren.")
                : L("Version \(offer.version), \(size). Medium prüft sie vor dem Installieren.")
        }
        if store.runtimeReady { return L("Windows-Spiele können auf deinem Mac laufen.") }
        return store.runtimeSourceConfigured
            ? L("Die Laufzeit ist gerade nicht erreichbar. Prüfe deine Internetverbindung.")
            : L("Für den Download ist noch keine Adresse eingerichtet. Eine selbst gebaute Laufzeit kannst du unter „Windows“ aus einer Datei installieren.")
    }
}

extension LibraryStore {
    /// True when a "Laden"/"Aktualisieren" button makes sense right now.
    var canDownloadRuntime: Bool {
        if case .failed = runtimeInstall, runtimeSourceConfigured { return true }   // once more
        return runtimeSourceConfigured && !runtimeInstall.isBusy && (runtimeUpdateAvailable || (!runtimeReady && runtimeOffer != nil))
    }

    var downloadButtonTitle: String {
        guard let offer = runtimeOffer else { return L("Laden") }
        let size = offer.size.formatted(.byteCount(style: .file))
        return installedRuntime == nil ? L("Laden (\(size))") : L("Aktualisieren (\(size))")
    }
}

/// "Aus Datei installieren …": for a package built with ci/build-runtime.sh.
struct InstallRuntimeFromFileButton: View {
    @Environment(LibraryStore.self) private var store
    @State private var picking = false

    var body: some View {
        Button("Aus Datei installieren …") { picking = true }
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
