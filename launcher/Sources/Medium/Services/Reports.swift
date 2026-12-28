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
        if let game, !sends || ReportKind.saysMore { more["play"] = play(game.profile) }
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
        SentrySDK.logger.info(round, attributes: (tags.filter { $0.key != "discord" } as [String: Any]).merging(numbers) { $1 })
        guard s.rating == .rough else { return }
        tags["kind"] = "rough"
        send(ReportDraft(title: "", message: "A game ran unevenly", level: .warning, tags: tags, more: (numbers as [String: any Sendable]).merging(["curve": s.curve]) { $1 },
             group: ["rough", tags["app"] ?? tags["graphics"] ?? ""], key: ""))
    }

    enum Topic: String, CaseIterable, Identifiable {
        case idea, good, look, engine, stuck, start, stutter, picture, sound, controls, other
        /// About Medium itself, and about one game.
        static let medium: [Topic] = [.idea, .good, .look, .engine, .stuck, .controls, .other], game: [Topic] = [.start, .stutter, .picture, .sound, .controls, .other]
        var id: Self { self }
        /// No problem: the Mac and Medium's last steps say nothing about it, so they stay here.
        var isOpinion: Bool { self == .idea || self == .good }
        /// One word for the choice in the window.
        var word: String {
            switch self {
            case .idea: L("Idee"); case .good: L("Lob"); case .look: L("Aussehen"); case .engine: L("Spiele"); case .stuck: L("Absturz")
            case .start: L("Startet nicht"); case .stutter: L("Ruckelt"); case .picture: L("Bild"); case .sound: L("Ton"); case .controls: L("Steuerung"); case .other: L("Anderes")
            }
        }
        var title: String {
            switch self {
            case .idea: L("Ich habe eine Idee"); case .good: L("Mir gefällt etwas")
            case .look: L("Etwas sieht falsch aus"); case .engine: L("Spiele laufen nicht richtig"); case .stuck: L("Medium hängt oder stürzt ab")
            case .start: L("Startet nicht"); case .stutter: L("Ruckelt"); case .picture: L("Das Bild stimmt nicht"); case .sound: L("Der Ton stimmt nicht")
            case .controls: L("Die Steuerung klappt nicht"); case .other: L("Etwas anderes stimmt nicht")
            }
        }
    }

    /// Sent by the user's own press, so the game's name is in it: the sheet says so.
    static func byHand(_ topic: Topic, words: String, game: Game?, session: PlaySession?, log: String) {
        CrashReports.byHand {
            var tags = topic.isOpinion ? [:] : about(game, named: true, full: true)
            tags["kind"] = "byhand"; tags["about"] = topic.rawValue; tags["discord"] = "yes"
            var more: [String: any Sendable] = topic.isOpinion ? [:] : ["settings": settings, "steps": Trail.steps]
            let said = CrashReports.clean(words.trimmingCharacters(in: .whitespacesAndNewlines), most: 1000) ?? ""
            if !said.isEmpty { more["words"] = said }
            if let s = session {
                more["fps"] = s.averageFPS.rounded(); more["low"] = s.onePercentLow.rounded(); more["stutters"] = s.stuttersPerMinute.rounded(); more["curve"] = s.curve
                if let k = s.settings { tags["limit"] = String(k.fpsLimit); tags["metalfx"] = String(k.metalFX); tags["retina"] = String(k.retina); tags["instep"] = String(k.inStep == true) }
            }
            let lines = errors(in: log)
            if !lines.isEmpty { more["log"] = lines }
            // One entry per report: in a common one, only the first person's words would ever be seen.
            send(ReportDraft(title: "", message: heading(topic, game: tags["app"], words: said), level: topic.isOpinion ? .info : .warning, tags: tags, more: more, group: ["byhand", UUID().uuidString], key: ""))
        }
    }
    /// What Sentry shows as the title: what it is about, the game, and the words. Long ones follow in full below.
    /// The same on Windows (`Reports.Heading`).
    nonisolated static func heading(_ topic: Topic, game: String?, words: String) -> String {
        let about = switch topic {
        case .idea: "Idea"; case .good: "Likes something"; case .look: "Looks wrong"; case .engine: "Engine"; case .stuck: "Hangs or crashes"; case .start: "Doesn't start"; case .stutter: "Stutters"; case .picture: "Picture"; case .sound: "Sound"; case .controls: "Controls"; case .other: ""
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
        if full { t["discord"] = "yes"; t["free"] = free(storage); t["wine"] = RosettaRuntime.wineInstalled ? RosettaRuntime.installedVersion ?? "?" : "none"
            t["used"] = "\(used >> 20) MB"; t["after"] = "\(Int(Date.now.timeIntervalSince(opened))) s"
            t["screens"] = "\(NSScreen.screens.count)\(FullScreen.shared.isOn ? ", full screen" : "")" }
        guard let game else { return t }
        t["graphics"] = game.analysis?.graphics.map { String(describing: $0) }.sorted().joined(separator: " ")
        if full, let a = game.analysis {
            t["bits"] = String(describing: a.arch); t["engine"] = String(describing: a.engine)
            if !a.antiCheat.isEmpty { t["anticheat"] = a.antiCheat.sorted().joined(separator: " ") }
        }
        if named, let id = game.steamAppID { t["app"] = String(game.name.replacingOccurrences(of: "/", with: " ").prefix(60)); t["steam"] = String(id) }
        return t
    }
    static var way = "rosetta"
    private static let opened = Date.now
    /// How much memory Medium takes itself.
    private static var used: UInt64 {
        var info = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return ok == KERN_SUCCESS ? info.phys_footprint : 0
    }
    /// How the game is set in Medium.
    private static func play(_ p: GameProfile) -> [String] {
        ["limit \(p.fpsLimit)", "metalfx \(p.metalFXUpscaling ? "on" : "off")", "retina \(p.retina ? "on" : "off")", "in step \(p.outOfStep == true ? "off" : "on")", "hud \(p.metalHUD ? "on" : "off")"]
    }
    /// What a report from this Mac looks like at the developer's. What happened is made up, everything else is real.
    private static let times = ["Open Medium, 1.9 s", "Start a game, 11.2 s (Prepare 2.1 s, Steam 9.1 s)", "Open a page, Shop, 0.4 s"]
    static func example(_ kinds: Set<ReportKind>) -> ReportDraft {
        let all = !kinds.contains { $0.sends }, number = all || kinds.contains(.number) ? ReportNumber.now ?? "3f6c1b52-8a0e-4d7b-9c41-2e5d90a7f418" : nil
        var tags = about(nil, full: true), more: [String: any Sendable] = ["steps": ["opens, 95 s before", "play, 9 s before", "gameEnds, 1 s before"], "settings": settings]
        guard all || kinds.contains(.problems) else {
            for k in ["hz", "power", "heat", "used", "after", "screens"] { tags[k] = nil }
            if !kinds.contains(.crashes) {   // only numbers
                more = [:]; tags["free"] = nil; tags["wine"] = nil; tags["discord"] = nil
                if !kinds.contains(.games) {
                    more["times"] = times
                    return ReportDraft(title: "", message: "Start a game", tags: tags, more: more, group: [], key: "", number: number)
                }
                if kinds.contains(.speed) { more["times"] = times }
                more["round"] = ["58 fps", "41 fps in the slowest 1 %", "3 stutters a minute", "2400 s"]
                return ReportDraft(title: "", message: "A round was played", tags: tags, more: more, group: [], key: "", number: number)
            }
            more["error"] = "EXC_BAD_ACCESS SIGSEGV"; more["place"] = ["CoverStage.swift, line 122", "HomeView.swift, line 80"]
            return ReportDraft(title: "", message: "Medium crashed", tags: tags, more: more, group: [], key: "", number: number)
        }
        tags["code"] = "0xC0000005"; tags["graphics"] = "d3d11"; tags["bits"] = "x64"; tags["engine"] = "unity"
        if all || kinds.contains(.names) { tags["app"] = L("Name des Spiels"); tags["steam"] = "123456" }
        if all || kinds.contains(.speed) { more["times"] = times }
        more["log"] = ["err:module:import_dll Library vcruntime140.dll not found"]; more["play"] = play(GameProfile())
        return ReportDraft(title: "", message: Problem.ended.rawValue, tags: tags, more: more, group: [], key: "", number: number)
    }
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
                // Places in the memory of a crashed game, in the way the cleaning leaves alone: they say where it crashed and nothing about anybody.
                .replacingOccurrences(of: #"\b0{3,}([0-9A-Fa-f]{1,13})\b"#, with: "0x$1", options: .regularExpression)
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
