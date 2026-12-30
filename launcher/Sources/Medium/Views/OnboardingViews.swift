import AppKit
import SwiftUI

/// Shows a Steam QR code, waits for approval in the Steam mobile app, then calls `onDone`.
/// Expired codes are replaced silently; only real failures are shown.
struct SteamSignInView: View {
    /// The text stands next to the code instead of below it.
    var beside = false
    var onDone: () -> Void
    @State private var url: String?
    @State private var scanned = false
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        let layout = beside ? AnyLayout(HStackLayout(alignment: .center, spacing: 32)) : AnyLayout(VStackLayout(spacing: 18))
        layout {
            code
            VStack(alignment: beside ? .leading : .center, spacing: 12) {
                if let error {
                    Text(error)
                    Button("Neuen Code anzeigen") { self.error = nil; attempt += 1 }.buttonStyle(SoftButtonStyle())
                } else if scanned {
                    Text("Bestätige die Anmeldung in der Steam-App.")
                } else {
                    Text("Öffne die Steam-App auf deinem Handy, tippe auf das Schild-Symbol und scanne den Code.")
                }
            }
            .font(.ui(14))
            .foregroundStyle(QuietStyle())
            .multilineTextAlignment(beside ? .leading : .center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 300, height: 76, alignment: beside ? .leading : .top)
        }
        .task(id: attempt) { await run() }
    }

    /// The code needs its white ground: phones read it from there.
    private var code: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(url == nil || error != nil ? 0.08 : 1))
            if let url, error == nil, let img = SteamAuth.qrImage(url, size: 172) {
                Image(nsImage: img)
                    .interpolation(.none)
                    .opacity(scanned ? 0.08 : 1)
                    .transition(.opacity)
                    .accessibilityLabel("QR-Code für die Steam-Anmeldung")
            } else if error == nil {
                ProgressView()
            } else {
                Icon("qrcode").font(.system(size: 54)).foregroundStyle(.white)
            }
            if scanned {
                Icon("iphone.gen3.radiowaves.left.and.right")
                    .font(.system(size: 46, weight: .medium))
                    .foregroundStyle(.black)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 196, height: 196)
        .animation(.smooth(duration: 0.3), value: url)
        .animation(.smooth(duration: 0.3), value: scanned)
    }

    private func run() async {
        url = nil; scanned = false
        do {
            var session = try await SteamAuth.begin()
            url = session.challengeURL
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(session.interval))
                switch try await SteamAuth.poll(session) {
                case .waiting(let s): scanned = s
                case .newCode(let u, let client): session.challengeURL = u; if let client, !client.isEmpty { session.clientID = client }; url = u; scanned = false
                case .approved: onDone(); return
                }
            }
        } catch is CancellationError {
        } catch let SteamAuthError.eresult(code) where SteamAuthError.expiredCodes.contains(code) {
            attempt += 1                                   // code timed out: show a fresh one
        } catch let e as URLError where e.code == .notConnectedToInternet {
            error = L("Keine Internetverbindung.")
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The welcome: one question per page about what the user likes, then Steam, other stores and what Windows
/// games need, and at the end games that fit. Every page can be passed over; answers are saved at once.
/// Fills whatever it is given, a sheet or the whole window. It ends by setting `didOnboard`.
struct WelcomeView: View {
    /// Shown again after an update: one short page, everything else on request.
    var renewed = false
    /// Asked for all of it again: then the first page is the one with the name.
    @State private var all = false
    private var short: Bool { renewed && !all }
    /// Who had Medium before the letter was in it reads that first, then what is new.
    @State private var tells = !Letter.isRead
    private var letterFirst: Bool { short && tells && !store.family.isOn }
    var close: () -> Void = {}
    private enum Step: Int, CaseIterable { case hello, letter, who, genres, tags, company, pace, mood, input, steam, runtime, reports, picks }

    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(\.lessMotion) private var reduceMotion
    @AppStorage("didOnboard") private var didOnboard = false
    @State private var step = Step.hello
    @State private var signedIn = false
    @State private var searching = false
    @State private var settingUpJunior = false
    @State private var reports = Set(ReportKind.allCases.filter(\.isOn))
    /// Something on the page about reports was pressed. Passed over, an older yes does not grow.
    @State private var answeredReports = false
    /// The answer the trackpad preset was last matched to.
    @State private var input: Taste.Input?
    @FocusState private var typing: Bool
    /// Where the page's parts stand: 0 = in place, -1 and 1 = gone to the left and right.
    @State private var slide: CGFloat = 0
    @State private var ready = NextGuard()
    /// The page has been there long enough for a press to be meant for it.
    @State private var settled = false
    @State private var asksToSkip = false
    /// How much of the first page has come: the words before the name, the sentence, the field, the button.
    @State private var greeted = 0
    private let hand = WordHandover.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            page
                .environment(\.pageSlide, slide)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(step)
                .transition(.identity)   // `slide` moves the parts
                .padding(.top, 30)
            footer
        }
        .frame(maxWidth: 900, maxHeight: 700)
        .padding(.horizontal, 40).padding(.top, max(28, FullScreen.shared.strip + 18)).padding(.bottom, 24)
        .frame(minWidth: 720, idealWidth: 860, maxWidth: .infinity, minHeight: 540, idealHeight: 620, maxHeight: .infinity)
        .background {
            HomeScene(image: nil, tint: Self.tints[step.rawValue % Self.tints.count], moving: !reduceMotion, alone: true).ignoresSafeArea()
                .overlay {
                    if step == .hello, !short, !known.isEmpty {
                        PassingCovers(entries: known, moving: motion).opacity(slide == 0 && greeted > 1 ? 1 : 0)
                            .animation(.smooth(duration: slide == 0 ? 1.2 : 0.2), value: slide == 0 && greeted > 1)
                            .ignoresSafeArea().transition(.opacity).accessibilityHidden(true)
                    } else if step == .hello, !short {
                        // Nothing installed yet: Medium's own disc, as in the installer.
                        GeometryReader { g in
                            // It ends where the page's words and buttons end.
                            let size = min(g.size.height * 0.5, g.size.width * 0.3, 360)
                            TurningDisc(size: size).position(x: min(g.size.width - 40, g.size.width / 2 + 450) - size / 2, y: g.size.height * 0.5)
                        }
                        .opacity(slide == 0 && greeted > 1 ? 1 : 0).animation(.smooth(duration: slide == 0 ? 1.2 : 0.2), value: slide == 0 && greeted > 1)
                        .allowsHitTesting(false).ignoresSafeArea().transition(.opacity).accessibilityHidden(true)
                    }
                }
        }
        .background { Button("Alles überspringen") { ask() }.keyboardShortcut(.cancelAction).opacity(0).focusable(false).accessibilityHidden(true) }
        .sheet(isPresented: $asksToSkip) { SkipSheet { finish() } }
        .startsWithKeys(step.rawValue)
        .onAppear {
            input = store.taste.input; PadInput.shared.welcoming = true
            if let s = Showing.what, s.name == "intro", let at = Step.allCases.first(where: { "\($0)" == s.detail || "\($0.rawValue)" == s.detail }) { step = at }
            if short || step != .hello { arrived() }
        }
        .task { if !short, step == .hello { await greet() } }
        .onDisappear { PadInput.shared.welcoming = false }
        .task { await store.checkForRuntime() }
        .task { signedIn = await Task.detached { SteamAuth.isSignedIn }.value }   // asks the keychain
    }

    private enum Who: Identifiable, CaseIterable {
        case me, child
        var id: Self { self }
        var title: String { self == .me ? L("Ich selbst") : L("Ein Kind") }
        var detail: String { self == .me ? L("Alles bleibt, wie du es einstellst.") : L("Mit Altersangaben, Sperren und Spielzeiten. Eine PIN gehört den Eltern.") }
    }

    /// Each page has a light of its own.
    private static let tints: [Color] = [.indigo, .purple, .pink, .orange, .teal, .blue]

    // MARK: Frame

    /// The page is there: from a moment later on a press means it.
    private func arrived() {
        ready.shows(at: ProcessInfo.processInfo.systemUptime)
        let page = step
        Task { try? await Task.sleep(for: .seconds(NextGuard.wait)); if step == page, ready.shownAt != nil { settled = true } }
    }

    /// Whether the press that is being handled may lead to the next page.
    private var meant: Bool {
        let p = NextGuard.press
        return ready.takes(at: ProcessInfo.processInfo.systemUptime, held: p.held, clicks: p.clicks)
    }

    /// The first page comes part by part, after the word from the opening has landed in its headline.
    private func greet() async {
        for _ in 0..<250 where hand.isComing { try? await Task.sleep(for: .milliseconds(16)) }
        if Task.isCancelled { return }
        hand.isComing = false
        arrived()
        for n in 1...4 {
            withAnimation(.smooth(duration: 0.45)) { greeted = reduceMotion ? 4 : n }
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(120)) }
        }
        typing = true
        if Showing.what?.name == "skip" { try? await Task.sleep(for: .milliseconds(500)); asksToSkip = true }
    }

    /// Esc, a controller's B and "Skip everything". With nothing left to lose nobody is asked.
    private func ask() {
        guard ready.shownAt != nil, !NextGuard.press.held else { return }
        // How Medium is made is the one page nobody passes over unseen.
        if step == .hello, !Letter.isRead, !short, !store.family.isOn { go(1); return }
        if short || step == .picks { if meant { finish() } } else { asksToSkip = true }
    }

    /// The games Medium knows already, for the first page.
    private var known: [CatalogEntry] { Array(store.homeGames.filter { ($0.gameID != nil || $0.installed) && !$0.art.isEmpty }.prefix(8)) }
    @MotionAllowed private var motion: Bool

    private var header: some View {
        HStack(spacing: 20) {
            Capsule().fill(.white.opacity(0.14))
                .overlay(alignment: .leading) {
                    Rectangle().fill(.white)
                        .scaleEffect(x: CGFloat(step.rawValue + 1) / CGFloat(Step.allCases.count), anchor: .leading)
                }
                .clipShape(Capsule())
                .frame(height: 2)
                .accessibilityElement()
                .accessibilityLabel("Seite \(step.rawValue + 1) von \(Step.allCases.count)")
            if step != .picks {
                Button(short ? "Später" : "Alles überspringen") { ask() }
                    .buttonStyle(QuietButtonStyle())
                    .help("Willkommensbildschirm schließen. Die Fragen stehen auch in den Einstellungen.")
            }
        }
        .frame(height: 20)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if step != .hello {
                Button("Zurück") { go(-1) }.buttonStyle(QuietButtonStyle())
            }
            Spacer()
            if step == .genres || step == .tags {
                Text("Pfeiltasten und Eingabetaste wählen").font(.ui(12)).foregroundStyle(.tertiary)
            }
            // The page has its own main action: installing.
            if step == .runtime, needsInstall {
                Button("Später") { if meant { go(1) } }.buttonStyle(SoftButtonStyle())
            } else if short, step == .hello {
                if letterFirst {
                    Button("Weiter") { if meant { Haptics.snap(); withAnimation(.smooth(duration: 0.4)) { tells = false }; settled = false; arrived() } }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
                } else {
                Button("Einrichtung noch einmal ansehen") { Haptics.snap(); withAnimation(.smooth(duration: 0.4)) { all = true }; greeted = 0; ready.shows(at: nil); settled = false; Task { await greet() } }.buttonStyle(SoftButtonStyle())
                Button("Los geht’s") { if meant { finish() } }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
                }
            } else {
                Button(nextTitle) { if meant { step == .picks ? finish() : go(1) } }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(height: 40)
        .padding(.top, 20)
        .opacity(step == .hello && !short && greeted < 4 ? 0 : 1)
    }

    private var nextTitle: String {
        let open = switch step {
        case .genres: store.taste.genres.isEmpty
        case .tags: store.taste.tags.isEmpty
        case .input: store.taste.input == nil
        case .steam: !signedIn
        case .reports: reports.isEmpty
        default: false
        }
        return step == .picks ? L("Los geht’s") : open ? L("Überspringen") : L("Weiter")
    }

    private func go(_ by: Int) {
        // One page leaves at a time.
        guard let next = Step(rawValue: step.rawValue + by), ready.shownAt != nil else { return }
        if step == .input { matchTrackpad() }
        if step == .reports, by > 0 { CrashReports.choose(reports, answered: answeredReports || ReportKind.saysMore) }   // passed over: what was on before goes on, new people have nothing on
        if step == .steam { Task { await store.refreshPicks() } }   // ready when the last page shows
        Haptics.snap()
        ready.shows(at: nil); settled = false; typing = false
        slide = by > 0 ? -1 : 1   // the parts move by themselves (`PagePart`)
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 190))
            withAnimation(.smooth(duration: 0.4)) { step = next }
            slide = by > 0 ? 1 : -1
            try? await Task.sleep(for: .milliseconds(20))   // laid out once on its side
            slide = 0
            arrived()
        }
    }

    /// Goes on by itself after a click on the one answer, once it could be seen.
    private func goOn(from here: Step) {
        guard meant else { return }   // the answer counts, the page stays
        Task {
            try? await Task.sleep(for: .milliseconds(320))
            if step == here { go(1) }
        }
    }

    /// "Allow All" and "Don't Allow": kept at once, then on to the next page. Every press counts, also one right after the page came.
    private func answer(_ kinds: Set<ReportKind>) {
        reports = kinds; answeredReports = true
        CrashReports.choose(kinds)
        Task {
            try? await Task.sleep(for: .milliseconds(320))
            for _ in 0..<100 where step == .reports && ready.shownAt == nil { try? await Task.sleep(for: .milliseconds(20)) }
            if step == .reports { go(1) }
        }
    }

    /// Whoever shows this view watches `didOnboard`.
    private func finish() {
        matchTrackpad()
        if !store.taste.isEmpty { Task { await store.refreshPicks() } }
        Haptics.thump()
        Changelog.read()
        didOnboard = true
        close()
    }

    private func matchTrackpad() {
        Taste.matchTrackpad(from: input, to: store.taste.input)
        input = store.taste.input
    }

    // MARK: Pages

    @ViewBuilder private var page: some View {
        @Bindable var store = store
        switch step {
        case .hello: if letterFirst { letter } else if short { news } else { hello }
        case .letter: letter
        case .who:
            Question(title: L("Wer spielt hier?"), text: store.family.isOn ? L("Medium Mini ist an. Ändern können das die Eltern in den Einstellungen.") : L("Für Kinder sortiert Medium anders und passt auf, was sie spielen.")) {
                Choices(options: Who.allCases, arrangement: .list, single: true, takesFocus: true, title: \.title, detail: \.detail) {
                    $0 == (store.family.isOn ? .child : .me)
                } pick: { v, chosen in
                    if store.family.isOn { return goOn(from: .who) }
                    if v == .child { settingUpJunior = true } else if chosen { goOn(from: .who) }
                }
                .padding(.leading, -18)
            }
            .sheet(isPresented: $settingUpJunior) { JuniorSetupSheet { goOn(from: .who) } }
        case .genres:
            Question(title: store.taste.name.isEmpty ? L("Was spielst du gern?") : L("Was spielst du gern, \(store.taste.name)?"),
                     text: L("Wähle so viel, wie du magst.")) {
                Choices(options: Taste.Genre.allCases, arrangement: .grid, takesFocus: true, title: \.title) {
                    store.taste.genres.contains($0)
                } pick: { g, _ in store.taste.genres.formSymmetricDifference([g]) }
                .padding(.leading, -18)
            }
        case .tags:
            Question(title: L("Und was genau?"), text: L("Tipp alles an, was dich anspricht. Je mehr, desto besser die Vorschläge.")) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(TasteTag.groups) { g in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(g.title).font(.ui(14, .semibold)).foregroundStyle(QuietStyle())
                                Choices(options: g.tags, arrangement: .row, filled: true, title: \.title) { store.taste.tags.contains($0.id) } pick: { t, _ in
                                    store.taste.tags.formSymmetricDifference([t.id])
                                }
                            }
                        }
                    }
                    .padding(.vertical, 10)
                }
                .scrollIndicators(.never)
                .scrollClipDisabled()   // the pills reach out past the words' edge
                .fadesAtEnds(24)
            }
        case .company: single(L("Allein oder mit anderen?"), Taste.Company.allCases, \.title, { _ in "" }, $store.taste.company)
        case .pace: single(L("Wie lange spielst du am Stück?"), Taste.Pace.allCases, \.title, \.detail, $store.taste.pace)
        case .mood: single(L("Worauf hast du meistens Lust?"), Taste.Mood.allCases, \.title, { _ in "" }, $store.taste.mood)
        case .input:
            Question(title: L("Womit spielst du?")) {
                VStack(alignment: .leading, spacing: 24) {
                    Choices(options: Taste.Input.allCases, arrangement: .list, single: true, takesFocus: true, title: \.title, detail: \.detail) {
                        store.taste.input == $0
                    } pick: { v, chosen in
                        store.taste.input = v
                        // The trackpad has a note to read.
                        if chosen, v != .trackpad { goOn(from: .input) }
                    }
                    .padding(.leading, -18)
                    Text("Manche Windows-Spiele sind auf dem Trackpad schwierig. Medium passt sie für dich an, du musst nichts einstellen.")
                        .font(.ui(14)).foregroundStyle(QuietStyle()).frame(maxWidth: 480, alignment: .leading)
                        .opacity(store.taste.input == .trackpad ? 1 : 0)
                        .accessibilityHidden(store.taste.input != .trackpad)
                        .animation(.smooth(duration: 0.25), value: store.taste.input)
                }
            }
        case .steam: steam
        case .runtime: runtime
        case .reports:
            ScrollView {
                Question(title: ReportFact.title, text: ReportFact.sentry, linked: true) {
                    VStack(alignment: .leading, spacing: 22) {
                        ReportPage(chosen: $reports, answer: answer)
                    }
                    .frame(maxWidth: 560)
                }
                .padding(.horizontal, 14).padding(.bottom, 24)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).fadesAtEnds(24).padding(.horizontal, -14)
            .onChange(of: reports) { answeredReports = true }
        case .picks: picks
        }
    }

    private func single<O: Identifiable & Equatable>(_ title: String, _ options: [O], _ name: @escaping (O) -> String, _ detail: @escaping (O) -> String,
                                                     _ value: Binding<O>) -> some View {
        let here = step
        return Question(title: title) {
            Choices(options: options, arrangement: .list, single: true, takesFocus: true, title: name, detail: detail) { value.wrappedValue == $0 } pick: { v, chosen in
                value.wrappedValue = v
                if chosen { goOn(from: here) }
            }
            .padding(.leading, -18)
        }
    }

    private var letter: some View {
        ScrollView {
            Question(title: Letter.title) { Letter() }.padding(.horizontal, 14).padding(.bottom, 24)
        }
        .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).fadesAtEnds(24).padding(.horizontal, -14)
    }

    /// What is new since the version read about last. Asked for by hand: the newest.
    private var news: some View {
        let new = Changelog.fresh ?? Array(Changelog.shared.versions.prefix(1))
        return Question(title: L("Neu in Medium \(new.first?.version ?? "")")) {
            ScrollView { ChangelogList(versions: new, names: new.count > 1).padding(.vertical, 10) }.scrollIndicators(.never).fadesAtEnds(24)
        }
    }

    private var hello: some View {
        @Bindable var store = store
        return VStack(alignment: .leading, spacing: 0) {
            // The name is the word the opening brings.
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("Willkommen bei").opacity(greeted > 0 ? 1 : 0)
                Text(verbatim: " ")
                Text(verbatim: "Medium")
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if slide == 0 { hand.spot = $0 } }
                    .opacity(hand.landed > 0 || greeted > 0 ? 1 : 0)
            }
            .font(.ui(46, .bold)).fixedSize()
            .accessibilityElement(children: .ignore).accessibilityLabel("Willkommen bei Medium").accessibilityAddTraits(.isHeader)
            .modifier(PagePart(0))
            Text("Alle deine Spiele an einem Ort.\nEin paar kurze Fragen, dann findet Medium neue, die zu dir passen.").font(.ui(17)).lineSpacing(4).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                .modifier(Greeted(greeted > 1)).modifier(PagePart(1))
            VStack(alignment: .leading, spacing: 10) {
                Text("Wie heißt du?").font(.ui(20, .bold)).padding(.top, 20)
                TextField("Wie heißt du?", text: $store.taste.name, prompt: Text("Dein Name"))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .font(.ui(20))
                    .focused($typing)
                    .frame(height: 40)
                Rectangle().fill(.white.opacity(typing ? 0.5 : 0.1)).frame(height: 1)
                Text("Du kannst das Feld auch leer lassen. Dein Name bleibt auf diesem Mac.").font(.ui(12)).foregroundStyle(QuietStyle())
            }
            .frame(maxWidth: 420, alignment: .leading)
            .padding(.top, 24)
            .modifier(Greeted(greeted > 2)).modifier(PagePart(2))
            Text("Medium ist noch eine Beta. Wenn etwas nicht klappt, sag es mir über die Flagge oben rechts.")
                .font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 460, alignment: .leading).padding(.top, 34)
                .modifier(Greeted(greeted > 2)).modifier(PagePart(2))
        }
        .onAppear { if greeted > 3 { typing = true } }
    }

    private var steam: some View {
        Question(title: L("Mit Steam verbinden"), text: L("Ohne Passwort: Die Anmeldung bestätigst du in der Steam-App.")) {
            if signedIn {
                Label(UserDefaults.standard.string(forKey: "steamAccount").map { L("Angemeldet als \($0)") } ?? L("Angemeldet"), icon: "checkmark")
                    .font(.ui(15, .semibold))
            } else {
                SteamSignInView(beside: true) {
                    signedIn = true
                    Task { await store.refreshSteam() }
                    go(1)
                }
            }
        }
    }

    // MARK: Runtime

    private var needsInstall: Bool { !store.nativeReady && !store.rosetta.isReady && !store.rosetta.isBusy }

    private var runtime: some View {
        Question(title: L("Windows-Unterstützung installieren"), text: L("Alles, was Windows-Spiele auf deinem Mac brauchen, in einem Paket.")) {
            VStack(alignment: .leading, spacing: 24) {
                SettingsCard {
                    ForEach(runtimeParts, id: \.title) { c in
                        HStack {
                            Text(c.title).font(.ui(15, .semibold))
                            Spacer()
                            Text(c.role).font(.ui(14)).foregroundStyle(QuietStyle())
                        }
                        .frame(height: SettingsStyle.height)
                        .accessibilityElement(children: .combine)
                    }
                }
                if store.nativeReady || store.runtimeInstall != .idle { RuntimePackageStatus() } else { rosettaStatus }
                if store.runtimeInstall.isBusy || store.rosetta.isBusy {
                    Text("Du kannst schon weitermachen. Der Download läuft im Hintergrund weiter.")
                        .font(.ui(12)).foregroundStyle(QuietStyle())
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
        }
    }

    @ViewBuilder private var rosettaStatus: some View {
        switch store.rosetta.phase {
        case .installing(let step):
            VStack(alignment: .leading, spacing: 10) {
                ProgressBar(fraction: store.rosetta.progress)
                HStack {
                    Text(step).font(.ui(14)).foregroundStyle(QuietStyle())
                    Spacer()
                    Button("Abbrechen") { store.rosetta.cancel() }.buttonStyle(QuietButtonStyle())
                }
            }
        case .failed(let msg):
            VStack(alignment: .leading, spacing: 14) {
                Label(msg, icon: "exclamationmark.triangle").font(.ui(14)).foregroundStyle(.white)
                installButton
            }
        case .idle:
            if store.rosetta.isReady {
                Label("Alles installiert.", icon: "checkmark").font(.ui(15, .semibold))
            } else {
                installButton
            }
        }
    }

    private var installButton: some View {
        RosettaInstallButton().buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(settled ? .defaultAction : nil)
    }

    /// The pieces a Windows game runs on here.
    private var runtimeParts: [(title: String, role: String)] {
        [("Rosetta 2", L("Übersetzt x86-Programme (von Apple)")),
         ("Wine", L("Windows-Schnittstellen")),
         ("DXMT", L("Direct3D 10 und 11 → Metal"))]
    }

    // MARK: The result

    private var picks: some View {
        let found = Array(store.picks.prefix(12))
        return Question(title: !found.isEmpty ? L("Das passt zu dir") : searching ? L("Medium sucht Spiele für dich") : L("Alles bereit"),
                        text: !found.isEmpty ? L("Du findest sie auch auf der Startseite. Deine Antworten änderst du in den Einstellungen.")
                            : searching ? "" : L("Deine Antworten änderst du jederzeit in den Einstellungen.")) {
            VStack(alignment: .leading, spacing: 16) {
                if found.isEmpty, searching {
                    ProgressView().controlSize(.small)
                } else if !found.isEmpty {
                    CoverChoices(entries: found, takesFocus: true, dealt: true) { _ in false } pick: { e in if meant { finish(); nav.open(e) } }
                        .fadesAtEnds(24)
                }
                if !store.canRunWindows, !store.runtimeInstall.isBusy, !store.rosetta.isBusy {
                    Text("Ohne Windows-Unterstützung starten noch keine Spiele. Du findest sie jederzeit in den Einstellungen.")
                        .font(.ui(14)).foregroundStyle(QuietStyle())
                }
            }
        }
        .task {
            searching = true
            await store.refreshPicks()
            searching = false
        }
    }
}

/// A page of the welcome: the question large, its answers below.
private struct Question<Answers: View>: View {
    var title: String
    var text = ""
    /// Sentry and Medium above the title.
    var linked = false
    @ViewBuilder var answers: Answers

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                if linked { LinkPicture(size: 60) }
                Text(title).font(.ui(38, .bold)).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            }
            .modifier(PagePart(0))
            if !text.isEmpty { Text(text).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true).padding(.top, 6).modifier(PagePart(1)) }
            answers.padding(.top, 24).modifier(PagePart(2))
        }
    }
}

extension EnvironmentValues { @Entry fileprivate var pageSlide: CGFloat = 0 }

/// One part of a page: they leave and come one after another, to and from the side the page goes.
private struct PagePart: ViewModifier {
    var place: Int
    @Environment(\.pageSlide) private var slide
    @Environment(\.lessMotion) private var reduceMotion
    init(_ place: Int) { self.place = place }

    func body(content: Content) -> some View {
        content
            .offset(x: reduceMotion ? 0 : slide * 48)
            .opacity(slide == 0 ? 1 : 0)
            .animation(.smooth(duration: slide == 0 ? 0.38 : 0.14).delay(reduceMotion ? 0 : 0.04 * Double(place)), value: slide)
    }
}

/// A part of the first page that is not there yet stands a little lower.
private struct Greeted: ViewModifier {
    var here: Bool
    @Environment(\.lessMotion) private var reduceMotion
    init(_ here: Bool) { self.here = here }
    func body(content: Content) -> some View { content.opacity(here ? 1 : 0).offset(y: here || reduceMotion ? 0 : 14) }
}

/// Nobody passes over the whole introduction by accident.
private struct SkipSheet: View {
    @Environment(\.dismiss) private var dismiss
    var skip: () -> Void

    var body: some View {
        SheetFrame(L("Einführung überspringen?"), width: 460) {
            Text("Du kannst sie dir in den Einstellungen jederzeit noch einmal ansehen.").foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
        } footer: {
            Button("Überspringen") { if !NextGuard.press.held { dismiss(); skip() } }.buttonStyle(SoftButtonStyle())
            Button("Weitermachen") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
        }
    }
}

/// The covers of the games that are there already, passing slowly behind the first page. The window server moves them.
private struct PassingCovers: NSViewRepresentable {
    var entries: [CatalogEntry]
    var moving: Bool
    func makeNSView(context: Context) -> BeltView { BeltView() }
    func updateNSView(_ v: BeltView, context: Context) { v.show(entries); setRunning(v.belt, moving) }

    final class BeltView: NSView {
        let belt = CALayer()
        private let row = CALayer(), shade = CAGradientLayer()
        private var pictures: [CGImage] = [], shown: [String] = []
        private var load: Task<Void, Never>?
        private var laid = CGSize.zero, count = 0

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            belt.addSublayer(row)
            layer?.addSublayer(belt)
            layer?.opacity = 0.3
            // The words stand on the left.
            shade.colors = [0, 0.25, 1].map { NSColor.black.withAlphaComponent($0).cgColor }
            shade.locations = [0.1, 0.45, 0.85]
            shade.startPoint = CGPoint(x: 0, y: 0.5); shade.endPoint = CGPoint(x: 1, y: 0.5)
            layer?.mask = shade
            setRunning(belt, false)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { load?.cancel() } }

        func show(_ entries: [CatalogEntry]) {
            guard entries.map(\.id) != shown else { return }
            shown = entries.map(\.id)
            load?.cancel()
            load = Task { [weak self] in
                var found: [CGImage] = []
                for e in entries {
                    let art = await SteamArt.assets(e.art)
                    guard let i = await ArtworkCache.shared.first(of: art.portrait, .poster)?.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                    if Task.isCancelled { return }
                    found.append(i)
                }
                guard let self, !Task.isCancelled, !found.isEmpty else { return }
                self.pictures = found
                self.lay()
            }
        }

        override func layout() { super.layout(); if bounds.size != laid || count != pictures.count { lay() } }

        private func lay() {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            shade.frame = bounds
            guard !pictures.isEmpty, bounds.width > 0 else { return }
            laid = bounds.size; count = pictures.count
            let h = bounds.height * 0.5, w = h * 2 / 3, n = CGFloat(pictures.count)
            // Few games stand further apart: none shows twice at a time.
            let step = max(w * 1.16, (bounds.width + w) / n), length = step * n
            belt.frame = bounds
            row.removeAllAnimations()
            row.sublayers = (0..<2).flatMap { turn in
                pictures.enumerated().map { i, p in
                    let l = CALayer()
                    l.frame = CGRect(x: length * CGFloat(turn) + step * CGFloat(i), y: bounds.height - max(bounds.height * 0.6, 400) - h, width: w, height: h)   // below the words, cut off by the window
                    l.contents = SharedPixels.contents(p); l.contentsGravity = .resizeAspectFill
                    l.masksToBounds = true; l.cornerRadius = 14; l.cornerCurve = .continuous
                    return l
                }
            }
            let way = CABasicAnimation(keyPath: "transform.translation.x")
            way.fromValue = 0; way.toValue = -length
            way.duration = length / 16; way.repeatCount = .infinity; way.isRemovedOnCompletion = false
            way.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            row.add(way, forKey: "pass")
        }
    }
}
