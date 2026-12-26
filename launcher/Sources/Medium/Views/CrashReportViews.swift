import SwiftUI

/// Asked once. Leaving without an answer is a no.
struct CrashReportSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetFrame(L("Hilfst du mit, Abstürze zu beheben?"), width: 500) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Wenn Medium abstürzt, kann es einen Bericht schicken: wo im Programm es passiert ist, welche Version von Medium und welches System läuft.")
                    .font(.ui(14)).fixedSize(horizontal: false, vertical: true)
                Text("Nicht dabei sind dein Name, deine Spiele, dein Steam-Konto oder Bilder. Die Berichte liegen bei Sentry in der EU. Ändern kannst du das jederzeit in den Einstellungen.")
                    .font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } footer: {
            Button("Nein, danke") { answer(false) }.buttonStyle(SoftButtonStyle())
            Button("Berichte senden") { answer(true) }.buttonStyle(PrimaryCapsuleButtonStyle())
        }
        .onDisappear { if CrashReports.wanted == nil { answer(false) } }
    }

    private func answer(_ yes: Bool) {
        UserDefaults.standard.set(yes, forKey: Preferences.Key.crashReports)
        CrashReports.follow()
        dismiss()
    }
}

/// Settings → General.
struct CrashReportSettings: View {
    @AppStorage(Preferences.Key.crashReports) private var sends = false

    var body: some View {
        SettingsToggle(title: L("Absturzberichte senden"), text: L("Wo im Programm es passiert ist, die Version und dein System. Ohne Namen, Spiele oder Konto."), isOn: $sends)
            .onChange(of: sends) { CrashReports.follow() }
    }
}
