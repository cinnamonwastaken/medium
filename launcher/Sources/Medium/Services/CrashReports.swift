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
    /// How long Medium takes to open, to start a game and to show a page.
    case speed = "reportSpeed"
    /// Which game it was, for problems and rounds.
    case names = "reportNames"
    /// A random number, so that fifty reports of one Mac can be told from one report of fifty.
    case number = "reportNumbered"

    var id: Self { self }
    var isOn: Bool { UserDefaults.standard.bool(forKey: rawValue) }
    /// Which question the user answered. **Raise it whenever reports hold something new**: then everybody is asked again after the update,
    /// and nothing new goes along before that. The same number in all three editions; a test notices a change of `CrashReports.tags` without it.
    static let words = 6
    static let asked = "reportKindsAsked\(words)"
    /// Said yes to what reports hold now. A yes from before does not cover it.
    static let more = "reportMore\(words)"
    static var saysMore: Bool { UserDefaults.standard.bool(forKey: more) }
    /// Whether something is sent for it by itself; the others only add to those.
    var sends: Bool { self != .names && self != .number }

}

/// What the question offers: three choices instead of six switches (owner's wish). The random number goes along with every yes and is named in the text.
/// The same three stand in windows/Medium/UI/UpdateViews.cs and android's Reports.kt.
enum ReportGroup: CaseIterable, Identifiable {
    case errors, performance, names
    var id: Self { self }
    var kinds: Set<ReportKind> { switch self { case .errors: [.crashes, .problems]; case .performance: [.games, .speed]; case .names: [.names] } }
    var title: String { switch self { case .errors: L("Abstürze und Fehler"); case .performance: L("Leistung"); case .names: L("Name des Spiels") } }
    var text: String {
        switch self {
        case .errors: L("Was scheiterte, wo und auf welchem Mac, mit Strom und Wärme.")
        case .performance: L("Bildrate, Ruckler, Spieldauer und wie lange etwas dauert.")
        case .names: L("Nur bei Spielen von Steam.")
        }
    }
    static func on(_ kinds: Set<ReportKind>) -> [ReportGroup] { allCases.filter { !$0.kinds.isDisjoint(with: kinds) } }
    func turned(_ on: Bool, in kinds: Set<ReportKind>) -> Set<ReportKind> {
        var out = on ? kinds.union(self.kinds) : kinds.subtracting(self.kinds)
        if out.contains(where: \.sends) { out.insert(.number) } else { out.remove(.number) }
        return out
    }
}

/// Sends them.
/// The same rules stand in windows/Medium/Core/Reports.cs and android's Reports.kt: change all three together.
enum CrashReports {
    // Not a secret: it only lets somebody send reports, not read them.
    private static let address = "https://0bcc26726d2d375ce0aaea05ada66e9b@o4512669631578112.ingest.de.sentry.io/4512669642391632"

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    /// Asked once for each number of `ReportKind.words`, also who answered an earlier one.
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
        let still = Reports.about(nil).filter { !["power", "heat", "hz", "used", "after", "screens"].contains($0.key) }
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
        o.enableFileIOTracing = false
        o.enableCoreDataTracing = false
        o.tracesSampleRate = kinds.contains(.speed) ? 1 : nil   // only what `Timing` measures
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
        let time = e.transaction.flatMap(Timing.What.init), about = e.type == "transaction" ? e.context?["trace"] : nil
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
        // An idea or praise: the words, the version and the system, nothing that ties it to other reports.
        if e.tags?["kind"] == "byhand", e.tags?["about"].flatMap(Reports.Topic.init)?.isOpinion == true { e.user = nil; e.breadcrumbs = nil; e.tags = e.tags?.filter { ["kind", "about", "discord"].contains($0.key) }; kept["device"] = nil; kept["medium"]?["settings"] = nil; kept["medium"]?["steps"] = nil }
        // How long something took: what it was, on which kind of Mac, and nothing that happened meanwhile.
        if e.type == "transaction" {
            e.transaction = time?.rawValue; e.message = nil; e.breadcrumbs = nil; e.context = [:]
            e.tags = e.tags?.filter { ["kind", "chip", "ram", "way"].contains($0.key) }
            kept["medium"] = nil; kept["trace"] = about?.filter { ["trace_id", "span_id", "op", "status", "type", "origin", "sampled"].contains($0.key) }
        }
        e.context = kept
        for x in e.exceptions ?? [] { x.value = clean(x.value); x.mechanism?.data = nil; x.mechanism?.desc = nil; strip(x.stacktrace) }
        if e.tags?["kind"] == "byhand" { e.threads = nil; e.stacktrace = nil }   // where Medium stood says nothing here and hides the words
        for t in e.threads ?? [] { strip(t.stacktrace) }
        strip(e.stacktrace)
        for i in e.debugMeta ?? [] { i.codeFile = last(i.codeFile) }
        return e
    }

    /// Everything a report of Medium's own may carry. `discord`: the question that said so was answered, or everything was on show. Sentry sends its notice to Discord only for those.
    static let tags: Set<String> = ["kind", "chip", "ram", "hz", "power", "heat", "way", "app", "steam", "graphics", "limit", "metalfx", "retina", "instep", "code", "cause", "about", "free", "wine", "used", "after", "screens", "bits", "engine", "anticheat", "discord"]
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
