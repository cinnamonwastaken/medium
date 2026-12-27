import SwiftUI

/// What Medium may report, each kind with a yes of its own. Asked once, later under Settings → Privacy.
struct CrashReportSheet: View {
    /// Opened from the settings: then it changes a choice instead of asking for one.
    var changes = false
    @Environment(\.dismiss) private var dismiss
    @State private var chosen = Set(ReportKind.allCases.filter(\.isOn))
    @State private var room = Self.height
    private static var height: CGFloat { (FullScreen.shared.window ?? NSApp.mainWindow)?.frame.height ?? 900 }

    var body: some View {
        // A smaller window gets smaller marks; in a very small one the middle scrolls and the answers stay in sight.
        SheetFrame("", width: 980, height: room < 780 ? room - 40 : nil) {
            VStack(spacing: 0) {
                LinkPicture(size: room < 850 ? 64 : 92, named: true)
                Text(ReportFact.title).font(.ui(32, .bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader).padding(.top, room < 850 ? 12 : 20)
                Text(ReportFact.sentry).font(.ui(15)).foregroundStyle(QuietStyle()).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 800).padding(.top, 8)
                ReportPage(chosen: $chosen).padding(.top, room < 850 ? 22 : 30)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, room < 780 ? 0 : -44)   // beside the way out, not below it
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
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { _ in if room != Self.height { room = Self.height } }
        .onDisappear { if !changes, !CrashReports.wasAsked { CrashReports.choose(Set(ReportKind.allCases.filter(\.isOn)), answered: false) } }   // left without an answer: nothing new is on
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
         ReportFact(symbol: "arrow.counterclockwise", title: L("Du kannst es ändern"), text: L("Jederzeit unter Einstellungen → Datenschutz. Nach dem Ausschalten wird nichts mehr gesendet."))]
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

/// Settings → Privacy: what Medium stands for, in its developer's own words, and what may be sent. The same words stand in windows/Medium/Pages/SettingsPage.cs.
struct PrivacySettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Deine Daten gehören dir.").font(.ui(22, .semibold)).accessibilityAddTraits(.isHeader)
                Text("Ich halte nichts davon, Daten über Menschen zu sammeln. Daten sind wichtig, und sie gehören dem, um den es geht. Deshalb hat Medium keine Werbung, kein Tracking, kein eigenes Konto und keinen Server, der etwas über dich erfahren könnte.")
                Text("Ich will dir nichts verkaufen, und ich verkaufe nichts über dich. Ich möchte Produkte machen, die wirklich helfen und die Menschen gern benutzen.")
                Text("Wenn etwas kaputtgeht, hilft mir ein Bericht, es zu reparieren. Er geht nur mit deinem Ja raus, und du entscheidest hier, was drinstehen darf.")
                Text("Vom Entwickler von Medium").font(.ui(14, .semibold)).foregroundStyle(QuietStyle()).padding(.top, 2)
            }
            .font(.ui(16)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 620, alignment: .leading)
            SettingsCard {
                CrashReportSettings()
                SettingsRow(title: L("Alles im Einzelnen"), text: L("Was Medium speichert und womit es sich verbindet.")) {
                    Button("Ansehen") { NSWorkspace.shared.open(URL(string: "https://github.com/cinnamonwastaken/medium/blob/main/PRIVACY.md")!) }.buttonStyle(SoftButtonStyle())
                }
            }
        }
    }
}

struct CrashReportSettings: View {
    @State private var on = ReportKind.allCases.filter(\.isOn)
    @State private var choosing = false
    @State private var telling = false
    @State private var asks = ReportOffer.isOn
    @State private var number = ReportNumber.now

    var body: some View {
        Group {
            SettingsRow(title: L("Berichte an den Entwickler"), text: on.isEmpty ? L("Aus. Medium schickt nichts.") : on.map(\.title).joined(separator: ", ")) {
                Button("Auswählen …") { choosing = true }.buttonStyle(SoftButtonStyle())
            }
            if let number {
                SettingsRow(title: L("Zufällige Nummer"), text: number) {
                    Button("Neu erzeugen") { ReportNumber.renew(); CrashReports.choose(Set(ReportKind.allCases.filter(\.isOn)), answered: false); self.number = ReportNumber.now }.buttonStyle(SoftButtonStyle())
                }
            }
            SettingsToggle(title: L("Fragen, wenn etwas schiefgeht"), text: L("Nach einem Absturz oder gescheiterten Start, wenn solche Berichte aus sind. Du siehst den Bericht vorher."),
                           isOn: Binding { asks } set: { asks = $0; ReportOffer.isOn = $0 })
            SettingsRow(title: L("Problem melden"), text: L("Sag, was nicht klappt. Geht auch, wenn Berichte aus sind.")) {
                Button("Melden …") { telling = true }.buttonStyle(SoftButtonStyle())
            }
        }
        .sheet(isPresented: $choosing, onDismiss: { on = ReportKind.allCases.filter(\.isOn); number = ReportNumber.now }) { CrashReportSheet(changes: true) }
        .sheet(isPresented: $telling) { ProblemSheet() }
    }
}

/// Right after something went wrong: one report, with everything that is in it. Goes out only with the press.
struct ReportOfferSheet: View {
    var draft: ReportDraft
    @Environment(\.dismiss) private var dismiss
    @State private var sent = false

    var body: some View {
        SheetFrame(sent ? L("Der Bericht ist unterwegs") : L("Einen Bericht darüber senden?"), subtitle: draft.title, width: 640) {
            if !sent {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Er geht an den Entwickler von Medium und liegt bei Sentry in der EU, höchstens 90 Tage.\nDas ist der ganze Inhalt:")
                        .font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 10) {
                            ForEach(Array(draft.lines.enumerated()), id: \.offset) { _, line in
                                GridRow {
                                    Text(verbatim: line.name).foregroundStyle(QuietStyle()).frame(width: 160, alignment: .leading)
                                    Text(verbatim: line.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                                }
                            }
                        }
                        .font(.ui(13.5)).padding(.vertical, 14)
                    }
                    .frame(height: 300)
                    .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 26) } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } footer: {
            if sent { Button("Fertig") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()) }
            else {
                Button("Nicht mehr fragen") { ReportOffer.isOn = false; dismiss() }.buttonStyle(SoftButtonStyle())
                Spacer(minLength: 0)
                Button("Nicht senden") { dismiss() }.buttonStyle(SoftButtonStyle())
                Button("Senden") { Reports.sendOffered(draft); sent = true }.buttonStyle(SoftButtonStyle())
            }
        }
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
                         ? L("Mit dabei: der Name des Spiels, seine Einstellungen und letzten Messwerte, Fehlerzeilen aus seinem Protokoll, Mediums letzte Schritte und Einstellungen, welcher Mac es ist, freier Speicherplatz und die Version von Wine. Schreib keine Namen oder Passwörter dazu.")
                         : L("Mit dabei: Einstellungen, letzte Messwerte, Fehlerzeilen aus dem Protokoll, Mediums letzte Schritte, welcher Mac es ist, freier Speicherplatz und die Version von Wine. Schreib keine Namen oder Passwörter dazu."))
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
