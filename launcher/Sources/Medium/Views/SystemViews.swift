import AppKit
import SwiftUI

/// Installs everything the Rosetta backend needs. Asks first when Apple's Rosetta 2 is missing,
/// because installing it accepts Apple's licence.
struct RosettaInstallButton: View {
    @Environment(LibraryStore.self) private var store
    @State private var askLicense = false

    var body: some View {
        Button(store.rosetta.needsUpdate ? "Jetzt aktualisieren" : "Installieren") {
            if store.rosetta.hasRosetta2 { install() } else { askLicense = true }
        }
        .disabled(store.rosetta.isBusy)
        .help(L("Lädt Wine (\(RosettaRuntime.winePackage.size / 1_000_000) MB) und DXMT (\(RosettaRuntime.dxmtPackage.size / 1_000_000) MB)"))
        .confirmationDialog("Rosetta 2 von Apple installieren?", isPresented: $askLicense) {
            Button("Zustimmen und installieren") { install() }
        } message: {
            Text("Windows-Spiele brauchen Rosetta 2. Mit der Installation stimmst du Apples Softwarelizenz zu (apple.com/legal/sla). Danach lädt Medium Wine und DXMT.")
        }
    }

    private func install() { store.rosetta.startInstall() }
}

/// State of a runtime part in plain words. Only a part that is missing gets a symbol.
struct StatusBadge: View {
    var status: RuntimeComponent.Status
    var needed = true

    var body: some View {
        let (text, problem): (String, Bool) = switch status {
        case .installed: (L("Installiert"), false)
        case .missing where !needed: (L("Nicht nötig"), false)
        case .missing: (L("Fehlt"), true)
        case .wrongArch: (L("Passt nicht zu diesem Mac"), true)
        case .unsupported: (L("Nicht für diesen Chip"), false)
        }
        HStack(spacing: 6) {
            if problem { Icon("exclamationmark.triangle.fill").foregroundStyle(.white).accessibilityHidden(true) }
            SettingsValue(text)
        }
    }
}

// MARK: - Small parts of the settings

/// A size, a number or a state at the end of a row.
struct SettingsValue: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.ui(14)).monospacedDigit().foregroundStyle(QuietStyle()).lineLimit(1)
    }
}

/// Something is really wrong: an orange symbol and one sentence.
struct SettingsProblem: View {
    var text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Icon("exclamationmark.triangle.fill").foregroundStyle(.white).accessibilityLabel(L("Problem"))
            Text(text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .font(.ui(14))
    }
}

/// Three dots for the rare actions of a row.
struct SettingsMenu<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        Menu { content } label: {
            Icon("ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .keyStop(look: .soft)
        .background(.white.opacity(0.1), in: Circle())
        .accessibilityLabel(title)
        .help(title)
    }
}

extension View {
    /// A text field as quiet as the soft buttons beside it.
    func settingsField() -> some View {
        textFieldStyle(.plain).font(.ui(14)).monospacedDigit()
            .padding(.horizontal, 14).frame(width: 240, height: 32)
            .background(.white.opacity(0.1), in: Capsule())
    }
}
