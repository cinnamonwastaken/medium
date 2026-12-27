import AppKit
#if canImport(SentrySwift)
import SentrySwift
#else
import Sentry
#endif

/// What Medium did last, in words from a fixed list: no names, no pages of games. Goes along with a report about a problem.
enum Trail: String {
    case opens, play, steamStarts, gameRuns, gameEnds, crashed, repairs, installs, updates

    /// The last ones, kept on this Mac: for a report the user sends on the spot.
    @MainActor private static var past: [(step: Trail, at: Date)] = []
    @MainActor static var steps: [String] { past.map { "\($0.step.rawValue), \(Int(-$0.at.timeIntervalSinceNow)) s before" } }

    @MainActor static func step(_ s: Trail) {
        past = past.suffix(19) + [(s, .now)]
        guard SentrySDK.isEnabled else { return }   // whether they go along is decided by `CrashReports.set`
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

        func title(_ game: Game?) -> String {
            switch self {
            case .start, .steam: game.map { L("„\($0.name)“ ist nicht gestartet.") } ?? L("Ein Spiel ist nicht gestartet.")
            case .ended: game.map { L("„\($0.name)“ hat sich gleich wieder beendet.") } ?? L("Ein Spiel hat sich gleich wieder beendet.")
            case .windows: L("Die Windows-Unterstützung ließ sich nicht installieren.")
            case .steamInstall: L("Steam ließ sich nicht installieren.")
            case .library: L("Die Bibliothek ließ sich nicht lesen oder sichern.")
            case .parts: L("Fehlende Teile ließen sich nicht installieren.")
            case .update: L("Die Aktualisierung ließ sich nicht installieren.")
            }
        }
    }
    nonisolated static let round = "round"

    /// Something did not work. `log`: the game's log, of which only Wine's and DXMT's error lines go along.
    /// Without a yes to it the user is asked on the spot; `asks: false` hands the draft back instead.
    @discardableResult static func problem(_ what: Problem, _ error: (any Error)? = nil, game: Game? = nil, code: Int32? = nil, cause: Diagnosis.Fix? = nil, log: String = "", asks: Bool = true) -> ReportDraft? {
        let sends = ReportKind.problems.isOn && SentrySDK.isEnabled
        guard sends || CrashReports.mayAsk && ReportOffer.isOn else { return nil }
        // On the spot the user reads what is in it before it goes: the game's name may be there.
        var tags = sends ? about(game) : about(game, named: true, full: true)
        tags["kind"] = "problem"
        if let code { tags["code"] = LogDoctor.isCrash(code) ? "0x" + String(UInt32(bitPattern: code), radix: 16, uppercase: true) : String(code) }
        if let cause { tags["cause"] = cause.key }
        var more: [String: any Sendable] = [:]
        if let error { more["error"] = text(of: error) }
        let lines = errors(in: log)
        if !lines.isEmpty { more["log"] = lines }
        if !sends || ReportKind.saysMore { more["settings"] = settings }
        if !sends { more["steps"] = Trail.steps }   // otherwise Sentry's own list has them
        let draft = ReportDraft(title: what.title(game), message: what.rawValue, tags: tags, more: more,
             // The same trouble on another Mac belongs to the same entry; another cause does not.
             group: [String(describing: what), tags["code"] ?? "", tags["cause"] ?? "", error.map(kind) ?? "", lines.first.map(pattern) ?? ""],
             key: "\(what) \(game.map { "\($0.id)" } ?? "")")
        if sends { send(draft); return nil }
        if asks { ReportOffer.shared.offer(draft) }
        return draft
    }

    /// The user has seen it and pressed Send.
    static func sendOffered(_ d: ReportDraft) { CrashReports.byHand { send(d) } }

    /// Right after the start: Medium crashed last time, and no yes covers it.
    static func lookForCrash(sample: Game? = nil) async {
        Trail.step(.opens)
        guard CrashReports.mayAsk else { return }
        // For pictures of a test copy.
        if ProcessInfo.processInfo.environment["MEDIUM_REPORTS"] == "offer" { problem(.ended, game: sample, code: -1_073_741_819, log: "err:module:import_dll Library vcruntime140.dll (which is needed by L\"C:\\Game\\game.exe\") not found") }
        try? await Task.sleep(for: .seconds(4))   // macOS writes its file a moment after the crash
        guard let c = await CrashNote.fresh(), !ReportKind.crashes.isOn else { return }
        var tags = about(nil, full: true); tags["kind"] = "crash"
        for k in ["power", "heat", "hz"] { tags[k] = nil }   // from now, not from then
        let place = c.frames.first { $0.image == "Medium" } ?? c.frames.first
        ReportOffer.shared.offer(ReportDraft(title: L("Medium ist beim letzten Mal abgestürzt."), message: "Medium crashed", level: .fatal, tags: tags, more: ["settings": settings],
            group: ["crash", c.kind, c.version, place.map { "\($0.image) \($0.symbol ?? String($0.offset))" } ?? ""], crash: c, key: "crash"))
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
        send(ReportDraft(title: "", message: "A game ran unevenly", level: .warning, tags: tags, more: (numbers as [String: any Sendable]).merging(["curve": s.curve]) { $1 },
             group: ["rough", tags["app"] ?? tags["graphics"] ?? ""], key: ""))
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
            var tags = about(game, named: true, full: true)
            tags["kind"] = "byhand"; tags["about"] = topic.rawValue
            var more: [String: any Sendable] = ["settings": settings, "steps": Trail.steps]
            let said = CrashReports.clean(words.trimmingCharacters(in: .whitespacesAndNewlines), most: 1000) ?? ""
            if !said.isEmpty { more["words"] = said }
            if let s = session {
                more["fps"] = s.averageFPS.rounded(); more["low"] = s.onePercentLow.rounded(); more["stutters"] = s.stuttersPerMinute.rounded(); more["curve"] = s.curve
                if let k = s.settings { tags["limit"] = String(k.fpsLimit); tags["metalfx"] = String(k.metalFX); tags["retina"] = String(k.retina); tags["instep"] = String(k.inStep == true) }
            }
            let lines = errors(in: log)
            if !lines.isEmpty { more["log"] = lines }
            // One entry per report: in a common one, only the first person's words would ever be seen.
            send(ReportDraft(title: "", message: heading(topic, game: tags["app"], words: said), level: .warning, tags: tags, more: more, group: ["byhand", UUID().uuidString], key: ""))
        }
    }
    /// What Sentry shows as the title: what it is about, the game, and the words. Long ones follow in full below.
    /// The same on Windows (`Reports.Heading`).
    nonisolated static func heading(_ topic: Topic, game: String?, words: String) -> String {
        let about = switch topic {
        case .start: "Doesn't start"; case .stutter: "Stutters"; case .picture: "Picture"; case .sound: "Sound"; case .controls: "Controls"; case .other: ""
        }
        let name = [about, game ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        let said = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let short = said.count > 90 ? said.prefix(90).trimmingCharacters(in: .whitespaces) + "…" : said
        let line = (name.isEmpty ? "Report: " : "Report (\(name)): ") + (said.isEmpty ? "nothing written" : short)
        return said.count > 90 ? line + "\n\n" + words.trimmingCharacters(in: .whitespacesAndNewlines) : line
    }

    // MARK: What goes along

    private static func send(_ d: ReportDraft) {
        let e = Event(level: d.level)
        e.message = SentryMessage(formatted: d.message)
        e.tags = d.tags
        e.context = ["medium": d.more]
        e.fingerprint = d.group
        d.crash?.fill(e)
        SentrySDK.capture(event: e)
    }

    /// The Mac and the game. Its name only with a yes of its own, and only for games of Steam: own programs can be called anything.
    static func about(_ game: Game?, named: Bool = ReportKind.names.isOn, full: Bool = ReportKind.saysMore) -> [String: String] {
        let power = PowerState.current, hz = NSScreen.main?.maximumFramesPerSecond ?? 0
        var t = ["chip": SystemInfo.chip.brand, "ram": "\(ProcessInfo.processInfo.physicalMemory >> 30) GB", "hz": String(hz),
                 "power": power.saveEnergy ? "saving" : power.onBattery ? "battery" : "plug", "heat": heat, "way": way]
        if full { t["free"] = free(storage); t["wine"] = RosettaRuntime.wineInstalled ? RosettaRuntime.installedVersion ?? "?" : "none" }
        guard let game else { return t }
        t["graphics"] = game.analysis?.graphics.map { String(describing: $0) }.sorted().joined(separator: " ")
        if named, let id = game.steamAppID { t["app"] = String(game.name.replacingOccurrences(of: "/", with: " ").prefix(60)); t["steam"] = String(id) }
        return t
    }
    static var way = "rosetta"
    /// How Medium is set: fixed names, no words of the user's.
    static var settings: [String] {
        Preferences.Care.allCases.map { "\($0.rawValue) \($0.isOn ? "on" : "off")" } + ["sharpness \(Preferences.sharpness.rawValue)", "saveEnergy \(Preferences.saveEnergyOnBattery ? "on" : "off")",
            "steamStart \(Preferences.steamHead.rawValue)", "measures \(Preferences.measuresSmoothness ? "on" : "off")", "language \(Preferences.steamLanguage)"]
    }
    private static var storage: Int64 { (try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0 }
    /// In steps: the exact number would single a Mac out, and nobody needs it.
    nonisolated static func free(_ bytes: Int64) -> String {
        switch bytes / 1_000_000_000 { case ..<5: "under 5 GB"; case ..<20: "5 to 20 GB"; case ..<100: "20 to 100 GB"; default: "over 100 GB" }
    }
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
