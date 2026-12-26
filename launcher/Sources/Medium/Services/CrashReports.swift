import Darwin
import Foundation
// Built from source (SENTRY_BUILD_XCFRAMEWORK=1, see ci/build-app.sh) the module has another name than in Sentry's ready-made package.
#if canImport(SentrySwift)
import SentrySwift
#else
import Sentry
#endif

/// Reports about crashes of Medium itself, sent to Sentry (stored in the EU). Off until the user says yes.
/// The same rules stand in windows/Medium/Core/Reports.cs and android's Reports.kt: change all three together.
enum CrashReports {
    // Not a secret: it only lets somebody send reports, not read them.
    private static let address = "https://0bcc26726d2d375ce0aaea05ada66e9b@o4512669631578112.ingest.de.sentry.io/4512669642391632"

    /// nil: not asked yet.
    static var wanted: Bool? { UserDefaults.standard.object(forKey: Preferences.Key.crashReports) as? Bool }

    /// Somebody tries the way itself.
    private static let trial = ProcessInfo.processInfo.environment["MEDIUM_REPORTS"] != nil
    /// Test copies neither ask nor send.
    static var mayAsk: Bool { trial || ProcessInfo.processInfo.environment["MEDIUM_QUIET"] == nil && Bundle.main.bundleIdentifier == UpdateInstall.identifier }

    /// At the start, and whenever the switch turns.
    @MainActor static func follow() {
        guard mayAsk else { return }
        guard wanted == true else { if SentrySDK.isEnabled { SentrySDK.close() }; return }
        guard !SentrySDK.isEnabled else { return }
        SentrySDK.start { set($0, trial: trial) }
        keepToOurselves()
    }

    static func set(_ o: Options, trial: Bool) {
        o.dsn = address
        o.environment = trial ? "development" : "production"
        o.releaseName = "medium-mac@" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")
        o.sendDefaultPii = false
        o.maxBreadcrumbs = 0
        o.enableAutoBreadcrumbTracking = false
        o.enableAutoSessionTracking = false
        o.enableAutoPerformanceTracing = false
        o.enableAppHangTracking = false
        o.enableSwizzling = false
        o.enableNetworkTracking = false
        o.enableNetworkBreadcrumbs = false
        o.enableCaptureFailedRequests = false
        o.enableMetricKit = false
        o.sendClientReports = false
        o.beforeSend = { strip($0) }
    }

    /// Sentry also listens on a channel of the system that every program started from here inherits. Wine uses faults as a tool, and with that
    /// channel a test program with faults of its own stood still. Medium's own crashes still arrive without it, through signals.
    private static func keepToOurselves() {
        let kinds = exception_mask_t(EXC_MASK_BAD_ACCESS | EXC_MASK_BAD_INSTRUCTION | EXC_MASK_ARITHMETIC | EXC_MASK_SOFTWARE | EXC_MASK_BREAKPOINT)
        task_set_exception_ports(mach_task_self_, kinds, mach_port_t(MACH_PORT_NULL), EXCEPTION_DEFAULT, THREAD_STATE_NONE)
    }

    /// Only what names the place in the code, the version and the system stays.
    static func strip(_ e: Event) -> Event {
        e.user = nil; e.serverName = nil; e.request = nil; e.breadcrumbs = nil; e.extra = nil; e.tags = nil; e.transaction = nil; e.modules = nil; e.message = nil
        var kept: [String: [String: Any]] = [:]
        if let os = e.context?["os"] { kept["os"] = os }
        if let device = e.context?["device"] { kept["device"] = device.filter { ["model", "family", "arch"].contains($0.key) } }
        e.context = kept
        for x in e.exceptions ?? [] { x.value = clean(x.value); x.mechanism?.data = nil; x.mechanism?.desc = nil; strip(x.stacktrace) }
        for t in e.threads ?? [] { strip(t.stacktrace) }
        strip(e.stacktrace)
        for i in e.debugMeta ?? [] { i.codeFile = last(i.codeFile) }
        return e
    }

    private static func strip(_ trace: SentryStacktrace?) {
        for f in trace?.frames ?? [] { f.package = last(f.package); f.fileName = last(f.fileName); f.vars = nil }
    }
    private static func last(_ path: String?) -> String? { path.map { String($0.split(separator: "/").last ?? "") } }

    /// A message without what could name somebody or their games: quotes, paths, links, addresses, long numbers, the user's names.
    static func clean(_ text: String?, names: [String] = [NSUserName(), NSFullUserName()]) -> String? {
        guard var t = text else { return nil }
        for (pattern, word) in rules { t = t.replacingOccurrences(of: pattern, with: word, options: .regularExpression) }
        for n in names where n.count > 1 {
            t = t.replacingOccurrences(of: "(?<!\\w)\(NSRegularExpression.escapedPattern(for: n))(?!\\w)", with: "<name>", options: [.regularExpression, .caseInsensitive])
        }
        return String(t.prefix(300))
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
