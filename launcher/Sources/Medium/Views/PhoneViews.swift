import SwiftUI

/// Settings → Controllers: the phones that belong to this Mac.
struct PhoneSettings: View {
    private let link = PhoneLink.shared
    @State private var pairing = false
    @State private var leaving: Phone?

    var body: some View {
        SettingsRow(title: L("Handy verbinden"), text: link.failed ? L("Ein anderes Programm belegt den Anschluss, den Medium dafür braucht.")
                    : L("Mit der Medium-App für Android siehst du deine Spiele auf dem Handy, startest sie von dort und steuerst sie damit.")) {
            Button("Verbinden") { pairing = true }.buttonStyle(SoftButtonStyle())
        }
        .sheet(isPresented: $pairing) { PhonePairSheet() }
        .confirmationDialog("Dieses Handy entfernen?", isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, presenting: leaving) { p in
            Button("Entfernen", role: .destructive) { link.forget(p.id) }
        } message: { _ in Text("Es kann danach nichts mehr in Medium sehen oder starten, bis du es wieder verbindest.") }
        ForEach(link.phones) { p in
            SettingsRow(title: p.name, text: link.playing.contains(p.id) ? L("Verbunden, als Controller") : link.connected.contains(p.id) ? L("Verbunden")
                        : L("Zuletzt \(p.seen.formatted(.relative(presentation: .named)))")) {
                Button("Entfernen") { leaving = p }.buttonStyle(SoftButtonStyle())
            }
        }
    }
}

struct PhonePairSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let link = PhoneLink.shared

    var body: some View {
        SheetFrame(link.justPaired == nil ? L("Handy verbinden") : L("Verbunden"), width: 560) {
            HStack(alignment: .center, spacing: 32) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(link.offer == nil || link.failed ? 0.08 : 1))
                    if let url = link.failed ? nil : link.offer, let img = SteamAuth.qrImage(url, size: 200) {
                        Image(nsImage: img).interpolation(.none).accessibilityLabel("QR-Code zum Verbinden")
                    } else if link.justPaired != nil {
                        Icon("checkmark").font(.system(size: 54, weight: .medium)).foregroundStyle(.white).accessibilityHidden(true)
                    }
                }
                .frame(width: 224, height: 224)
                VStack(alignment: .leading, spacing: 14) {
                    if let p = link.justPaired {
                        Text("\(p.name) gehört jetzt zu Medium.")
                        Button("Fertig") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
                    } else if link.failed {
                        Text("Ein anderes Programm belegt den Anschluss, den Medium dafür braucht. Medium versucht es weiter.")
                    } else if link.offline {
                        Text("Dieser Mac ist mit keinem Netzwerk verbunden. Verbinde ihn mit demselben WLAN wie dein Handy, dann erscheint der Code hier.")
                    } else {
                        Text("Installiere die Medium-App auf deinem Android-Handy und richte dann die Kamera auf den Code.")
                        Text("Kopiert die Kamera den Code nur, füge ihn in der App ein.")
                        Text("Handy und Mac müssen im selben WLAN sein. Fragt macOS, ob Medium Verbindungen annehmen darf, erlaube es.")
                    }
                }
                .foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.smooth(duration: 0.3), value: link.justPaired)
        .onAppear { link.beginPairing() }
        .onDisappear { link.endPairing() }
    }
}
