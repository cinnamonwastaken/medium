import SwiftUI

/// What Medium may report, each kind with a yes of its own. Asked once, later under Settings → General.
struct CrashReportSheet: View {
    /// Opened from the settings: then it changes a choice instead of asking for one.
    var changes = false
    @Environment(\.dismiss) private var dismiss
    @State private var chosen = Set(ReportKind.allCases.filter(\.isOn))

    var body: some View {
        // In a small window the middle scrolls, the answers stay in sight.
        let room = (NSApp.mainWindow ?? NSApp.keyWindow)?.frame.height ?? 900
        SheetFrame("", width: 980, height: room < 810 ? room - 40 : nil) {
            VStack(spacing: 0) {
                LinkPicture(size: 92, named: true)
                Text(ReportFact.title).font(.ui(32, .bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader).padding(.top, 20)
                Text(ReportFact.sentry).font(.ui(15)).foregroundStyle(QuietStyle()).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 800).padding(.top, 8)
                ReportPage(chosen: $chosen).padding(.top, 30)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, -44)   // beside the way out, not below it
        } footer: {
            Button("Datenschutz bei Sentry") { NSWorkspace.shared.open(URL(string: "https://sentry.io/privacy/")!) }.buttonStyle(SoftButtonStyle())
            Spacer(minLength: 0)
            if changes {
                Button("Sichern") { answer(chosen) }.buttonStyle(PrimaryCapsuleButtonStyle())
            } else {
                // Yes and no look the same: nobody is to be led to a yes. White comes only with a choice of one's own.
                Button("Nicht erlauben") { answer([]) }.buttonStyle(SoftButtonStyle())
                if chosen.isEmpty { Button("Alles erlauben") { answer(Set(ReportKind.allCases)) }.buttonStyle(SoftButtonStyle()) }
                else { Button("Auswahl erlauben") { answer(chosen) }.buttonStyle(PrimaryCapsuleButtonStyle()) }
            }
        }
        .onDisappear { if !changes, !CrashReports.wasAsked { CrashReports.choose(Set(ReportKind.allCases.filter(\.isOn))) } }   // left without an answer: nothing new is on
    }

    private func answer(_ kinds: Set<ReportKind>) { CrashReports.choose(kinds); dismiss() }
}

/// What holds whatever is chosen. The same words stand in windows/Medium/UI/UpdateViews.cs and PRIVACY.md.
struct ReportFact: Identifiable {
    var symbol: String, title: String, text: String
    var id: String { symbol }
    static var title: String { L("Darf Medium Daten an Sentry senden?") }
    static var sentry: String { L("Medium kann Berichte über Fehler und Leistung an Sentry senden. Sentry ist ein eigenständiges Unternehmen, das sie für den Entwickler von Medium speichert. Sie dienen nur dazu, Probleme zu finden und zu beheben. Ohne deine Einwilligung wird nichts gesendet.") }
    static var all: [ReportFact] {
        [ReportFact(symbol: "lock.fill", title: L("Nie dabei"), text: L("Dein Name, dein Steam-Konto, Passwörter, Ordner, Dateien, Bilder und andere Aktivitäten auf dem Mac.")),
         ReportFact(symbol: "globe", title: L("Wo es liegt"), text: L("Auf Servern von Sentry in der EU, höchstens 90 Tage. Medium selbst hat keinen Server.")),
         ReportFact(symbol: "person", title: L("Wer es sieht"), text: L("Der Entwickler von Medium. Beim Senden sieht Sentry technisch bedingt die IP-Adresse. Sie ist nicht Teil des Berichts.")),
         ReportFact(symbol: "arrow.counterclockwise", title: L("Du kannst es ändern"), text: L("Jederzeit unter Einstellungen → Allgemein. Nach dem Ausschalten wird nichts mehr gesendet."))]
    }
}

/// Sentry and Medium in white, and six dots between them that turn like a loading sign.
struct LinkPicture: View {
    var size: CGFloat
    var named = false
    @State private var turns = 0.0
    @Environment(\.lessMotion) private var lessMotion

    var body: some View {
        HStack(alignment: .top, spacing: size * 0.62) {
            side("Sentry") { Icon("mark.sentry").font(.ui(size / 1.22)).foregroundStyle(.white) }
            ZStack {
                ForEach(0..<6, id: \.self) { n in
                    // The first is the brightest and largest, the rest fall off behind it.
                    let k = n == 0 ? 0 : Double(6 - n)
                    Circle().fill(.white.opacity(1 - k * 0.11)).frame(width: size * (0.13 - k * 0.0085), height: size * (0.13 - k * 0.0085))
                        .offset(y: -size * 0.34).rotationEffect(.degrees(Double(n) * 60))
                }
            }
            .frame(width: size, height: size).rotationEffect(.degrees(turns * 60))
            side("Medium") {
                Icon("mark.medium").font(.ui(size * 0.86 / 1.22))
                    .foregroundStyle(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Von Medium zu Sentry")
        // Two times round, a step at a time, then they rest.
        .task {
            guard !lessMotion else { return }
            try? await Task.sleep(for: .milliseconds(500))
            for _ in 0..<12 where !Task.isCancelled {
                withAnimation(.spring(duration: 0.42, bounce: 0.25)) { turns += 1 }
                try? await Task.sleep(for: .milliseconds(472))
            }
        }
    }

    private func side(_ name: String, @ViewBuilder _ picture: () -> some View) -> some View {
        VStack(spacing: 10) {
            picture().frame(width: size, height: size)
            if named { Text(verbatim: name).font(.ui(15, .semibold)) }
        }
    }
}

/// The choice, and what becomes of it: in the pop-up and in the introduction.
struct ReportPage: View {
    @Binding var chosen: Set<ReportKind>
    var body: some View {
        HStack(alignment: .top, spacing: 48) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Was darf Medium schicken?").font(.ui(17, .semibold)).accessibilityAddTraits(.isHeader)
                ForEach(ReportKind.allCases) { k in
                    SettingsToggle(title: k.title, text: k.text, isOn: Binding { chosen.contains(k) } set: { if $0 { chosen.insert(k) } else { chosen.remove(k) } })
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 22) {
                ForEach(ReportFact.all) { f in
                    VStack(alignment: .leading, spacing: 5) {
                        Label { Text(f.title) } icon: { Icon(f.symbol) }.font(.ui(15, .semibold)).accessibilityAddTraits(.isHeader)
                        Text(f.text).font(.ui(13.5)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(width: 330, alignment: .leading)
        }
    }
}

/// Settings → General.
struct CrashReportSettings: View {
    @State private var on = ReportKind.allCases.filter(\.isOn)
    @State private var choosing = false
    @State private var telling = false

    var body: some View {
        Group {
            SettingsRow(title: L("Berichte an den Entwickler"), text: on.isEmpty ? L("Aus. Medium schickt nichts.") : on.map(\.title).joined(separator: ", ")) {
                Button("Auswählen …") { choosing = true }.buttonStyle(SoftButtonStyle())
            }
            SettingsRow(title: L("Problem melden"), text: L("Sag, was nicht klappt. Geht auch, wenn Berichte aus sind.")) {
                Button("Melden …") { telling = true }.buttonStyle(SoftButtonStyle())
            }
        }
        .sheet(isPresented: $choosing, onDismiss: { on = ReportKind.allCases.filter(\.isOn) }) { CrashReportSheet(changes: true) }
        .sheet(isPresented: $telling) { ProblemSheet() }
    }
}

/// The user says what is wrong. Goes out with the press, whatever else is switched off.
struct ProblemSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var game: Game?
    @State var topic: Reports.Topic?
    @State private var words = ""
    @State private var sent = false

    var body: some View {
        SheetFrame(L("Problem melden"), subtitle: game?.name, width: 560) {
            if sent {
                Text("Danke, dein Bericht ist unterwegs.").font(.ui(17, .semibold)).frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    Choices(options: game == nil ? [.start, .controls, .other] : Reports.Topic.allCases, arrangement: .list, single: true, title: \.title) { topic == $0 } pick: { t, _ in topic = t }
                        .padding(.leading, -18)
                    PlainTextField(title: L("Was ist passiert?"), prompt: L("Was ist passiert? (freiwillig)"), text: $words)
                    Text(game?.steamAppID != nil
                         ? L("Mit dabei: der Name des Spiels, seine Einstellungen und letzten Messwerte, Fehlerzeilen aus seinem Protokoll und welcher Mac es ist. Schreib keine Namen oder Passwörter dazu.")
                         : L("Mit dabei: Einstellungen, letzte Messwerte, Fehlerzeilen aus dem Protokoll und welcher Mac es ist. Schreib keine Namen oder Passwörter dazu."))
                        .font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } footer: {
            if sent { Button("Fertig") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()) }
            else { Button("Bericht senden", action: send).buttonStyle(PrimaryCapsuleButtonStyle()).disabled(topic == nil) }
        }
    }

    private func send() {
        guard let topic, !sent else { return }
        sent = true
        Task {
            let log = if let game { await store.recentLog(game.id) } else { "" }
            Reports.byHand(topic, words: words, game: game, session: game.flatMap { store.sessions[$0.id]?.last }, log: log)
        }
    }
}
