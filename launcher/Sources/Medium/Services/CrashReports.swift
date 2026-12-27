import Darwin
import Foundation
// Built from source (SENTRY_BUILD_XCFRAMEWORK=1, see ci/build-app.sh) the module has another name than in Sentry's ready-made package.
#if canImport(SentrySwift)
import SentrySwift
#else
import Sentry
#endif

/// What may be sent to Sentry (stored in the EU). Each kind is off until the user says yes to it.
enum ReportKind: String, CaseIterable, Identifiable {
    /// Medium itself crashed.
    case crashes = "crashReports"
    /// Something did not work: a start, an installation, or Medium stood still.
    case problems = "reportProblems"
    /// How evenly games ran, in numbers.
    case games = "reportGames"
    /// Which game it was, for the two above.
    case names = "reportNames"
    /// A random number, so that fifty reports of one Mac can be told from one report of fifty.
    case number = "reportNumbered"

    var id: Self { self }
    var isOn: Bool { UserDefaults.standard.bool(forKey: rawValue) }
    /// Asked with the words of 1.7.0 (before them: "reportKindsAsked").
    static let asked = "reportKindsAsked2"
    /// Said yes to what reports hold since 1.7.0. A yes from before does not cover it.
    static let more = "reportMore"
    static var saysMore: Bool { UserDefaults.standard.bool(forKey: more) }
    /// Whether something is sent for it by itself; the others only add to those.
    var sends: Bool { self != .names && self != .number }

    var title: String {
        switch self {
        case .crashes: L("Abstürze von Medium")
        case .problems: L("Wenn etwas nicht klappt")
        case .games: L("Wie flüssig Spiele laufen")
        case .names: L("Um welches Spiel es geht")
        case .number: L("Zufällige Nummer")
        }
    }
    var text: String {
        switch self {
        case .crashes: L("Welcher Fehler es war und wo im Programm, Mediums letzte Schritte und Einstellungen, die Versionen von Medium, macOS, Wine und DXMT, Mac-Modell und freier Speicherplatz.")
        case .problems: L("Ein Spiel startet nicht, eine Installation scheitert oder Medium hängt: dasselbe wie oben, dazu Fehlercode, Fehlerzeilen, Chip, Arbeitsspeicher, Bildschirm, Strom und Wärme.")
        case .games: L("Nach jeder Runde: Bildrate, Ruckler, Spieldauer, Einstellungen des Spiels, Chip, Speicher und Wärme.")
        case .names: L("Sein Name und seine Steam-Nummer, zusätzlich zu den beiden darüber. Nur bei Spielen von Steam.")
        case .number: L("Zeigt, welche Berichte vom selben Medium stammen. Sie wird gewürfelt, sagt nichts über dich und lässt sich jederzeit neu erzeugen.")
        }
    }
}

/// Sends them.
/// The same rules stand in windows/Medium/Core/Reports.cs and android's Reports.kt: change all three together.
enum CrashReports {
    // Not a secret: it only lets somebody send reports, not read them.
    private static let address = "https://0bcc26726d2d375ce0aaea05ada66e9b@o4512669631578112.ingest.de.sentry.io/4512669642391632"

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    /// Everybody is asked once from 1.7.0 on, also who answered before: reports hold more now.
    static var wasAsked: Bool { UserDefaults.standard.bool(forKey: ReportKind.asked) }
    /// `answered`: false when the question was left without an answer. Then what was on before goes on as before, without the new parts.
    @MainActor static func choose(_ kinds: Set<ReportKind>, answered: Bool = true) {
        for k in ReportKind.allCases { UserDefaults.standard.set(kinds.contains(k), forKey: k.rawValue) }
        UserDefaults.standard.set(true, forKey: ReportKind.asked)
        if answered { UserDefaults.standard.set(kinds.contains(where: \.sends), forKey: ReportKind.more) }
        ReportNumber.follow()
        running = nil   // the scope is to be made anew
        follow()
    }

    /// Somebody tries the way itself.
    private static let trial = ProcessInfo.processInfo.environment["MEDIUM_REPORTS"] != nil
    /// Test copies neither ask nor send.
    static var mayAsk: Bool { trial || ProcessInfo.processInfo.environment["MEDIUM_QUIET"] == nil && Bundle.main.bundleIdentifier == UpdateInstall.identifier }

    /// At the start, and whenever the switch turns.
    @MainActor static func follow() {
        guard mayAsk else { return }
        let now = Set(ReportKind.allCases.filter { $0.sends && $0.isOn })
        guard now != running else { return }
        if SentrySDK.isEnabled { SentrySDK.close() }
        running = now
        if !now.isEmpty { start(now) }
    }
    @MainActor private static var running: Set<ReportKind>? = []

    @MainActor private static func start(_ kinds: Set<ReportKind>) {
        SentrySDK.start { set($0, trial: trial, kinds: kinds) }
        keepToOurselves()
        if let n = ReportNumber.now { SentrySDK.setUser(User(userId: n)) }
        guard ReportKind.saysMore, !kinds.isEmpty else { return }
        // A crash cannot ask any more: what goes along with it is laid down now.
        let still = Reports.about(nil).filter { !["power", "heat", "hz"].contains($0.key) }
        SentrySDK.configureScope { s in
            for (k, v) in still { s.setTag(value: v, key: k) }
            s.setContext(value: ["settings": Reports.settings], key: "medium")
        }
    }

    /// One report the user sends by hand: it goes out also when everything else is off.
    @MainActor static func byHand(_ send: () -> Void) {
        guard mayAsk else { return }
        let off = !SentrySDK.isEnabled
        if off { start([]) }
        send()
        guard off else { return }
        Task.detached { SentrySDK.flush(timeout: 8); await MainActor.run { if running?.isEmpty != false { SentrySDK.close() } } }
    }

    static func set(_ o: Options, trial: Bool, kinds: Set<ReportKind> = [.crashes]) {
        o.dsn = address
        o.environment = trial ? "development" : "production"
        o.releaseName = "medium-mac@" + version
        o.sendDefaultPii = false
        o.enableCrashHandler = kinds.contains(.crashes)
        o.maxBreadcrumbs = kinds.contains(.problems) || kinds.contains(.crashes) && ReportKind.saysMore ? 40 : 0
        o.enableAutoBreadcrumbTracking = false
        o.enableAutoSessionTracking = false
        o.enableAutoPerformanceTracing = false
        o.enableAppHangTracking = kinds.contains(.problems)
        o.appHangTimeoutInterval = 3
        o.enableLogs = kinds.contains(.games)
        o.enableMetrics = false
        o.enableSwizzling = false
        o.enableNetworkTracking = false
        o.enableNetworkBreadcrumbs = false
        o.enableCaptureFailedRequests = false
        o.enableMetricKit = false
        o.sendClientReports = false
        o.beforeSend = { strip($0) }
        o.beforeSendLog = { strip($0) }
    }

    /// Sentry also listens on a channel of the system that every program started from here inherits. Wine uses faults as a tool, and with that
    /// channel a test program with faults of its own stood still. Medium's own crashes still arrive without it, through signals.
    private static func keepToOurselves() {
        let kinds = exception_mask_t(EXC_MASK_BAD_ACCESS | EXC_MASK_BAD_INSTRUCTION | EXC_MASK_ARITHMETIC | EXC_MASK_SOFTWARE | EXC_MASK_BREAKPOINT)
        task_set_exception_ports(mach_task_self_, kinds, mach_port_t(MACH_PORT_NULL), EXCEPTION_DEFAULT, THREAD_STATE_NONE)
    }

    /// Only what names the place in the code, the version and the system stays.
    static func strip(_ e: Event, number: String? = ReportNumber.now) -> Event {
        // Sentry puts in a number of its own where there is none: only Medium's may leave, and only with a yes.
        e.user = number.map { User(userId: $0) }; e.serverName = nil; e.request = nil; e.extra = nil; e.transaction = nil; e.modules = nil
        // Medium's own reports say what they are; every other text goes.
        let own = e.tags?["kind"] != nil
        if !own { e.message = nil }
        // The number of a game of Steam is no account.
        e.tags = e.tags?.filter { tags.contains($0.key) }.reduce(into: [:]) { $0[$1.key] = $1.key == "steam" ? String($1.value.filter(\.isNumber).prefix(8)) : clean($1.value) }
        // Only steps from Medium's fixed list (`Trail`).
        e.breadcrumbs = e.breadcrumbs?.filter { $0.category == "medium" && $0.message.flatMap(Trail.init) != nil }
        for b in e.breadcrumbs ?? [] { b.data = nil }
        var kept: [String: [String: Any]] = [:]
        if let os = e.context?["os"] { kept["os"] = os }
        if let device = e.context?["device"] { kept["device"] = device.filter { ["model", "family", "arch"].contains($0.key) } }
        if let more = e.context?["medium"] { kept["medium"] = more }
        e.context = kept
        for x in e.exceptions ?? [] { x.value = clean(x.value); x.mechanism?.data = nil; x.mechanism?.desc = nil; strip(x.stacktrace) }
        if e.tags?["kind"] == "byhand" { e.threads = nil; e.stacktrace = nil }   // where Medium stood says nothing here and hides the words
        for t in e.threads ?? [] { strip(t.stacktrace) }
        strip(e.stacktrace)
        for i in e.debugMeta ?? [] { i.codeFile = last(i.codeFile) }
        return e
    }

    /// Everything a report of Medium's own may carry.
    static let tags: Set<String> = ["kind", "chip", "ram", "hz", "power", "heat", "way", "app", "steam", "graphics", "limit", "metalfx", "retina", "instep", "code", "cause", "about", "free", "wine"]
    static let numbers: Set<String> = ["fps", "low", "stutters", "early", "longest", "seconds"]
    static func strip(_ l: SentryLog) -> SentryLog? {
        guard l.body == Reports.round else { return nil }
        l.attributes = l.attributes.filter { tags.contains($0.key) || numbers.contains($0.key) || ["sentry.release", "sentry.environment", "sentry.sdk.name", "sentry.sdk.version", "os.name", "os.version", "device.model"].contains($0.key) }
        if let n = ReportNumber.now { l.attributes["user.id"] = .init(string: n) }
        return l
    }

    private static func strip(_ trace: SentryStacktrace?) {
        for f in trace?.frames ?? [] { f.package = last(f.package); f.fileName = last(f.fileName); f.vars = nil }
    }
    private static func last(_ path: String?) -> String? { path.map { String($0.split(separator: "/").last ?? "") } }

    /// A message without what could name somebody or their games: quotes, paths, links, addresses, long numbers, the user's names.
    static func clean(_ text: String?, names: [String] = [NSUserName(), NSFullUserName()], most: Int = 300) -> String? {
        guard var t = text else { return nil }
        for (pattern, word) in rules { t = t.replacingOccurrences(of: pattern, with: word, options: .regularExpression) }
        for n in names where n.count > 1 {
            t = t.replacingOccurrences(of: "(?<!\\w)\(NSRegularExpression.escapedPattern(for: n))(?!\\w)", with: "<name>", options: [.regularExpression, .caseInsensitive])
        }
        return String(t.prefix(most))
    }
    private static let rules = [
        (#"[A-Za-z][A-Za-z0-9+.\-]*://\S+"#, "<link>"),
        (#"[^\s@]+@[^\s@]+\.[^\s@]+"#, "<address>"),
        // From the first quotation mark of a line to its last: a name may hold one itself.
        (#"(?<!\w)['"„“”‘‚«»`].*['"“”’‘»«`](?!\w)"#, "<text>"),
        // Names hold spaces, so nobody knows where a path ends: the rest of the line goes.
        (#"(?<!\w)([A-Za-z]:[\\/]|\\\\|~?/(?=\S)).*"#, "<path>"),
        (#"(?<![0-9A-Fa-fxX])\d{5,}"#, "<number>"),
    ]
}
