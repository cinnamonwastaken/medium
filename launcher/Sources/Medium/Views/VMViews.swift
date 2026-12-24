import SwiftUI

/// State of the Linux VM (Path B) with the one action that fits: set up, cancel, retry, stop.
/// Used under "Laufzeit" and on a game page while it starts.
struct VMStatusView: View {
    @Environment(LibraryStore.self) private var store
    var centered = false
    var showActions = true

    var body: some View {
        let vm = store.vm
        VStack(spacing: 12) {
            switch vm.phase {
            case .settingUp(let step, let fraction):
                row(L("Linux wird eingerichtet"), step) {
                    if !centered { cancel }
                }
                ProgressLine(fraction: fraction)
                if centered { cancel }
            case .starting:
                row(L("Linux startet …"), L("Das dauert einen Moment.")) { ProgressView().controlSize(.small) }
            case .stopping:
                row(L("Linux wird beendet …"), L("Das dauert einen Moment.")) { ProgressView().controlSize(.small) }
            case .running:
                row(L("Linux läuft"), L("Spiele erscheinen im Fenster „Medium“.")) {
                    if showActions { Button("Linux beenden") { vm.stop() } }
                }
            case .stopped:
                row(L("Linux ist eingerichtet"), L("Es startet von selbst, sobald du ein Spiel startest.")) {}
            case .failed(let msg):
                row(vm.isSetUp ? L("Linux ist nicht gestartet") : L("Die Einrichtung hat nicht geklappt"), msg, warning: true) {
                    if showActions {
                        Button(vm.isSetUp ? "Erneut versuchen" : "Einrichtung wiederholen") {
                            if vm.isSetUp { Task { try? await vm.ensureRunning() } } else { vm.setUp() }
                        }
                    }
                }
            case .notSetUp:
                let missing = vm.missingTools
                row(L("Linux ist noch nicht eingerichtet"), missing.isEmpty
                    ? L("Windows-Spiele laufen hier in einem kleinen Linux neben macOS. Medium lädt es beim ersten Spiel von selbst: einmalig rund 2 GB, etwa 10 Minuten.")
                    : L("Auf diesem Mac fehlt dafür noch: \(missing.joined(separator: ", ")).")) {
                    if showActions { Button("Jetzt einrichten") { vm.setUp() }.disabled(!missing.isEmpty) }
                }
            }
        }
        .buttonStyle(SoftButtonStyle())
        .animation(.smooth(duration: 0.25), value: vm.phase.isBusy)
    }

    private func row<C: View>(_ title: String, _ text: String, warning: Bool = false, @ViewBuilder _ control: () -> C) -> some View {
        SetupRow(title: title, text: text, warning: warning, centered: centered, control: control)
    }

    @ViewBuilder private var cancel: some View {
        if showActions { Button("Abbrechen") { store.vm.cancelSetUp() }.help("Einrichtung abbrechen") }
    }
}
