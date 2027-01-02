import AppKit
import Foundation

/// A game Steam is downloading or updating in a bottle, read from Steam's own files.
struct SteamDownload: Identifiable, Hashable {
    enum Stage: Hashable { case queued, preparing, downloading, verifying, installing, paused }

    var appID: Int
    var name: String
    var bottleID: Bottle.ID
    var stage: Stage
    /// Bytes on disk, and what the finished download takes. 0 = Steam has not said yet.
    var done: Int64
    var total: Int64
    /// Bytes per second as Steam last reported; 0 = unknown.
    var speed: Double = 0
    /// The game is playable already; this is an update.
    var isUpdate = false
    /// Workshop items of an installed game.
    var isWorkshop = false
    var id: Int { appID }

    /// An estimate between Steam's reports (SteamLog).
    var fraction: Double? { total > 0 ? min(Double(done) / Double(total), 0.99) : nil }

    var title: String {
        switch stage {
        case .queued: L("In der Warteschlange")
        case .preparing: L("Wird vorbereitet …")
        case .downloading: isWorkshop ? L("Workshop-Inhalte werden geladen …") : isUpdate ? L("Wird aktualisiert …") : L("Wird geladen …")
        case .verifying: L("Wird geprüft …")
        case .installing: L("Wird installiert …")
        case .paused: L("Angehalten")
        }
    }

    /// "3,8 von 6,1 GB · 9,8 MB/s · noch 4 Min."
    var detail: String { Self.detail(done: done, total: total, speed: stage == .downloading ? speed : 0) }

    static func detail(done: Int64, total: Int64, speed: Double) -> String {
        var parts: [String] = []
        if total > 0 {
            parts.append(L("\(min(done, total).formatted(.byteCount(style: .file))) von \(total.formatted(.byteCount(style: .file)))"))
        }
        if speed > 50_000, speed < 1e12 {
            parts.append(L("\(Int64(speed).formatted(.byteCount(style: .file))) pro Sekunde"))
            let left = Double(max(total - done, 0)) / speed
            if total > 0, left > 5 {
                parts.append(L("noch \(Duration.seconds(left).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 1)))"))
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// What Steam's log says about its apps since the client last started. The manifests keep a
/// download's byte counts at 0 until it pauses or ends; the log has its start, its size and about
/// once a minute the rate. Rate × time matched Steam's own count (77.7 % against 77.8 %, one download).
struct SteamLog {
    struct App {
        /// "Fully Installed,App Running"
        var state = ""
        /// "Running Update,Downloading,Staging"
        var update = ""
        /// The update is for the game's Workshop items.
        var workshop = false
        var start: Int64 = 0, total: Int64 = 0
        /// Bytes up to `mark`, and the rate since then in bytes per second.
        var bytes = 0.0, rate = 0.0
        var mark: Date?
        /// The last run Steam noted, to the second: one that ended at once is over before anybody looks.
        var began: Date?, ended: Date?

        func done(at now: Date) -> Int64 {
            start + Int64(bytes + rate * (mark.map { min(now.timeIntervalSince($0), 75) } ?? 0))
        }
    }
    var apps: [Int: App] = [:]

    /// Runs that are over, by app: when they began.
    var pastRuns: [Int: Date] { apps.compactMapValues { $0.ended == nil ? nil : $0.began } }
    var runningApps: Set<Int> { Set(apps.filter { $0.value.state.contains("App Running") }.keys) }

    /// `[2026-12-22 15:27:48] AppID 1167630 App update changed : Running Update,Downloading,Staging,`
    /// Lines older than `since` belong to an earlier client: one that was ended leaves its games "running".
    static func parse(_ text: String, since: Date?) -> SteamLog {
        var log = SteamLog()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let earliest = since.map { f.string(from: $0.addingTimeInterval(-2)) }   // same format sorts by time
        for line in text.split(whereSeparator: \.isNewline) {
            // Most lines are about servers and chunks: look before parsing.
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let rest = line[close...].dropFirst(2)
            let isApp = rest.hasPrefix("AppID "), isRate = rest.hasPrefix("Current download rate: ")
            guard isApp || isRate else { continue }
            let stamp = String(line[line.index(after: line.startIndex)..<close])
            if let earliest, stamp < earliest { continue }
            if isRate {
                guard let mbps = Double(rest.dropFirst(23).prefix { $0.isNumber || $0 == "." }), let t = f.date(from: stamp) else { continue }
                for (id, var a) in log.apps where a.update.contains("Downloading") {
                    let rate = mbps * 1_000_000 / 8
                    a.bytes += rate * min(a.mark.map { t.timeIntervalSince($0) } ?? 0, 75)
                    a.mark = t; a.rate = rate
                    log.apps[id] = a
                }
                continue
            }
            guard let id = Int(rest.dropFirst(6).prefix { $0.isNumber }) else { continue }
            var a = log.apps[id] ?? App()
            if let r = rest.range(of: " update changed : ") {
                let phase = String(rest[r.upperBound...]), t = f.date(from: stamp)
                a.workshop = rest.contains(" Workshop update changed")
                if phase.contains("Downloading"), !a.update.contains("Downloading") { a.mark = t }
                if !phase.contains("Downloading"), let m = a.mark, let t {
                    a.bytes += a.rate * min(max(t.timeIntervalSince(m), 0), 75)
                    a.mark = nil
                }
                a.update = phase
            } else if let r = rest.range(of: " state changed : ") {
                let was = a.state.contains("App Running")
                a.state = String(rest[r.upperBound...])
                let runs = a.state.contains("App Running")
                if runs, !was { a.began = f.date(from: stamp); a.ended = nil }
                if was, !runs { a.ended = f.date(from: stamp) }
            } else if let r = rest.range(of: " update started : download ") {
                let n = rest[r.upperBound...].prefix { $0.isNumber || $0 == "/" }.split(separator: "/").compactMap { Int64($0) }
                if n.count == 2 { a.start = n[0]; a.total = n[1]; a.bytes = 0; a.rate = 0 }
            } else { continue }
            log.apps[id] = a
        }
        return log
    }

    func stage(_ app: Int, steamAlive: Bool) -> SteamDownload.Stage {
        guard steamAlive, let a = apps[app] else { return .paused }
        let u = a.update
        if u.contains("Downloading") { return .downloading }
        if u.contains("Committing") || u.contains("Verifying Staged") || u.contains("Staging") { return .installing }
        if u.contains("Verifying") || u.contains("Validating") { return .verifying }
        if u.contains("Running Update") { return .preparing }
        if a.state.contains("Paused") || a.state.contains("(") { return .paused }   // "(Suspended)", "(No connection …)"
        return a.state.contains("Update Queued") ? .queued : .paused
    }
}

/// One look at the Windows Steam clients of all bottles. Reads files and the process table, so off the main thread.
struct SteamLook: Sendable {
    var installed: [InstalledSteamApp] = []
    var downloads: [SteamDownload] = []
    var running: Set<Int> = []
    var past: [Int: Date] = [:]
    var steamAlive = false
    var settingUp = false
    /// Bottles whose Steam runs with its own window helper, which stays black (RosettaRuntime.steamHelper).
    var blackWindow: [Bottle.ID] = []
    /// Bottles whose Steam runs for over a minute without its windows having connected to it. Steam
    /// then waits forever; healthy starts connect within 10 s.
    var stuck: [Bottle.ID] = []

    private static let logs = FileCache<SteamLog>()

    static func take(_ bottles: [Bottle]) -> SteamLook {
        var look = SteamLook()
        for b in bottles where SteamLocal.hasSteam(b) {
            let root = SteamLocal.steamRoot(in: b)
            let started = RosettaRuntime.steamStart(in: b)
            if started != nil {
                look.steamAlive = true
                switch RosettaRuntime.steamHelper(in: b) {
                case .fine:
                    let log = root.appending(path: "logs/transport_client.txt")
                    if let started, started.timeIntervalSinceNow < -60,
                       let connected = try? log.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, connected < started {
                        look.stuck.append(b.id)
                    }
                case .settingUp: look.settingUp = true
                case .original: look.blackWindow.append(b.id)
                }
            }
            let file = root.appending(path: "logs/content_log.txt")
            let log = logs.value(file, "\(started?.timeIntervalSince1970 ?? 0)") { SteamLog.parse(LogDoctor.tail(of: file, bytes: 400_000), since: started) }
            if started != nil { look.running.formUnion(log.runningApps); look.past.merge(log.pastRuns) { max($0, $1) } }
            for app in SteamLocal.apps(in: b) {
                if app.isComplete, app.appID != SteamLocal.redistributables { look.installed.append(app) }
                let a = log.apps[app.appID]
                let updating = app.isUpdating || (started != nil && a?.update.contains("Running Update") == true)
                guard updating, app.appID != SteamLocal.redistributables else { continue }
                let stage = log.stage(app.appID, steamAlive: started != nil)
                var d = SteamDownload(appID: app.appID, name: app.name, bottleID: b.id, stage: stage,
                                      done: a?.done(at: .now) ?? 0, total: a?.total ?? 0, isUpdate: app.isComplete)
                d.isWorkshop = a?.workshop == true && app.isComplete
                if stage == .downloading { d.speed = a?.rate ?? 0 }
                if d.total == 0 { d.total = app.bytesToDownload; d.done = app.bytesDownloaded }
                look.downloads.append(d)
            }
        }
        look.downloads.sort { ($0.stage == .downloading ? 0 : 1, $0.name) < ($1.stage == .downloading ? 0 : 1, $1.name) }
        return look
    }
}

extension LibraryStore {
    func download(for appID: Int?) -> SteamDownload? { appID.flatMap { id in steamDownloads.first { $0.appID == id } } }

    func steamApp(_ id: Int) -> SteamApp? { steamByID[id] }

    /// The game runs right now: its own process, or Steam says so.
    func isRunning(_ id: Game.ID) -> Bool {
        running[id] != nil || adopted[id] != nil || (games.first { $0.id == id }?.steamAppID).map(steamRunning.contains) == true
    }
    var anyGameRunning: Bool { !running.isEmpty || !adopted.isEmpty || !steamRunning.isEmpty }

    /// Follows Steam while there is something to follow: a client that runs, a download, or an
    /// install the user just asked for. Costs nothing the rest of the time. Safe to call often.
    func watchSteam(expecting: TimeInterval = 0) {
        if expecting > 0 { steamExpected = max(steamExpected, .now.addingTimeInterval(expecting)) }
        guard steamWatch == nil else { return }
        steamWatch = Task { [weak self] in
            while !Task.isCancelled, let store = self {
                let more = await store.lookAtSteam()
                guard more else { break }
                let busy = store.steamDownloads.contains { $0.stage != .paused } || !store.launching.isEmpty
                try? await Task.sleep(for: .seconds(!store.steamStarts.isEmpty ? 1 : busy ? 2 : 4))
            }
            self?.steamWatch = nil
        }
    }

    /// Returns whether to look again.
    @discardableResult
    func lookAtSteam() async -> Bool {
        let b = bottles
        looks.asked += 1
        let turn = looks.asked
        let look = await Task.detached(priority: .utility) { SteamLook.take(b) }.value
        // A bottle came or went meanwhile, or a later look was faster: an old answer would bring ended games back.
        guard b == bottles, turn > looks.applied else { return true }
        looks.applied = turn
        let now = Date.now
        var list = look.downloads
        for i in list.indices {
            // The estimate must not run backwards when Steam reports a lower rate.
            guard let old = steamDownloads.first(where: { $0.appID == list[i].appID }), old.total == list[i].total, old.isWorkshop == list[i].isWorkshop else { continue }
            list[i].done = max(list[i].done, min(old.done, old.total))
        }
        let wasLoading = Set(steamDownloads.filter { !$0.isUpdate }.map(\.appID))
        if steamDownloads != list { steamDownloads = list }
        let map = Dictionary(look.installed.map { ($0.appID, $0) }) { a, _ in a }
        if steamInstalled != map { steamInstalled = map }
        renewMods()
        let done = wasLoading.intersection(map.keys)
        let fresh = done.subtracting(finishedDownloads)
        if !fresh.isEmpty { finishedDownloads.formUnion(fresh); for id in fresh { downloadFinished(map[id]?.name ?? "", to: .steam(id)) } }
        // A game that crashes at once is gone before the next look: it counts as started and ended all the same.
        let brief = games.compactMap { g -> (Game.ID, Int, Date)? in
            guard let app = g.steamAppID, !look.running.contains(app), !steamRunning.contains(app), let asked = steamStarts[g.id], let began = look.past[app],
                  began > asked.addingTimeInterval(-1) else { return nil }
            return (g.id, app, began)
        }
        if !brief.isEmpty {
            follow(running: look.running.union(brief.map(\.1)))
            for (id, _, began) in brief where startedAt[id] != nil { startedAt[id] = began }
        }
        follow(running: look.running)
        if steamOpen != look.steamAlive { steamOpen = look.steamAlive }
        if steamSettingUp != look.settingUp { steamSettingUp = look.settingUp }
        // On a slow connection the setup takes longer than a request stays fresh.
        if look.settingUp, steamAsked.timeIntervalSinceNow > -900 { steamAsked = now }
        guard !closingSteam else { return false }
        for id in look.blackWindow { await restartSteam(in: id) }
        // Once, and only while a game waits for it: Steam in the background may just be offline.
        for id in look.stuck where !steamStarts.isEmpty && steamUnstuck.insert(id).inserted { await restartSteam(in: id) }
        await addInstalledGames()
        await endHeadStart()
        // A game that waits is followed even when Steam is gone: else nobody would ever call the start off.
        return look.steamAlive || now < steamExpected || !steamStarts.isEmpty || list.contains { $0.stage != .paused }
    }

    /// Starts Steam quietly, so the first game does not have to wait for it (setting, off by default:
    /// Steam then shows the account as online and may load updates).
    /// `only`: these were closed for a game and go on with their downloads.
    func prestartSteam(only: Set<Bottle.ID>? = nil) async {
        guard !closingSteam, only != nil || Preferences.steamHead == .always && !PowerState.current.saveEnergy else { return }
        let found = bottles.filter { SteamLocal.hasSteam($0) && only?.contains($0.id) != false }
        for b in only == nil ? Array(found.prefix(1)) : found { _ = await startSteamQuietly(in: b, for: nil) }
    }

    /// Said only when nobody looks at Medium.
    func downloadFinished(_ name: String, to goal: Notices.Goal) {
        guard !NSApp.isActive, !name.isEmpty else { return }
        Task { await Notices.send("download-\(name)", L("\(name) ist fertig"), L("Du kannst sofort spielen."), to: goal) }
    }

    /// Steam has no switch for this from outside: its client closes, and goes on where it was.
    func holdSteamDownloads() {
        guard usesRosetta, steamRunning.isEmpty, launching.isEmpty else { return }
        for b in bottles where SteamLocal.hasSteam(b) { Task { await quitSteam(in: b) } }
    }
    func resumeSteamDownload(_ d: SteamDownload) async {
        guard let b = bottle(d.bottleID) else { return }
        // Steam that runs and still waits was paused in its own window.
        if await Task.detached(operation: { RosettaRuntime.steamStart(in: b) }).value != nil { await openSteamURL("steam://open/downloads", in: b) }
        else { await prestartSteam(only: [b.id]) }
    }

    /// The user looks at a game they may start any moment: what it runs on starts now. Nothing on battery while saving
    /// energy, and Steam goes again when no game follows (`endHeadStart`).
    func headStart(_ id: Game.ID) async {
        guard !closingSteam, Preferences.steamHead != .never, !PowerState.current.saveEnergy, usesRosetta, rosetta.isReady, !rosetta.needsUpdate,
              !anyGameRunning, launching.isEmpty, warming.insert(id).inserted else { return }
        defer { warming.remove(id) }
        guard let g = games.first(where: { $0.id == id }), !g.isMacProgram, let b = bottle(g.bottleID), lock(entry(g)) == nil else { return }
        if let app = g.steamAppID {
            guard steamInstalled[app] != nil, SteamLocal.isSignedIn(b), await startSteamQuietly(in: b, for: g) else { return }
            // One at a time: the Steam of another bottle that waited goes again.
            if let old = headStarted, old.bottle != b.id, let o = bottle(old.bottle) { Task { await quitSteam(in: o) } }
            headStarted = (b.id, .now, ProfileEnvironment.rosetta(g.profile, power: .current))
        } else {
            guard FileManager.default.fileExists(atPath: g.exePath) else { return }
            await Task.detached(priority: .utility) { await RosettaRuntime.wake(b) }.value
        }
    }

    /// Steam that came for a game nobody started: gone after a quarter of an hour, or with Medium.
    private func endHeadStart() async {
        guard let h = headStarted, let b = bottle(h.bottle) else { return }
        if anyGameRunning || !launching.isEmpty || !steamDownloads.isEmpty || steamRequest[h.bottle] != ["-silent"] { headStarted = nil; return }
        guard h.at.timeIntervalSinceNow < -900 else { return }
        headStarted = nil
        // Someone may have opened Steam's own window meanwhile.
        guard await Task.detached(operation: { !RosettaRuntime.showsWindow(in: b) }).value, launching.isEmpty else { return }
        await quitSteam(in: b)
    }

    /// Medium quits while Steam may stay (setting): Steam that only waited for a game goes all the same.
    func leaveHeadStart() {
        guard let h = headStarted, let b = bottle(h.bottle), !anyGameRunning, launching.isEmpty, steamDownloads.isEmpty,
              steamRequest[h.bottle] == ["-silent"], !RosettaRuntime.showsWindow(in: b) else { return }
        try? RosettaRuntime.process([SteamLocal.steamExe(in: b).path, "-shutdown"], bottle: b, cwd: SteamLocal.steamRoot(in: b)).run()
    }

    /// `game`: its settings go into Steam's environment, which every game Steam starts inherits.
    private func startSteamQuietly(in b: Bottle, for game: Game?) async -> Bool {
        await steamGone(in: b.id)
        guard usesRosetta, rosetta.isReady, !rosetta.needsUpdate, launching.isEmpty,
              await Task.detached(operation: { RosettaRuntime.steamStart(in: b) }).value == nil else { return false }
        do {
            try await RosettaRuntime.prepareBottle(b)
            try await fetchSteamClient(in: b)
            let args = try RosettaRuntime.steamArguments(preparing: b)
            await care.freed()
            if let game { try await RosettaRuntime.applyRetina(game.profile.retina && !PowerState.current.saveEnergy, bottle: b) }
            guard launching.isEmpty, !closingSteam else { return false }   // a game was started meanwhile and brings Steam along
            steamRequest[b.id] = ["-silent"]
            let p = RosettaRuntime.process([SteamLocal.steamExe(in: b).path] + args + ["-silent"], bottle: b, cwd: SteamLocal.steamRoot(in: b))
            let profile = game?.profile ?? GameProfile(), power = PowerState.current
            if game != nil { p.environment?.merge(ProfileEnvironment.rosetta(profile, power: power)) { $1 } }
            SessionStore.steamStarted(with: SessionSettings(fpsLimit: 0, metalFX: game != nil && profile.metalFXUpscaling, retina: false), bottle: b)
            try p.run()
            watchSteam(expecting: 60)
            return true
        } catch { return false }   // only a head start: the game's own launch reports what is wrong
    }

    /// Steam brought its own window helper back (first start or client update). Puts Medium's in
    /// place, which takes a new start; Steam then gets its last request again.
    private func restartSteam(in id: Bottle.ID) async {
        guard usesRosetta, steamRunning.isEmpty, steamDownloads.allSatisfy({ $0.stage != .downloading }),
              steamSwapped.timeIntervalSinceNow < -300, let b = bottle(id) else { return }
        steamSwapped = .now
        guard await quitSteam(in: b), !closingSteam else { return }
        // Only what was asked just now: a link from an hour ago must not open again.
        let request = steamAsked.timeIntervalSinceNow > -900 ? steamRequest[id] : nil
        do {
            try await fetchSteamClient(in: b)
            let args = try RosettaRuntime.steamArguments(preparing: b)
            try RosettaRuntime.process([SteamLocal.steamExe(in: b).path] + args + (request ?? ["-silent"]),
                                       bottle: b, cwd: SteamLocal.steamRoot(in: b)).run()
        } catch { lastError = error.localizedDescription }
    }

    /// Finished Steam games join the library by themselves, once: what the user removes stays out
    /// until it is installed again.
    private func addInstalledGames() async {
        let key = "steamAutoAdded"
        var known = Set(UserDefaults.standard.array(forKey: key) as? [Int] ?? [])
        let before = known
        known.formIntersection(Set(steamInstalled.keys).union(steamDownloads.map(\.appID)))
        for app in steamInstalled.values where !known.contains(app.appID) {
            known.insert(app.appID)
            _ = await importSteamGame(steamApp(app.appID) ?? SteamApp(appID: app.appID, name: app.name))
        }
        if known != before { UserDefaults.standard.set(Array(known), forKey: key) }
        // Entries added by older versions in the middle of a download know no program.
        // Results of older rules are read again; the program, the settings and the arguments stay.
        for g in games where g.analysis?.rules != ExeAnalysis.currentRules && !rescanned.contains(g.id) {
            guard let id = g.steamAppID, let inst = steamInstalled[id] else { continue }
            if g.analysis != nil {
                rescanned.insert(g.id)
                let exe = URL(filePath: g.exePath), root = inst.installDir
                if let a = await Task.detached(priority: .utility, operation: { PEReader.analyzeFolder(exe: exe, root: root) }).value { modify(g.id) { $0.analysis = a } }
                continue
            }
            guard g.exePath == inst.installDir.path else { continue }
            rescanned.insert(g.id)
            let (exe, analysis) = await Self.scan(inst)
            if let exe { modify(g.id) { $0.exePath = exe.path; $0.analysis = analysis } }
        }
    }
}
