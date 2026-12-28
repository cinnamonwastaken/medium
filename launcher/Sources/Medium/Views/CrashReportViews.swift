import SwiftUI

/// May Medium send reports? The two answers for everything first, then each kind by itself, and on wish what a report looks like at the developer's.
/// The same order and words stand in android's ReportViews.kt and windows/Medium/UI/UpdateViews.cs. Asked once, later under Settings → Privacy.
struct CrashReportSheet: View {
    /// Opened from the settings: then it changes a choice instead of asking for one.
    var changes = false
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<ReportKind>
    private let before: Set<ReportKind>
    @State private var room = Self.height
    private static var height: CGFloat { (FullScreen.shared.window ?? NSApp.mainWindow)?.frame.height ?? 900 }
    init(changes: Bool = false) {
        self.changes = changes
        before = changes ? Set(ReportKind.allCases.filter(\.isOn)) : []
        _chosen = State(initialValue: before)
    }

    var body: some View {
        // In a small window the middle scrolls and the answers stay in sight.
        SheetFrame("", width: 640, height: room < 960 ? min(room - 40, chosen == before ? 792 : 860) : nil, showsFooter: chosen != before) {
            VStack(spacing: 0) {
                LinkPicture(size: 60, named: true)
                Text(ReportFact.title).font(.ui(30, .bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader).padding(.top, 16)
                Text(ReportFact.sentry).font(.ui(15)).foregroundStyle(QuietStyle()).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                ReportPage(chosen: $chosen, answer: answer).padding(.top, 22)
            }
            .frame(maxWidth: .infinity)
        } footer: {
            // Only once something was chosen by hand.
            Button(chosen.isEmpty ? "Sichern" : "Auswahl erlauben") { answer(chosen) }.buttonStyle(PrimaryCapsuleButtonStyle())
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { _ in if room != Self.height { room = Self.height } }
        .onDisappear { if !changes, !CrashReports.wasAsked { CrashReports.choose(Set(ReportKind.allCases.filter(\.isOn)), answered: false) } }   // left without an answer: nothing new is on
    }

    private func answer(_ kinds: Set<ReportKind>) { CrashReports.choose(kinds); dismiss() }
}

/// What holds whatever is chosen. The same words stand in windows/Medium/UI/UpdateViews.cs, android's ReportViews.kt and PRIVACY.md.
struct ReportFact: Identifiable {
    var symbol: String, text: String
    var id: String { symbol }
    static var title: String { L("Darf Medium Fehlerberichte senden?") }
    static var sentry: String { L("Sie helfen dem Entwickler, Fehler zu beheben.\nOhne deine Einwilligung wird nichts gesendet.") }
    static var all: [ReportFact] {
        [ReportFact(symbol: "lock.fill", text: L("Nie dein Name, Konto, Passwörter oder Dateien.")),
         ReportFact(symbol: "globe", text: L("Liegt bei Sentry, einem eigenen Unternehmen, in der EU, höchstens 90 Tage. Nur der Entwickler von Medium liest es.")),
         ReportFact(symbol: "arrow.counterclockwise", text: L("Du kannst es jederzeit unter Einstellungen → Datenschutz ändern."))]
    }
}

/// Everything in one report, line by line.
struct ReportLines: View {
    var draft: ReportDraft
    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 9) {
            ForEach(Array(draft.lines.enumerated()), id: \.offset) { _, line in
                GridRow {
                    Text(verbatim: line.name).foregroundStyle(QuietStyle()).frame(width: 160, alignment: .leading)
                    Text(verbatim: line.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
            }
        }
        .font(.ui(13.5))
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

/// The choice: in the pop-up and in the introduction.
struct ReportPage: View {
    @Binding var chosen: Set<ReportKind>
    var answer: (Set<ReportKind>) -> Void
    @State private var shows = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Yes is the white one (owner's wish); no is as large, beside it, and just as quick.
            HStack(spacing: 12) {
                Button { answer(Set(ReportKind.allCases)) } label: { Text("Alles erlauben") }.buttonStyle(PrimaryCapsuleButtonStyle(wide: true))
                Button { answer([]) } label: { Text("Nicht erlauben") }.buttonStyle(SoftButtonStyle(wide: true))
            }
            Text("Oder wähle selbst").font(.ui(17, .semibold)).accessibilityAddTraits(.isHeader).padding(.top, 8)
            ForEach(ReportKind.allCases) { k in
                SettingsToggle(title: k.title, text: k.text, isOn: Binding { chosen.contains(k) } set: { if $0 { chosen.insert(k) } else { chosen.remove(k) } })
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ReportFact.all) { f in
                    Label { Text(f.text).fixedSize(horizontal: false, vertical: true) } icon: { Icon(f.symbol).foregroundStyle(.white) }
                }
            }
            .font(.ui(13.5)).foregroundStyle(QuietStyle()).padding(.top, 6)
            HStack(spacing: 10) {
                Button(shows ? "Beispiel ausblenden" : "So sieht ein Bericht aus") { withAnimation(.smooth(duration: 0.25)) { shows.toggle() } }
                Button("Datenschutz bei Sentry") { NSWorkspace.shared.open(URL(string: "https://sentry.io/privacy/")!) }
            }
            .buttonStyle(SoftButtonStyle()).padding(.top, 2)
            if shows {
                Text("Das ist alles, was beim Entwickler ankommt, hier von deinem Mac. Nur was passiert ist, ist ausgedacht.").font(.ui(13.5)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                ScrollView { ReportLines(draft: Reports.example(chosen)).padding(18) }
                    .frame(height: 260).background(.black.opacity(0.28), in: .rect(cornerRadius: 18, style: .continuous))
                Text("Beim Senden sieht Sentry technisch bedingt deine IP-Adresse. Sie steht nicht im Bericht.").font(.ui(13.5)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Settings → Privacy: what Medium stands for, in its developer's own words, and what may be sent. The same words stand in windows/Medium/Pages/SettingsPage.cs.
struct PrivacySettings: View {
    @State private var reads = false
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
                SettingsRow(title: L("Wie Medium entsteht"), text: L("Mit KI, als Hobby und dank vieler anderer.")) { Button("Lesen") { reads = true }.buttonStyle(SoftButtonStyle()) }
                    .sheet(isPresented: $reads) { LetterSheet() }
                CrashReportSettings()
                SettingsRow(title: L("Alles im Einzelnen"), text: L("Was Medium speichert und womit es sich verbindet.")) {
                    Button("Ansehen") { NSWorkspace.shared.open(URL(string: "https://github.com/cinnamonwastaken/medium/blob/main/PRIVACY.md")!) }.buttonStyle(SoftButtonStyle())
                }
            }
            SpecialThanks()
        }
    }
}

/// The people behind the parts Medium stands on. The same names stand in windows/Medium/Pages/SettingsPage.cs, android's Pages.kt and README.md; everything in full in CREDITS.md.
struct SpecialThanks: View {
    static var all: [(what: String, who: String)] {
        [
            (L("Windows-Spiele"), L("Wine und seine Autoren, Wine Staging, Ken Thomases, Gcenx")),
            (L("Grafik"), L("Feifan He (DXMT), Philip Rebohle, Joshua Ashton und Robin Kertels (DXVK), Hans-Kristian Arntzen (vkd3d-proton), Erik Faye-Lund und Mike Blumenkrantz (Zink)")),
            (L("Prozessor"), L("Ryan Houdek und alle, die an FEX-Emu mitwirken")),
            (L("Aussehen und Ton"), L("Mathieu Triay (Schrift), Phosphor Icons, Jesús Lastra")),
            (L("Werkzeuge"), L("Martin Storsjö (llvm-mingw), FreeType, Avalonia, SkiaSharp, .NET, QRCoder, Kotlin, Jetpack Compose")),
            (L("Forschung"), L("Daniil Efimenko, notpop, Alexander Theißen, Nefarius, SteamDatabase, SteamRE, Josef Nemec, Vadko"))
        ]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Besonderer Dank").font(.ui(22, .semibold)).accessibilityAddTraits(.isHeader)
            Text("Medium steht auf der Arbeit von Menschen, die ihre verschenken. Ohne sie gäbe es Medium nicht.").font(.ui(16)).lineSpacing(4)
            Grid(alignment: .topLeading, horizontalSpacing: 24, verticalSpacing: 11) {
                ForEach(Self.all, id: \.what) { t in
                    GridRow {
                        Text(verbatim: t.what).foregroundStyle(QuietStyle()).frame(width: 140, alignment: .leading)
                        Text(verbatim: t.who).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .font(.ui(15))
            Text("Und alle, die mit ihnen an diesen Projekten gearbeitet haben.").font(.ui(15)).foregroundStyle(QuietStyle())
            Button("Mitwirkende und Lizenzen") { if let page = Bundle.main.url(forResource: "Credits", withExtension: "html") { NSWorkspace.shared.open(page) } }.buttonStyle(SoftButtonStyle()).padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 620, alignment: .leading)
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
            SettingsRow(title: L("Feedback und Probleme"), text: L("Sag mir, was fehlt, was dir gefällt oder was nicht klappt. Geht auch, wenn Berichte aus sind.")) {
                Button("Schreiben …") { telling = true }.buttonStyle(SoftButtonStyle())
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
                        ReportLines(draft: draft).padding(.vertical, 14)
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
    /// The part of Medium a problem is about, kept while an idea or praise is chosen.
    @State private var part = Reports.Topic.look
    @State private var words = ""
    @State private var sent = false
    @State private var lists = false
    @FocusState private var writing: Bool

    init(game: Game? = nil, topic: Reports.Topic? = nil) { self.game = game; _topic = State(initialValue: topic ?? (game == nil ? .idea : .start)) }

    var body: some View {
        SheetFrame(game == nil ? "Feedback" : L("Problem melden"), subtitle: sent ? nil : game?.name, width: 580) {
            if sent {
                Text(opinion ? "Danke für dein Feedback." : "Danke, dein Bericht ist unterwegs.").font(.ui(17, .semibold)).frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    if game == nil {
                        HStack(spacing: 10) {
                            tile(L("Idee"), "sparkles", topic == .idea) { topic = .idea }
                            tile(L("Lob"), "heart", topic == .good) { topic = .good }
                            tile(L("Problem"), "flag", !opinion) { if opinion { topic = part } }
                        }
                    }
                    if game != nil || !opinion {
                        ChoiceChips(selection: Binding { topic ?? .other } set: { topic = $0; part = $0; writing = true },
                                    choices: (game == nil ? Reports.Topic.medium : Reports.Topic.game).filter { !$0.isOpinion }.map { ($0, $0.word) })
                            .transition(.opacity)
                    }
                    TextEditor(text: $words)
                        .font(.ui(16)).scrollContentBackground(.hidden).scrollIndicators(.never).focused($writing)
                        .accessibilityLabel(asks)
                        .padding(.horizontal, 11).padding(.vertical, 13).frame(height: 150)
                        .overlay(alignment: .topLeading) {
                            if words.isEmpty { Text(asks).font(.ui(16)).foregroundStyle(QuietStyle()).padding(.horizontal, 16).padding(.vertical, 13).allowsHitTesting(false).accessibilityHidden(true) }
                        }
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(along + "\n" + L("Bitte keine Namen oder Passwörter.")).fixedSize(horizontal: false, vertical: true)
                        if !opinion {
                            Button { withAnimation(.smooth(duration: 0.25)) { lists.toggle() } } label: { Text("Welche?").font(.ui(14, .semibold)).foregroundStyle(.white).contentShape(Rectangle()) }
                                .buttonStyle(.plain).accessibilityValue(lists ? L("Geöffnet") : L("Geschlossen"))
                            if lists { Text(all).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
                        }
                    }
                    .font(.ui(14)).foregroundStyle(QuietStyle())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.smooth(duration: 0.25), value: topic)
            }
        } footer: {
            if sent { Button("Fertig") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()) }
            else {
                // One way only: whoever wants an answer writes in public.
                if game == nil {
                    Button { NSWorkspace.shared.open(URL(string: "https://github.com/cinnamonwastaken/medium/issues")!) } label: { Label("Auf GitHub schreiben", icon: "globe") }
                        .buttonStyle(SoftButtonStyle()).help("Dort kann ich dir antworten. Dafür brauchst du ein Konto bei GitHub.")
                    Spacer()
                }
                Button("Senden", action: send).buttonStyle(PrimaryCapsuleButtonStyle())
                    .disabled(topic == nil || opinion && words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .asksBeforeLeaving(!sent && !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, L("Text verwerfen?"), L("Was du geschrieben hast, ist dann weg."))
        .onAppear { writing = true }
    }

    private func tile(_ title: String, _ icon: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); act(); writing = true } label: {
            VStack(spacing: 9) { Icon(icon).font(.ui(24)); Text(title).font(.ui(15, .semibold)) }
                .foregroundStyle(.white.opacity(on ? 1 : 0.7))
                .frame(maxWidth: .infinity).frame(height: 92)
                .background(.white.opacity(on ? 0.2 : 0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
                .keyStop(corner: 16, look: .soft)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var opinion: Bool { topic?.isOpinion == true }
    private var asks: String { switch topic { case .idea: L("Was wünschst du dir?"); case .good: L("Was gefällt dir?"); default: L("Was ist passiert? (freiwillig)") } }
    private var along: String {
        opinion ? L("Nur deine Worte und die Versionen von Medium und macOS gehen mit.")
            : game?.steamAppID != nil ? L("Der Name des Spiels und technische Angaben gehen mit.") : L("Technische Angaben gehen mit.")
    }
    private var all: String {
        L("Einstellungen, letzte Messwerte, Fehlerzeilen aus dem Protokoll, Mediums letzte Schritte, welcher Mac es ist, freier Speicherplatz und die Version von Wine.")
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
