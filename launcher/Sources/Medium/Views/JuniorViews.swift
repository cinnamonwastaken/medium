import SwiftUI

/// The outline of an age: a flower for the youngest, a burst for adults. One line around a middle, so that any outline can turn into any other.
struct Seal: Shape {
    private var radii: Radii
    var animatableData: Radii { get { radii } set { radii = newValue } }

    init(_ group: AgeGroup) { radii = Radii(values: (0..<Self.steps).map { Self.radius(group, 2 * .pi * Double($0) / Double(Self.steps)) }) }

    private static let steps = 180

    /// Distance from the middle in this direction, 0 is up, 1 is the full size.
    private static func radius(_ g: AgeGroup, _ a: Double) -> Double {
        /// A polygon with `n` corners, rounded by the circle around it.
        func polygon(_ n: Double, size: Double, turn: Double = 0) -> Double {
            let part = 2 * .pi / n, x = (a + turn).truncatingRemainder(dividingBy: part)
            let edge = cos(.pi / n) / cos(x - part / 2)
            return pow(pow(edge * size, -14) + 1, -1.0 / 14)   // the smaller of polygon and circle, with a soft change between them
        }
        return switch g {
        case .small: 0.9 + 0.1 * cos(a * 5)
        case .early: 0.955 + 0.045 * cos(a * 9)
        case .middle: polygon(6, size: 1.08)
        case .teen: polygon(4, size: 1.24, turn: .pi / 4)
        case .young: polygon(5, size: 1.15)
        case .adult: 0.95 + 0.05 * cos(a * 14)
        }
    }

    func path(in r: CGRect) -> Path {
        let full = min(r.width, r.height) / 2, n = radii.values.count
        return Path { p in
            for (i, d) in radii.values.enumerated() {
                let a = Double(i) / Double(n) * 2 * .pi
                let q = CGPoint(x: r.midX + sin(a) * d * full, y: r.midY - cos(a) * d * full)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
        }
    }

    struct Radii: VectorArithmetic {
        var values: [Double]
        static var zero: Radii { Radii(values: []) }
        private static func both(_ a: Radii, _ b: Radii, _ f: (Double, Double) -> Double) -> Radii {
            let n = max(a.values.count, b.values.count)
            return Radii(values: (0..<n).map { f($0 < a.values.count ? a.values[$0] : 0, $0 < b.values.count ? b.values[$0] : 0) })
        }
        static func + (a: Radii, b: Radii) -> Radii { both(a, b, +) }
        static func - (a: Radii, b: Radii) -> Radii { both(a, b, -) }
        mutating func scale(by k: Double) { for i in values.indices { values[i] *= k } }
        var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
    }
}

/// The steps of the seal, cut where the rating boards cut. Each has its own shape and colour.
enum AgeGroup: Int, CaseIterable {
    case small = 3, early = 6, middle = 10, teen = 12, young = 16, adult = 18

    init(_ age: Int) { self = Self.allCases.last { $0.rawValue <= age } ?? .small }

    fileprivate var parts: (Double, Double, Double) {
        switch self {
        case .small: (0.55, 0.88, 0.72)
        case .early: (0.56, 0.8, 0.98)
        case .middle: (0.98, 0.86, 0.5)
        case .teen: (0.99, 0.73, 0.45)
        case .young: (0.8, 0.7, 0.98)
        case .adult: (0.98, 0.53, 0.54)
        }
    }
}

/// The age from which a game is fit, as a seal in the shape and colour of its group.
/// Medium's own sign: the boards' logos are protected.
struct AgeBadge: View {
    var age: Int?
    var size: CGFloat = 96
    /// On Home: the number turns over like the letters of the name, the old one first.
    var way: FlowWay?
    @Environment(\.lessMotion) private var reduceMotion
    @State private var here = false

    private var group: AgeGroup? { age.map { AgeGroup($0) } }

    var body: some View {
        let c = group?.parts ?? (0.76, 0.75, 0.8)
        ZStack {
            Seal(group ?? .early)
                .fill(Color(red: c.0, green: c.1, blue: c.2).gradient)
                .rotationEffect(.degrees(here ? 0 : -60))
            let number = Text(age.map { "\($0)" } ?? "?")
                .font(.ui(size * 0.44, .heavy, fixed: true)).monospacedDigit()
                .foregroundStyle(Color(red: c.0 * 0.17, green: c.1 * 0.15, blue: c.2 * 0.2))   // the same colour, nearly black
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: size * 0.76)
            if let way, !reduceMotion {
                number.id(age).transition(NumberTurn.transition(way))
            } else {
                number.contentTransition(.numericText(value: Double(age ?? 0)))
            }
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.25), value: age)
        .onAppear { if reduceMotion || size < 60 { here = true } else { withAnimation(.smooth(duration: 0.9)) { here = true } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(age.map { L("Ab \($0) Jahren") } ?? L("Ohne Altersangabe"))
    }
}

/// Turns away around its upright axis; the next one turns in when it is gone, so two numbers never lie on each other.
private struct NumberTurn: ViewModifier {
    var away: Double
    var side: Double
    var way: FlowWay

    static func transition(_ way: FlowWay) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: Self(away: 1, side: 1, way: way), identity: Self(away: 0, side: 1, way: way)).animation(.easeOut(duration: 0.26).delay(0.11)),
                    removal: .modifier(active: Self(away: 1, side: -1, way: way), identity: Self(away: 0, side: -1, way: way)).animation(.easeIn(duration: 0.11)))
    }
    func body(content: Content) -> some View {
        content.scaleEffect(x: 1 - 0.93 * away).offset(x: (way.forward ? 5 : -5) * side * away).opacity(1 - away)
    }
}

extension Family.Lock {
    var title: String {
        switch self {
        case .age(let a): L("Ab \(a) Jahren")
        case .unrated: L("Ohne Altersangabe")
        case .blocked: L("Von deinen Eltern gesperrt")
        case .time: L("Die Spielzeit für heute ist um")
        case .bedtime: L("Jetzt ist Schlafenszeit")
        case .parents: L("Das dürfen nur deine Eltern")
        }
    }
}

/// The categories of the child's age, above the covers. The chosen one stands on a white pill that slides over.
struct JuniorTopicBar: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.lessMotion) private var reduceMotion
    @Namespace private var pill
    @State private var rival = false
    @State private var width: CGFloat = 0

    var body: some View {
        let topics = store.juniorTopics
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    word(nil, L("Alles"), "gamecontroller")
                    ForEach(topics) { t in word(t, t.title, t.symbol) }
                }
                .padding(.horizontal, HomeLayout.margin)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: width)   // in the middle while all of them fit
            }
            .scrollIndicators(.never)
            .mask { HStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 36); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 36) } }
            .onChange(of: store.juniorTopic) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { proxy.scrollTo(store.juniorTopic?.rawValue ?? "", anchor: .center) } }
        }
        .frame(height: 38)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .opacity(topics.isEmpty ? 0 : 1).disabled(topics.isEmpty).accessibilityHidden(topics.isEmpty)
        .animation(.smooth(duration: 0.3), value: topics)
    }

    private func word(_ t: JuniorTopic?, _ title: String, _ symbol: String) -> some View {
        let on = store.juniorTopic == t
        return Button { choose(t) } label: {
            HStack(spacing: 7) { Icon(symbol).font(.system(size: 14, weight: .medium)); Text(title).font(.ui(14, .semibold)).lineLimit(1) }
                .foregroundStyle(on ? rival ? .white : .black : .white.opacity(0.8))
                .padding(.horizontal, 13).frame(height: 34).contentShape(Capsule())
                .background { if on { Capsule().fill(.white.opacity(rival ? 0.3 : 1)).matchedGeometryEffect(id: "pill", in: pill) } }
                .keyChoice(isSet: on, rival: on ? $rival : nil) { choose(t) }
        }
        .buttonStyle(.plain).id(t?.rawValue ?? "").accessibilityAddTraits(on ? .isSelected : [])
    }

    private func choose(_ t: JuniorTopic?) {
        guard store.juniorTopic != t else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.18)) { store.juniorTopic = t }
    }
}

/// Right beside Play. With Medium Mini the age, large, and a click tells how and why; without it the achievements.
struct BesidePlay: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    @State private var opened = false
    @State private var list: [SteamAchievement] = []

    var body: some View {
        if store.family.isOn {
            let age = store.rating(entry)?.age
            Button { Haptics.tick(); opened = true } label: {
                HStack(spacing: 14) {
                    AgeBadge(age: age, size: 72).id(age)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ageTitle(age)).font(.ui(19, .bold))
                        HStack(spacing: 5) { Text("Warum dieses Alter?"); Icon("chevron.right").font(.system(size: 10)) }.font(.ui(13.5, .semibold)).opacity(0.8)
                    }
                    .lineLimit(1).fixedSize()
                }
                .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 4)
                .modifier(SoftHover(corner: 22)).keyStop(corner: 22, look: .soft)
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            .task(id: entry.playKey) { if let id = entry.appID { store.family.need([id]) } }
            .sheet(isPresented: $opened) { AgeWhySheet(entry: entry) }
        } else if let id = entry.appID {
            let done = list.count { $0.isUnlocked }
            ZStack {   // a Group without content would never start its task
                if !list.isEmpty {
                    Button(done > 0 ? L("\(done) von \(list.count)") : L("Erfolge"), icon: "trophy") { opened = true }
                        .buttonStyle(SoftButtonStyle()).help("Erfolge").transition(.opacity)
                }
            }
            .sheet(isPresented: $opened) { AchievementsSheet(list: list, appID: id) }
            .task(id: id) {
                list = []
                let found = await store.achievementList(for: id) ?? []
                if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { list = found } }
            }
        }
    }
}

private func ageTitle(_ age: Int?) -> String { age.map { $0 == 0 ? L("Für jedes Alter") : L("Ab \($0) Jahren") } ?? L("Ohne Altersangabe") }

/// A little light under the pointer.
private struct SoftHover: ViewModifier {
    var corner: CGFloat
    @State private var on = false
    func body(content: Content) -> some View {
        content.background(.white.opacity(on ? 0.08 : 0), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .onPointer { on = $0 }.animation(.smooth(duration: 0.15), value: on)
    }
}

/// How a game got its age, and why.
/// How and why a game got its age.
struct AgeWhySheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var entry: CatalogEntry

    var body: some View {
        let r = store.rating(entry) ?? AgeRating(), why = r.why
        SheetFrame(ageTitle(r.age), subtitle: entry.name, width: 560) {
            HStack(alignment: .center, spacing: 24) {
                AgeBadge(age: r.age, size: 120)
                part(L("Wie es eingestuft wurde"), entry.appID != nil && store.rating(entry) == nil ? L("Steam hat noch nicht geantwortet. Schau später noch einmal.") : r.how)
            }
            VStack(alignment: .leading, spacing: 16) {
                Text("Warum dieses Alter?").font(.ui(17, .bold)).accessibilityAddTraits(.isHeader)
                if why.isEmpty {
                    Text(r.age == 0 ? L("Es kommt nichts vor, was für jüngere Kinder ein Problem wäre.") : L("Steam gibt für dieses Spiel keine Gründe weiter.")).font(.ui(15)).foregroundStyle(QuietStyle())
                }
                ForEach(why) { w in
                    HStack(alignment: .top, spacing: 16) {
                        Icon(w.symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(.white).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.title).font(.ui(16, .semibold))
                            Text(w.text).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                if store.family.isOn { part(L("Was das für dich heißt"), forYou) }
                if let subject = store.topics(entry.appID).first(where: \.isSubject) { Label(L("Vermutlich gut für: \(subject.title)"), icon: subject.symbol).font(.ui(15, .semibold)) }
                if let g = store.family.rules.grants[entry.playKey], g.until > .now {
                    Label(g.until == .distantFuture ? L("Deine Eltern haben es erlaubt") : L("Erlaubt bis \(g.until.formatted(date: Calendar.current.isDateInToday(g.until) ? .omitted : .abbreviated, time: .shortened))"), icon: "lock.open")
                        .font(.ui(15, .semibold))
                }
            }
        } footer: {
            Button("Verstanden") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
        }
    }

    private var forYou: String {
        switch store.lock(entry) {
        case nil: L("Du kannst es spielen.")
        case .blocked: L("Deine Eltern haben es gesperrt. Du kannst sie fragen.")
        case .age, .unrated: L("Es ist noch gesperrt. Mit ihrer PIN können deine Eltern es freigeben.")
        case .time, .bedtime: L("Für heute ist Schluss.")
        case .parents: L("Das dürfen nur deine Eltern")
        }
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.ui(17, .bold)).accessibilityAddTraits(.isHeader)
            Text(text).font(.ui(15)).foregroundStyle(QuietStyle()).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// In place of Play, Install and Buy while a game is locked.
struct AskParentsButton: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    var lock: Family.Lock

    var body: some View {
        Button("Eltern fragen", icon: "lock.fill") {
            Haptics.thump()
            store.family.question = .init(entry: entry, lock: lock) {}
        }
        .buttonStyle(PrimaryCapsuleButtonStyle())
        .help(lock.title)
    }
}

extension View {
    /// A locked game stays visible, darker and with a lock on it. Its age stands on its page.
    func juniorLock(_ e: CatalogEntry) -> some View { modifier(JuniorLock(entry: e)) }
}

private struct JuniorLock: ViewModifier {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry

    func body(content: Content) -> some View {
        if store.family.isOn {
            let lock = store.lock(entry)
            content
                .overlay {
                    if lock != nil {
                        ZStack {
                            Color.black.opacity(0.62)
                            Icon("lock.fill").font(.system(size: 28)).foregroundStyle(.white)
                        }
                    }
                }
                .onAppear { if let id = entry.appID { store.family.need([id]) } }
        } else {
            content
        }
    }
}

// MARK: - PIN

/// Four dots and ten keys, for the keyboard, the mouse and a controller.
struct PinPad: View {
    var title: String
    var note = ""
    /// Returns false when the PIN was wrong: the dots shake and empty.
    var enter: (String) async -> Bool
    @State private var pin = ""
    @State private var checking = false
    @State private var shakes: CGFloat = 0
    @FocusState private var focused: Bool
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text(title).font(.ui(20, .bold)).multilineTextAlignment(.center)
                Text(note.isEmpty ? " " : note).font(.ui(14)).foregroundStyle(QuietStyle()).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 18) {
                ForEach(0..<4, id: \.self) { i in
                    Circle().fill(.white.opacity(i < pin.count ? 1 : 0.18)).frame(width: 15, height: 15).scaleEffect(i < pin.count ? 1.1 : 1)
                }
            }
            .modifier(Shake(times: shakes))
            .animation(.smooth(duration: 0.12), value: pin)
            .accessibilityElement().accessibilityLabel(L("\(pin.count) von 4 Ziffern"))
            Grid(horizontalSpacing: 14, verticalSpacing: 10) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "⌫"]], id: \.self) { row in
                    GridRow { ForEach(row, id: \.self) { key($0) } }
                }
            }
            .opacity(checking ? 0.5 : 1)
        }
        .frame(maxWidth: .infinity)
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onKeyPress(characters: .decimalDigits) { type(String($0.characters.prefix(1))); return .handled }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in type("⌫"); return .handled }
    }

    @ViewBuilder private func key(_ k: String) -> some View {
        if k.isEmpty { Color.clear.frame(width: 62, height: 46) } else {
            Button { type(k) } label: {
                Group { if k == "⌫" { Icon("chevron.left").font(.system(size: 16, weight: .semibold)) } else { Text(k).font(.ui(21, .semibold)) } }
                    .frame(width: 62, height: 46)
                    .background(.white.opacity(k == "⌫" ? 0 : 0.08), in: Capsule())
                    .contentShape(Capsule())
                    .keyStop(corner: 23)
            }
            .buttonStyle(.plain).focusable(false)
            .accessibilityLabel(k == "⌫" ? L("Löschen") : k)
        }
    }

    private func type(_ k: String) {
        guard !checking else { return }
        Haptics.tick()
        if k == "⌫" { pin = String(pin.dropLast()); return }
        pin += k
        guard pin.count == 4 else { return }
        checking = true
        Task {
            let right = await enter(pin)
            checking = false
            pin = ""
            if !right { Haptics.thump(); if !reduceMotion { withAnimation(.linear(duration: 0.35)) { shakes += 1 } } }
        }
    }
}

private struct Shake: GeometryEffect {
    var times: CGFloat
    var animatableData: CGFloat { get { times } set { times = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: 9 * sin(times * .pi * 6), y: 0)) }
}

/// Asks for the PIN before something for parents; a forgotten one can be set anew with the Mac's password.
struct ParentGate: View {
    @Environment(LibraryStore.self) private var store
    var title = L("PIN der Eltern")
    var passed: () -> Void
    @State private var renewing = false
    @State private var wrong = false

    var body: some View {
        let family = store.family
        VStack(spacing: 14) {
            if renewing {
                NewPin { renewing = false; passed() }
            } else if family.isDamaged || family.rules.hash.isEmpty {
                Text("Die Regeln für Medium Mini fehlen. Medium bleibt gesperrt, bis du eine neue PIN festlegst.").font(.ui(14)).foregroundStyle(QuietStyle()).multilineTextAlignment(.center)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    let wait = Int(family.rules.waitUntil.timeIntervalSince(t.date).rounded(.up))
                    PinPad(title: title, note: wait == 1 ? L("Zu viele Versuche. Noch 1 Sekunde.") : wait > 0 ? L("Zu viele Versuche. Noch \(wait) Sekunden.") : wrong ? L("Das war nicht richtig.") : "") { pin in
                        let right = await family.check(pin)
                        wrong = !right
                        if right { passed() }
                        return right
                    }
                    .disabled(wait > 0)
                }
            }
            if !renewing {
                Button("PIN vergessen?") { Task { if await family.confirmWithMac() { renewing = true } } }
                    .buttonStyle(QuietButtonStyle()).help("Mit dem Passwort dieses Macs eine neue PIN festlegen")
            }
        }
        .frame(maxWidth: 380).frame(maxWidth: .infinity)
    }
}

/// A new PIN, typed twice.
struct NewPin: View {
    @Environment(LibraryStore.self) private var store
    var done: () -> Void
    @State private var first: String?
    @State private var note = ""

    var body: some View {
        PinPad(title: first == nil ? L("Wähle eine PIN") : L("Noch einmal, zur Sicherheit"), note: note.isEmpty ? L("Vier Ziffern, die dein Kind nicht errät.") : note) { pin in
            guard let f = first else { first = pin; note = ""; return true }
            guard f == pin else { first = nil; note = L("Die beiden waren verschieden. Fang noch einmal an."); return false }
            await store.family.setPIN(pin)
            done()
            return true
        }
        .id(first == nil)
    }
}

// MARK: - Asking

/// A child wants a locked game or more time: ask for later, or a parent types the PIN and decides.
struct JuniorQuestionSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var question: Family.Question
    private enum Step { case child, pin, parent }
    @State private var step = Step.child
    @State private var noted = false

    private var entry: CatalogEntry { question.entry }

    var body: some View {
        SheetFrame(question.lock.isAboutTime ? question.lock.title : entry.name, subtitle: question.lock.isAboutTime ? nil : question.lock.title, width: 480) {
            ZStack {
                switch step {
                case .child: child
                case .pin: ParentGate {
                    guard question.lock == .parents else { withAnimation(.smooth(duration: 0.25)) { step = .parent }; return }
                    let then = question.then   // the PIN is the whole answer
                    dismiss()
                    Task { try? await Task.sleep(for: .milliseconds(350)); then() }   // dialogs wait until this one is gone
                }
                case .parent: parent
                }
            }
            .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        }
    }

    private var child: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 22) {
                if question.lock.isAboutTime {
                    Icon(question.lock == .bedtime ? "moon" : "clock").font(.system(size: 44)).foregroundStyle(.white).frame(width: 84)
                    Text(question.lock == .bedtime ? L("Morgen geht es weiter. Oder du fragst deine Eltern.") : L("Du hast heute schon \(playtimeText(store.playLog.minutes(on: .now))) gespielt. Mehr Zeit gibt es bei deinen Eltern."))
                        .font(.ui(15)).fixedSize(horizontal: false, vertical: true)
                } else if question.lock == .parents {
                    Icon("lock").font(.system(size: 44)).foregroundStyle(.white).frame(width: 84)
                    Text("Hol kurz jemanden, der die PIN kennt.").font(.ui(15)).fixedSize(horizontal: false, vertical: true)
                } else {
                    AgeBadge(age: store.rating(entry)?.age, size: 92)
                    Text("Dieses Spiel müssen deine Eltern erst erlauben.").font(.ui(15)).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button("Meine Eltern sind da", icon: "key") { withAnimation(.smooth(duration: 0.25)) { step = .pin } }.buttonStyle(PrimaryCapsuleButtonStyle())
                    if question.lock != .parents {
                        let time = question.lock.isAboutTime
                        let asked = noted || store.family.rules.asks.contains { $0.key == (time ? Family.timeKey : entry.playKey) }
                        Button(asked ? L("Steht auf der Liste") : L("Später fragen"), icon: asked ? "checkmark" : "clock") {
                            Haptics.tick(); if time { store.family.askForTime() } else { store.family.ask(for: entry) }; noted = true
                        }
                        .buttonStyle(SoftButtonStyle()).disabled(asked)
                    }
                }
                if noted { Text("Deine Eltern sehen den Wunsch in den Einstellungen unter Medium Mini.").font(.ui(13)).foregroundStyle(QuietStyle()) }
            }
        }
    }

    @ViewBuilder private var parent: some View {
        if question.lock.isAboutTime {
            answers(L("Wie viel länger?"), [(L("15 Minuten"), 15), (L("30 Minuten"), 30), (L("1 Stunde"), 60), (L("Heute ohne Ende"), 0)]) { store.family.addTime($0 == 0 ? nil : $0) }
        } else {
            answers(L("Wie lange darf \(entry.name) gespielt werden?"), Family.Span.allCases.map { ($0.title, $0) }) { store.family.allow(entry, $0) }
        }
    }

    private func answers<V>(_ title: String, _ list: [(String, V)], _ pick: @escaping (V) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.ui(17, .bold)).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            ForEach(Array(list.enumerated()), id: \.offset) { i, item in
                if i > 0 { SheetLine() }
                Button {
                    Haptics.thump()
                    pick(item.1)
                    let then = question.then
                    dismiss()
                    store.refreshJunior()
                    then()
                } label: {
                    HStack { Text(item.0).font(.ui(16, .semibold)); Spacer(); Icon("chevron.right").font(.system(size: 11)).foregroundStyle(QuietStyle()) }
                        .padding(.vertical, 9).padding(.horizontal, 12).contentShape(Rectangle()).keyStop(corner: 10).padding(.horizontal, -12)
                }
                .buttonStyle(.plain)
            }
            SheetLine()
            Button { dismiss() } label: {
                Text("Heute nicht").font(.ui(16, .semibold)).foregroundStyle(QuietStyle()).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 9).padding(.horizontal, 12).contentShape(Rectangle()).keyStop(corner: 10).padding(.horizontal, -12)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Setup

/// Handing over to a parent: age, PIN, play time. Used by the welcome and by Settings.
struct JuniorSetupSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var done: () -> Void = {}
    private enum Step: Int { case hand, age, pin, time }
    @State private var step = Step.hand
    @State private var draft = Family.Rules()

    var body: some View {
        SheetFrame(title, subtitle: text, width: 560) {
            ZStack(alignment: .topLeading) {
                switch step {
                case .hand: hand
                case .age: age
                case .pin: NewPin { go(.time) }
                case .time: TimeRules(rules: $draft)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 320, alignment: .topLeading)
            .transition(.opacity)
        } footer: {
            if step == .age || step == .pin { Button("Zurück") { go(step == .pin ? .age : .hand) }.buttonStyle(SoftButtonStyle()) }
            switch step {
            case .hand: Button("Ich bin ein Elternteil") { go(.age) }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            case .age: Button("Weiter") { go(.pin) }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            case .pin: EmptyView()
            case .time: Button("Medium Mini einschalten") { finish() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .environment(\.sheetBack, step == .age || step == .pin ? { go(step == .pin ? .age : .hand) } : nil)
    }

    private var title: String {
        switch step { case .hand: L("Jetzt sind die Eltern dran"); case .age: L("Wie alt ist dein Kind?"); case .pin: L("Die PIN der Eltern"); case .time: L("Wie viel Spielzeit?") }
    }
    private var text: String {
        switch step {
        case .hand: L("Gib den Mac kurz an deine Mutter, deinen Vater oder wen auch immer du fragen musst.")
        case .age: L("Spiele über diesem Alter bleiben sichtbar, aber gesperrt.")
        case .pin: L("Damit erlaubst du Spiele, gibst mehr Zeit und änderst diese Regeln.")
        case .time: L("Alles lässt sich später in den Einstellungen unter Medium Mini ändern.")
        }
    }

    private var hand: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach([("lock.fill", L("Passende Spiele"), L("Jedes Spiel zeigt groß, ab welchem Alter es ist. Was darüber liegt, gibst du mit deiner PIN frei: für Stunden, einen Tag oder immer.")),
                     ("clock", L("Spielzeiten"), L("Ein Limit pro Tag, eine Schlafenszeit, und du siehst, welches Spiel wie lange lief.")),
                     ("book", L("Nach Themen sortiert"), L("Physik, Bauen, Logik, Geschichte: was ein Spiel beibringt, steht vorne.")),
                     ("info.circle", L("Was Medium Mini nicht kann"), L("Es schützt nur Medium. Browser, Steam und andere Programme bleiben offen. Dafür gibt es die Bildschirmzeit von macOS und ein eigenes Benutzerkonto für dein Kind."))], id: \.1) { symbol, title, text in
                HStack(alignment: .top, spacing: 16) {
                    Icon(symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(.white).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.ui(16, .semibold))
                        Text(text).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var age: some View {
        VStack(spacing: 26) {
            AgeBadge(age: draft.age, size: 156)
            AgeRow(age: $draft.age)
            AgeNote(age: draft.age)
        }
        .frame(maxWidth: .infinity).padding(.top, 14)
    }

    private func go(_ s: Step) { Haptics.snap(); withAnimation(.smooth(duration: 0.3)) { step = s } }

    private func finish() {
        store.family.change { r in
            r.on = true; r.age = draft.age; r.weekday = draft.weekday; r.weekend = draft.weekend
            r.bedtime = draft.bedtime; r.bedFrom = draft.bedFrom; r.bedTo = draft.bedTo; r.endsGames = draft.endsGames
        }
        Haptics.thump()
        Task { await Notices.allow() }   // warnings before the time is up
        Task { await store.loadJunior() }
        dismiss()
        done()
    }
}

/// 3 to 17 in one row. The white circle slides to the chosen age, also with the arrow keys.
struct AgeRow: View {
    @Binding var age: Int
    @Namespace private var circle
    /// The white panel lies on something else: this circle steps back.
    @State private var rival = false
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(3..<18, id: \.self) { n in
                let on = n == age
                Button { choose(n) } label: {
                    Text(verbatim: "\(n)").font(.ui(15, on ? .bold : .medium, fixed: true)).foregroundStyle(on ? rival ? .white : .black : .white.opacity(0.75)).monospacedDigit()
                        .frame(width: 31, height: 31).contentShape(Circle())
                        .background { if on { Circle().fill(.white.opacity(rival ? 0.3 : 1)).matchedGeometryEffect(id: "circle", in: circle) } }
                        .keyChoice(isSet: on, rival: on ? $rival : nil) { choose(n) }
                }
                .buttonStyle(.plain).accessibilityLabel(L("\(n) Jahre")).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func choose(_ n: Int) {
        guard n != age else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.2)) { age = n }
    }
}

/// What the chosen age means.
struct AgeNote: View {
    var age: Int
    var body: some View {
        Text("Spiele bis \(age) Jahre sind offen. Alles darüber fragt zuerst euch.").font(.ui(14)).foregroundStyle(QuietStyle())
            .contentTransition(.numericText(value: Double(age))).fixedSize(horizontal: false, vertical: true)
    }
}

struct TimeRules: View {
    @Binding var rules: Family.Rules

    var body: some View {
        SettingsCard {
            SettingsRow(title: L("Montag bis Freitag")) { limit($rules.weekday) }
            SettingsRow(title: L("Am Wochenende")) { limit($rules.weekend) }
            SettingsToggle(title: L("Schlafenszeit"), text: L("Dann startet kein Spiel mehr."), isOn: $rules.bedtime.animation(.smooth(duration: 0.25)))
            if rules.bedtime {
                SettingsRow(title: L("Uhrzeit")) { HStack(spacing: 8) { clock($rules.bedFrom); Text("bis"); clock($rules.bedTo) } }
            }
            SettingsToggle(title: L("Laufende Spiele beenden"), text: L("Nach einer Warnung. Aus: Medium erinnert nur und startet kein neues Spiel."), isOn: $rules.endsGames)
        }
    }

    private func limit(_ v: Binding<Int>) -> some View {
        MenuChoice(title: L("Spielzeit pro Tag"), selection: v,
                   choices: [(0, L("Ohne Limit"))] + [15, 30, 45, 60, 90, 120, 150, 180, 240, 300].map { ($0, playtimeWords($0)) })
    }

    private func clock(_ v: Binding<Int>) -> some View {
        MenuChoice(title: L("Uhrzeit"), selection: v, choices: stride(from: 0, to: 1440, by: 30).map { m in
            (m, Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now)?.formatted(date: .omitted, time: .shortened) ?? "")
        })
    }
}

/// "1 h 30 min": limits need the minutes that play times leave out.
func playtimeWords(_ m: Int) -> String {
    Duration.seconds(m * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}

// MARK: - Settings

struct JuniorSettings: View {
    @Environment(LibraryStore.self) private var store
    @State private var settingUp = false
    @State private var newPin = false

    var body: some View {
        if store.family.isOn { parents } else { intro }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Medium für Kinder: Spiele nach Themen sortiert, das Alter groß auf jeder Seite, Sperren mit PIN und Spielzeiten.")
                .font(.ui(15)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) { ForEach([0, 6, 10, 12, 16, 18], id: \.self) { AgeBadge(age: $0, size: 74) } }.accessibilityHidden(true)
            Button("Medium Mini einrichten") { settingUp = true }.buttonStyle(PrimaryCapsuleButtonStyle())
        }
        .sheet(isPresented: $settingUp) { JuniorSetupSheet() }
    }

    private var parents: some View {
        let family = store.family, rules = family.rules
        return VStack(alignment: .leading, spacing: 34) {
            if !rules.asks.isEmpty {
                part(L("Wünsche")) {
                    ForEach(rules.asks) { a in
                        SettingsRow(title: a.name, text: a.date.formatted(.relative(presentation: .named))) {
                            HStack(spacing: 10) {
                                if a.key != Family.timeKey { AgeBadge(age: a.appID.flatMap { family.ages[$0]?.age }, size: 34) }
                                Menu("Erlauben") {
                                    if a.key == Family.timeKey { moreTime } else {
                                    ForEach(Family.Span.allCases) { s in Button(s.title) { set { r in r.allow(a.key, a.name, s) } } }
                                    }
                                }
                                .menuStyle(.button).buttonStyle(SoftButtonStyle()).fixedSize()
                                Button("Nein") { set { $0.asks.removeAll { $0.key == a.key } } }.buttonStyle(QuietButtonStyle())
                            }
                        }
                    }
                }
            }
            part(L("Alter")) {
                HStack(spacing: 20) {
                    AgeBadge(age: rules.age, size: 84)
                    VStack(alignment: .leading, spacing: 10) {
                        AgeRow(age: Binding { rules.age } set: { n in set { $0.age = n } })
                        AgeNote(age: rules.age)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                head(L("Spielzeit"))
                TimeRules(rules: Binding { rules } set: { n in set { $0 = n } })
                if rules.weekday > 0 || rules.weekend > 0 || rules.bedtime {
                    SettingsCard {
                        SettingsRow(title: L("Heute länger spielen"), text: leftToday) { Menu("Zeit geben") { moreTime }.menuStyle(.button).buttonStyle(SoftButtonStyle()).fixedSize() }
                    }
                }
            }
            PlayedLately(title: L("Gespielt"))
            let open = rules.grants.filter { $0.value.until > .now }.sorted { $0.value.name < $1.value.name }
            if !open.isEmpty || !rules.blocked.isEmpty {
                part(L("Ausnahmen")) {
                    ForEach(open, id: \.key) { k, g in
                        SettingsRow(title: g.name, text: g.until == .distantFuture ? L("Für immer erlaubt") : L("Erlaubt bis \(g.until.formatted(date: .abbreviated, time: .shortened))")) {
                            Button("Zurücknehmen") { set { $0.grants[k] = nil } }.buttonStyle(QuietButtonStyle())
                        }
                    }
                    ForEach(rules.blocked.sorted { $0.value < $1.value }, id: \.key) { k, n in
                        SettingsRow(title: n, text: L("Von dir gesperrt")) { Button("Freigeben") { set { $0.blocked[k] = nil } }.buttonStyle(QuietButtonStyle()) }
                    }
                }
            }
            HStack(spacing: 10) {
                Button("PIN ändern", icon: "key") { newPin = true }.buttonStyle(SoftButtonStyle())
                Button("Medium Mini ausschalten") { set { $0.on = false } }.buttonStyle(SoftButtonStyle())
            }
            Text("Medium Mini schützt nur Medium. Für den ganzen Mac gibt es die Bildschirmzeit und eigene Benutzerkonten.")
                .font(.ui(13)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
        }
        .sheet(isPresented: $newPin) { SheetFrame(L("PIN ändern"), width: 440) { NewPin { newPin = false } } }
    }

    @ViewBuilder private var moreTime: some View {
        ForEach([15, 30, 60], id: \.self) { m in Button(playtimeWords(m)) { store.family.addTime(m) } }
        Button("Heute ohne Ende") { store.family.addTime(nil) }
    }
    private var leftToday: String {
        guard let l = store.family.rules.left(played: store.playLog.minutes(on: .now), now: .now) else { return L("Heute gibt es kein Ende.") }
        return l.minutes == 0 ? l.by.title : L("Noch \(playtimeWords(l.minutes)).")
    }

    private func set(_ edit: (inout Family.Rules) -> Void) {
        let before = AgeGroup(store.family.rules.age)
        store.family.change(edit); store.refreshJunior()
        if store.family.isOn, AgeGroup(store.family.rules.age) != before { Task { await store.loadJunior() } }   // other categories
    }
    private func head(_ t: String) -> some View { Text(t).font(.ui(17, .bold)).accessibilityAddTraits(.isHeader) }
    private func part<C: View>(_ title: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) { head(title); SettingsCard { rows() } }
    }
}

/// The last seven days as bars, and each game's share. Counted by Medium itself.
struct PlayedLately: View {
    @Environment(LibraryStore.self) private var store
    var title: String
    @State private var chosen: String?

    var body: some View {
        let games = store.playLog.games()
        if !games.isEmpty {
            let week = store.playLog.week(chosen), most = max(week.map(\.minutes).max() ?? 0, 30)
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(title).font(.ui(17, .bold)).accessibilityAddTraits(.isHeader)
                    Text("Letzte 7 Tage, \(playtimeWords(week.reduce(0) { $0 + $1.minutes }))").font(.ui(14)).foregroundStyle(QuietStyle())
                }
                HStack(alignment: .bottom, spacing: 12) {
                    ForEach(week, id: \.date) { d in
                        VStack(spacing: 7) {
                            Text(d.minutes > 0 ? playtimeWords(d.minutes) : " ").font(.ui(12)).foregroundStyle(QuietStyle()).lineLimit(1).minimumScaleFactor(0.7)
                            UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5)
                                .fill(.white.opacity(d.minutes == 0 ? 0.12 : Calendar.current.isDateInToday(d.date) ? 1 : 0.6))
                                .frame(height: max(CGFloat(d.minutes) / CGFloat(most) * 96, 3))
                            Text(d.date.formatted(.dateTime.weekday(.abbreviated))).font(.ui(12, .medium))
                        }
                        .frame(maxWidth: 64)
                        .help("\(d.date.formatted(date: .abbreviated, time: .omitted)): \(playtimeWords(d.minutes))")
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(height: 140, alignment: .bottom)
                .animation(.smooth(duration: 0.3), value: chosen)
                VStack(spacing: 0) {
                    ForEach(games.prefix(8), id: \.key) { g in
                        Button { Haptics.tick(); chosen = chosen == g.key ? nil : g.key } label: {
                            HStack(spacing: 14) {
                                if let e = store.entry(playKey: g.key) {
                                    PosterArt(source: e.art, name: "", size: .row).frame(width: 28, height: 42).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    Text(e.name).font(.ui(14, .semibold))
                                } else { Text("Entferntes Spiel").foregroundStyle(QuietStyle()) }
                                Spacer(minLength: 0)
                                Text(playtimeWords(g.minutes)).font(.ui(14)).monospacedDigit()
                            }
                            .lineLimit(1).opacity(chosen == nil || chosen == g.key ? 1 : 0.4)
                            .padding(.vertical, 6).padding(.horizontal, 10).contentShape(Rectangle()).keyStop(corner: 10).padding(.horizontal, -10)
                        }
                        .buttonStyle(.plain).help("Nur dieses Spiel zeigen")
                    }
                }
            }
        }
    }
}

extension LibraryStore {
    func entry(playKey k: String) -> CatalogEntry? {
        if k.hasPrefix("steam/"), let id = Int(k.dropFirst(6)) {
            return games.first { $0.steamAppID == id }.map { entry($0) } ?? steamApp(id).map { entry($0) }
        }
        return games.lazy.map { self.entry($0) }.first { $0.playKey == k }
    }
}
