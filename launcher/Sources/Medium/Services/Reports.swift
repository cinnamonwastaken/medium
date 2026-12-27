import AppKit
#if canImport(SentrySwift)
import SentrySwift
#else
import Sentry
#endif

/// What Medium did last, in words from a fixed list: no names, no pages of games. Goes along with a report about a problem.
enum Trail: String {
    case play, steamStarts, gameRuns, gameEnds, crashed, repairs

    static func step(_ s: Trail) {
        guard ReportKind.problems.isOn, SentrySDK.isEnabled else { return }
        let b = Breadcrumb(level: .info, category: "medium")
        b.message = s.rawValue
        SentrySDK.addBreadcrumb(b)
    }
}

/// Medium's own reports: something did not work, a game ran badly, a round was played, the user has something to say.
/// Every kind has its own yes (`ReportKind`); what may be in them is held by `CrashReports.strip`.
@MainActor enum Reports {
    enum Problem: String {
        case start = "A game did not start"
        case ended = "A game ended right away"
        case steam = "Steam did not start the game"
        case windows = "Windows support could not be installed"
        case steamInstall = "Steam could not be installed"
        case library = "The library could not be read or saved"
        case parts = "Missing parts could not be installed"
        case update = "An update could not be installed"
    }
    nonisolated static let round = "round"

    /// Something did not work. `log`: the game's log, of which only Wine's and DXMT's error lines go along.
    static func problem(_ what: Problem, _ error: (any Error)? = nil, game: Game? = nil, code: Int32? = nil, cause: Diagnosis.Fix? = nil, log: String = "") {
        guard ReportKind.problems.isOn, SentrySDK.isEnabled else { return }
        var tags = about(game)
        tags["kind"] = "problem"
        if let code { tags["code"] = LogDoctor.isCrash(code) ? "0x" + String(UInt32(bitPattern: code), radix: 16, uppercase: true) : String(code) }
        if let cause { tags["cause"] = cause.key }
        var more: [String: Any] = [:]
        if let error { more["error"] = text(of: error) }
        let lines = errors(in: log)
        if !lines.isEmpty { more["log"] = lines }
        send(what.rawValue, level: .error, tags: tags, more: more,
             // The same trouble on another Mac belongs to the same entry; another cause does not.
             group: [String(describing: what), tags["code"] ?? "", tags["cause"] ?? "", error.map(kind) ?? "", lines.first.map(pattern) ?? ""])
    }

    /// A round that was measured. Numbers go out as an entry of their own; a rough one also shows up as a problem to look at.
    static func played(_ s: PlaySession, game: Game, hot: Bool) {
        guard ReportKind.games.isOn, SentrySDK.isEnabled else { return }
        var tags = about(game)
        if let k = s.settings {
            tags["limit"] = String(k.fpsLimit); tags["metalfx"] = String(k.metalFX); tags["retina"] = String(k.retina); tags["instep"] = String(k.inStep == true)
        }
        if hot { tags["heat"] = "hot" }
        let numbers: [String: Double] = ["fps": s.averageFPS, "low": s.onePercentLow, "stutters": s.stuttersPerMinute, "seconds": s.seconds,
                                         "early": Double(s.early ?? 0), "longest": s.longest ?? 0].mapValues { ($0 * 10).rounded() / 10 }
        SentrySDK.logger.info(round, attributes: (tags as [String: Any]).merging(numbers) { $1 })
        guard s.rating == .rough else { return }
        tags["kind"] = "rough"
        send("A game ran unevenly", level: .warning, tags: tags, more: (numbers as [String: Any]).merging(["curve": s.curve]) { $1 },
             group: ["rough", tags["app"] ?? tags["graphics"] ?? ""])
    }

    enum Topic: String, CaseIterable, Identifiable {
        case start, stutter, picture, sound, controls, other
        var id: Self { self }
        var title: String {
            switch self {
            case .start: L("Startet nicht"); case .stutter: L("Ruckelt"); case .picture: L("Das Bild stimmt nicht"); case .sound: L("Der Ton stimmt nicht")
            case .controls: L("Die Steuerung klappt nicht"); case .other: L("Etwas anderes")
            }
        }
    }

    /// Sent by the user's own press, so the game's name is in it: the sheet says so.
    static func byHand(_ topic: Topic, words: String, game: Game?, session: PlaySession?, log: String) {
        CrashReports.byHand {
            var tags = about(game, named: true)
            tags["kind"] = "byhand"; tags["about"] = topic.rawValue
            var more: [String: Any] = [:]
            let said = CrashReports.clean(words.trimmingCharacters(in: .whitespacesAndNewlines), most: 1000) ?? ""
            if !said.isEmpty { more["words"] = said }
            if let s = session {
                more["fps"] = s.averageFPS.rounded(); more["low"] = s.onePercentLow.rounded(); more["stutters"] = s.stuttersPerMinute.rounded(); more["curve"] = s.curve
                if let k = s.settings { tags["limit"] = String(k.fpsLimit); tags["metalfx"] = String(k.metalFX); tags["retina"] = String(k.retina); tags["instep"] = String(k.inStep == true) }
            }
            let lines = errors(in: log)
            if !lines.isEmpty { more["log"] = lines }
            send("Somebody reports a problem", level: .warning, tags: tags, more: more, group: ["byhand", topic.rawValue, tags["app"] ?? ""])
        }
    }

    // MARK: What goes along

    private static func send(_ message: String, level: SentryLevel, tags: [String: String], more: [String: Any], group: [String]) {
        let e = Event(level: level)
        e.message = SentryMessage(formatted: message)
        e.tags = tags
        e.context = ["medium": more]
        e.fingerprint = group
        SentrySDK.capture(event: e)
    }

    /// The Mac and the game. Its name only with a yes of its own, and only for games of Steam: own programs can be called anything.
    static func about(_ game: Game?, named: Bool = ReportKind.names.isOn) -> [String: String] {
        let power = PowerState.current, hz = NSScreen.main?.maximumFramesPerSecond ?? 0
        var t = ["chip": SystemInfo.chip.brand, "ram": "\(ProcessInfo.processInfo.physicalMemory >> 30) GB", "hz": String(hz),
                 "power": power.saveEnergy ? "saving" : power.onBattery ? "battery" : "plug", "heat": heat, "way": way]
        guard let game else { return t }
        t["graphics"] = game.analysis?.graphics.map { String(describing: $0) }.sorted().joined(separator: " ")
        if named, let id = game.steamAppID { t["app"] = String(game.name.replacingOccurrences(of: "/", with: " ").prefix(60)); t["steam"] = String(id) }
        return t
    }
    static var way = "rosetta"
    private static var heat: String {
        switch ProcessInfo.processInfo.thermalState { case .nominal: "cool"; case .fair: "warm"; case .serious: "hot"; default: "critical" }
    }

    private static func kind(_ e: any Error) -> String { let n = e as NSError; return "\(n.domain) \(n.code)" }
    private static func text(of e: any Error) -> String { "\(kind(e)): \(CrashReports.clean(e.localizedDescription) ?? "")" }

    /// The last different error lines of Wine and DXMT, cleaned. Everything else in a log, above all what Steam writes, stays here.
    nonisolated static func errors(in log: String) -> [String] {
        var out: [String] = [], seen: Set<String> = []
        for line in log.split(whereSeparator: \.isNewline).reversed() where out.count < 15 {
            guard let r = line.range(of: #"^([0-9a-f]{4}:)*(err:\w+:\w+ |err: |wine: Unhandled )"#, options: .regularExpression) else { continue }
            let rest = String(line[r.lowerBound...]).replacingOccurrences(of: #"^([0-9a-f]{4}:)+"#, with: "", options: .regularExpression)
            guard !rest.localizedCaseInsensitiveContains("steam"), let c = CrashReports.clean(rest), seen.insert(pattern(c)).inserted else { continue }
            out.append(c)
        }
        return out.reversed()
    }
    /// The same line with other numbers in it is the same line.
    nonisolated static func pattern(_ line: String) -> String { String(line.replacingOccurrences(of: #"(0x)?[0-9A-Fa-f]*\d[0-9A-Fa-f]*"#, with: "#", options: .regularExpression).prefix(80)) }
}

extension Diagnosis.Fix {
    /// For reports: which cause was found, without what it is about.
    var key: String {
        switch self {
        case .installRuntimes: "missing parts, installers there"; case .website: "missing parts"; case .useDirect3D11: "crash with direct3d 12"; case .resetSettings: "crash with settings"
        case .verifyFiles: "crash or files gone"; case .chooseProgram: "program gone"; case .restartWindows: "old windows runs"; case .repairBottle: "bottle damaged"; case .installRuntime: "no windows support"
        }
    }
}
