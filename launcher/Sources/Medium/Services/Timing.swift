import Foundation
#if canImport(SentrySwift)
import SentrySwift
#else
import Sentry
#endif

/// How long things take, sent only with a yes to `ReportKind.speed`: opening Medium, starting a game, pages that came slowly.
/// Words from here only, never which game or what stands on a page. The same names in windows/Medium/Core/Timing.cs and android's Timing.kt.
@MainActor enum Timing {
    enum What: String, CaseIterable { case open = "Open Medium", game = "Start a game", page = "Open a page"
        var operation: String { switch self { case .open: "app.open"; case .game: "game.start"; case .page: "page.open" } }
    }
    static var isOn: Bool { ReportKind.speed.isOn && SentrySDK.isEnabled }

    // MARK: Opening

    private static var opened = false
    /// Home stands behind the opening. Counted from the moment macOS started the program.
    static func homeStands() {
        guard !opened else { return }
        opened = true
        let now = Date.now
        guard let began = started, now.timeIntervalSince(began) < 60 else { return }
        // Sending has time until the opening is over.
        Task { try? await Task.sleep(for: .seconds(4)); send(.open, from: began, to: now) }
    }
    private static var started: Date? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return nil }
        let t = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1e6)
    }

    // MARK: Starting a game

    private static var starts: [Game.ID: (from: Date, steam: Date?)] = [:]
    static func starts(_ id: Game.ID) { starts[id] = (.now, nil) }
    static func handedToSteam(_ id: Game.ID) { starts[id]?.steam = .now }
    static func runs(_ id: Game.ID, ok: Bool = true) {
        guard let s = starts.removeValue(forKey: id) else { return }
        let now = Date.now
        send(.game, from: s.from, to: now, ok: ok, steps: [("Prepare", s.from, s.steam ?? now)] + (s.steam.map { [("Steam", $0, now)] } ?? []))
    }
    /// Given up by the user, or something else had to be installed first: such a time says nothing.
    static func forget(_ id: Game.ID) { starts[id] = nil }

    // MARK: Pages

    private static var sent = 0
    /// Called right after the change: the page is there when the main thread has nothing left to do.
    static func turned(to page: String) {
        guard isOn, sent < 20 else { return }
        let from = Date.now
        let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max) { _, _ in
            let now = Date.now, took = now.timeIntervalSince(from)
            guard took > 0.25, took < 20 else { return }
            MainActor.assumeIsolated { sent += 1; send(.page, from: from, to: now, steps: [(page, from, now)]) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
    }

    // MARK: Sending

    private static func send(_ what: What, from: Date, to: Date, ok: Bool = true, steps: [(String, Date, Date)] = []) {
        guard isOn, to > from else { return }
        let t = SentrySDK.startTransaction(transactionContext: TransactionContext(name: what.rawValue, operation: what.operation), bindToScope: false)
        t.startTimestamp = from
        t.setTag(value: "speed", key: "kind"); t.setTag(value: Reports.way, key: "way")
        for (name, a, b) in steps {
            let s = t.startChild(operation: "step", description: name)
            s.startTimestamp = a; s.timestamp = b; plain(s); s.finish()
        }
        t.timestamp = to; plain(t)
        t.finish(status: ok ? .ok : .internalError)
    }
    /// Which thread it was says nothing.
    private static func plain(_ s: any Sentry.Span) { s.removeData(key: "thread.id"); s.removeData(key: "thread.name") }
}
