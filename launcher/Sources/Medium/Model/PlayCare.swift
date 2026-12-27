import AppKit
import Foundation
import IOKit

/// What Medium looks after by itself. All on unless switched off under Settings → Performance.
extension Preferences {
    enum Care: String, CaseIterable {
        case heat = "careHeat", way = "careWay", repair = "careRepair", screens = "careScreens", updates = "careUpdates", controls = "careControls"
        var isOn: Bool { UserDefaults.standard.object(forKey: rawValue) as? Bool ?? true }
    }

    /// What wins when a game cannot be both.
    enum Sharpness: String, CaseIterable { case off, smooth, sharp }
    static var sharpness: Sharpness { UserDefaults.standard.string(forKey: Key.sharpness).flatMap(Sharpness.init) ?? .smooth }
}

extension Preferences.Key {
    static let sharpness = "careSharpness"
}

/// Lowers the frame limit step by step while the Mac is hot, and raises it again once it has cooled down.
struct HeatGuard: Equatable {
    /// nil = nothing to do.
    private(set) var limit: Int?
    private var changed = Date.distantPast
    /// Longer each time it gets hot again soon after, so it does not swing back and forth; after a long cool stretch it starts over.
    private var patience: TimeInterval = 180

    /// Serious heat only takes what lies above this: macOS slows the chips itself when it must. Below it only at the critical level.
    static let floor = 55

    /// `base`: what the game may do anyway, 0 = no limit. Returns whether the limit changed.
    mutating func step(_ heat: ProcessInfo.ThermalState, base: Int, limits: [Int], now: Date = .now) -> Bool {
        let steps = limits.filter { $0 > 0 }.sorted(), at = limit ?? (base > 0 ? base : (steps.last ?? 60) + 1), before = limit
        switch heat {
        case .critical:
            if let low = steps.first, low < at { limit = low; changed = now }
        case .serious:
            // Heat takes a while to follow: a minute between two steps.
            if limit == nil || now.timeIntervalSince(changed) >= 60, let next = steps.last(where: { $0 < at && $0 >= Self.floor }) {
                if limit == nil, changed != .distantPast { patience = now.timeIntervalSince(changed) > 1800 ? 180 : min(patience * 2, 720) }
                limit = next; changed = now
            }
        case .nominal:
            guard limit != nil, now.timeIntervalSince(changed) >= patience else { break }
            let next = steps.first { $0 > at }
            limit = next.flatMap { base > 0 && $0 >= base || $0 == steps.last && base == 0 ? nil : $0 }
            changed = now
        default: break   // warm: stay as it is
        }
        return limit != before
    }
}

/// Watches over a running game: the frame limit follows heat, power and screen while it plays, and nothing
/// else of Medium's takes the network or the disk meanwhile.
@MainActor final class PlayCare {
    private struct Round {
        let id = UUID()
        var bottle: Bottle
        /// What DXMT was started with; it can only be lowered from there.
        var started: Int
        var heat = HeatGuard()
        var written = 0
        /// What stands in the file: see `ProfileEnvironment.loose`.
        var file = 0
        var programs: Set<String> = []
    }
    private var rounds: [Game.ID: Round] = [:]
    private var task: Task<Void, Never>?
    /// Bottles whose Steam was closed to free the way.
    private var quietSteam: Set<Bottle.ID> = []

    // MARK: The live limit (rosetta/winemac, patch 0005)

    private nonisolated static func file(_ exe: String, _ bottle: Bottle) -> URL { bottle.prefixURL.appending(path: "drive_c/medium/limit/\(exe)") }

    private nonisolated static func write(_ limit: Int, for exes: Set<String>, in bottle: Bottle) {
        for exe in exes {
            let url = file(exe, bottle)
            if limit == 0 { try? FileManager.default.removeItem(at: url); continue }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("\(limit)\n".utf8).write(to: url, options: .atomic)
        }
    }

    /// Frames in step with the display, or not: read by the driver at the start and once a second (patch 0007).
    nonisolated static func writeStep(_ p: GameProfile, for exes: Set<String>, in bottle: Bottle) {
        for exe in exes {
            let url = bottle.prefixURL.appending(path: "drive_c/medium/sync/\(exe)")
            guard p.outOfStep == true else { try? FileManager.default.removeItem(at: url); continue }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("0\n".utf8).write(to: url, options: .atomic)
        }
    }

    /// Before a launch: energy saving is a live limit, so it can go again when the Mac is plugged in.
    func begin(_ game: Game, bottle: Bottle, power: PowerState) async {
        var r = Round(bottle: bottle, started: game.profile.fpsLimit)
        r.programs = [game.exeName]
        r.written = Self.target(base: r.started, heat: nil, power: power, screen: nil)
        let (n, p) = (ProfileEnvironment.loose(r.written, step: SessionSettings.step(game.profile) == true, hz: power.displayMaxFPS), r.programs)
        // What an earlier run left there, should Medium have ended before the game: its programs may have other names than the one started.
        let others = Set(rounds.filter { $0.key != game.id && $0.value.bottle.id == bottle.id }.flatMap { $0.value.programs })
        await Task.detached {
            let dir = Self.file("", bottle)
            let old = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            Self.write(0, for: Set(old).subtracting(others), in: bottle)
            Self.write(n, for: p, in: bottle)
            Self.writeStep(game.profile, for: p, in: bottle)
        }.value
        r.file = n
        rounds[game.id] = r
    }

    /// The lowest of all that apply; 0 = the game's own limit is enough.
    nonisolated static func target(base: Int, heat: Int?, power: PowerState, screen: Int?) -> Int {
        let all = [heat, power.saveEnergy ? power.batteryFPSLimit : nil, screen].compactMap { $0 }.filter { $0 > 0 }
        guard let low = all.min(), base == 0 || low < base else { return 0 }
        return low
    }

    /// The user chose another limit while playing (quick menu).
    func userLimit(_ n: Int, for id: Game.ID) { chosen[id] = n; Task { await look() } }
    private var chosen: [Game.ID: Int] = [:]
    func limit(of id: Game.ID) -> Int { rounds[id].map { $0.written > 0 ? $0.written : $0.started } ?? 0 }

    // MARK: While something runs

    private weak var store: LibraryStore?

    func update(_ store: LibraryStore) {
        self.store = store
        guard store.anyGameRunning else { task?.cancel(); task = nil; end(store); return }
        guard task == nil else { return }
        makeWay(store)
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.look()
                do { try await Task.sleep(for: .seconds(15), tolerance: .seconds(5)) } catch { return }
            }
        }
    }

    /// Also called when the thermal state, the power source or the screen changes.
    func look() async {
        // One at a time: a second one that began in between wrote old values over new ones.
        guard !looking else { lookAgain = true; return }
        looking = true
        repeat { lookAgain = false; await lookOnce() } while lookAgain
        looking = false
    }
    private var looking = false, lookAgain = false

    private func lookOnce() async {
        guard let store, store.usesRosetta, RosettaRuntime.hasLiveLimit else { return }
        let power = PowerState.current, heat = ProcessInfo.processInfo.thermalState, limits = Preferences.fpsChoices(on: .main)
        for (id, var r) in rounds where store.isRunning(id) {
            guard let g = store.games.first(where: { $0.id == id }), !g.isMacProgram else { continue }
            let screen = Preferences.Care.screens.isOn && g.screen != nil && g.screen != Self.screen ? g.screens[Self.screen]?.fpsLimit : nil
            if Preferences.Care.heat.isOn {
                if r.heat.step(heat, base: r.started, limits: limits), let n = r.heat.limit { store.cooled[id] = min(store.cooled[id] ?? n, n) }
            } else { r.heat = HeatGuard() }
            let folder = g.steamAppID.flatMap { store.steamInstalled[$0]?.installDir } ?? URL(filePath: g.exePath).deletingLastPathComponent()
            var n = Self.target(base: r.started, heat: r.heat.limit, power: power, screen: screen)
            if let mine = chosen[id] { n = [n, mine].filter { $0 > 0 }.min() ?? 0; if r.started > 0, n >= r.started { n = 0 } }
            let loose = ProfileEnvironment.loose(n, step: SessionSettings.step(g.profile) == true, hz: power.displayMaxFPS)
            let (b, known, before, now, others) = (r.bottle, r.programs, r.file, loose, store.otherPrograms(than: g))
            // The program that draws is not always the one that was started (launchers).
            let programs = await Task.detached(priority: .utility) { () -> Set<String> in
                let all = known.union(WindowsProcess.belonging(to: folder, exe: g.exeName, others: others, in: WindowsProcess.all(in: b)).map(\.exeName))
                if now != before || all != known { Self.write(now, for: all, in: b) }
                Self.writeStep(g.profile, for: all, in: b)
                return all
            }.value
            if n != r.written { SessionStore.forget(g, bottle: b) }   // a round with two limits says nothing about either
            r.programs = programs; r.written = n; r.file = loose
            if rounds[id]?.id == r.id { rounds[id] = r }
        }
    }

    /// Medium ends while a game goes on: nobody would lift the limit again. Only what the user chose stays.
    func letGo() {
        for (id, r) in rounds where r.written > 0 {
            let mine = chosen[id] ?? 0
            Self.write(mine > 0 && (r.started == 0 || mine < r.started) ? mine : 0, for: r.programs, in: r.bottle)
        }
        // The running game has read this file already; one started from Steam's own window later must not take it over.
        for b in Dictionary(grouping: rounds.values, by: \.bottle.id).values.compactMap(\.first?.bottle) { Self.freeConfig(b) }
    }

    private nonisolated static func freeConfig(_ b: Bottle) {
        try? ProfileEnvironment.writeDXMTConfig(GameProfile(), power: PowerState(onBattery: false, lowPowerMode: false, displayMaxFPS: 60), in: b)
    }

    private var freeing: Task<Void, Never>?
    /// Waited for before a start sets Retina, so that the end of the last game cannot undo it.
    func freed() async { await freeing?.value }

    private func end(_ store: LibraryStore) {
        let old = rounds.filter { !store.launching.contains($0.key) }
        for id in old.keys { rounds[id] = nil; chosen[id] = nil }
        // A game started in Steam's own window reads the same file: the last game's limit is not its business.
        let busy = Set(rounds.values.map(\.bottle.id)).union(store.games.filter { store.launching.contains($0.id) }.map(\.bottleID))
        if !old.isEmpty {
            let before = freeing
            freeing = Task.detached(priority: .utility) {
                await before?.value
                for r in old.values {
                    Self.write(0, for: r.programs, in: r.bottle)
                    guard !busy.contains(r.bottle.id) else { continue }
                    Self.freeConfig(r.bottle)
                    // Retina is a value of the bottle: it would stay for the next game too.
                    try? await RosettaRuntime.applyRetina(false, bottle: r.bottle)
                }
            }
        }
        let again = quietSteam
        quietSteam = []
        if !again.isEmpty { Task { await store.prestartSteam(only: again) } }
    }

    // MARK: Clear the way

    /// Steam holds its own while one of its games runs; for others its client is closed.
    private func makeWay(_ store: LibraryStore) {
        guard Preferences.Care.way.isOn else { return }
        guard store.usesRosetta, store.steamRunning.isEmpty, store.launching.allSatisfy(store.isRunning), store.steamDownloads.contains(where: { $0.stage == .downloading }) else { return }
        let loading = Set(store.steamDownloads.filter { $0.stage == .downloading }.map(\.bottleID))
        for b in store.bottles where loading.contains(b.id) {
            quietSteam.insert(b.id)
            Task { if await !store.quitSteam(in: b) { self.quietSteam.remove(b.id) } }
        }
    }

    // MARK: Screens and mice

    /// The name macOS gives the screen Medium is on.
    static var screen: String { NSScreen.main?.localizedName ?? "" }

    /// A real mouse, not a trackpad or a virtual device.
    static var hasMouse: Bool {
        var devices: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &devices) == KERN_SUCCESS else { return true }
        defer { IOObjectRelease(devices) }
        while case let d = IOIteratorNext(devices), d != 0 {
            defer { IOObjectRelease(d) }
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(d, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard value("PrimaryUsagePage") as? Int == 1, value("PrimaryUsage") as? Int == 2, value("Built-In") as? Bool != true,
                  ["USB", "Bluetooth", "Bluetooth Low Energy"].contains(value("Transport") as? String ?? "") else { continue }
            if (value("Product") as? String ?? "").localizedCaseInsensitiveContains("trackpad") { continue }
            return true
        }
        return false
    }

}

/// What a game remembers for one screen.
struct ScreenSettings: Codable, Hashable {
    var fpsLimit = 0
    var metalFX = false
    var retina = false
    var tuning: AutoTune?
}

extension Game {
    /// Takes over the settings of the screen in use and keeps those of the last one.
    mutating func fit(screen now: String) {
        guard !now.isEmpty, screen != now else { return }
        if let old = screen {
            screens[old] = ScreenSettings(fpsLimit: profile.fpsLimit, metalFX: profile.metalFXUpscaling, retina: profile.retina, tuning: tuning)
            if let s = screens[now] {
                profile.fpsLimit = s.fpsLimit; profile.metalFXUpscaling = s.metalFX; profile.retina = s.retina; tuning = s.tuning
            } else if tuning?.state == .done { tuning = AutoTune() }   // another screen, another search
        }
        screen = now
    }
}

/// Notices when a game runs worse since its last update.
enum UpdateWatch {
    /// The build that made it worse. Compares rounds with the same settings on the same screen only.
    static func worse(_ sessions: [PlaySession]) -> String? {
        guard let new = sessions.last?.build, let old = sessions.last(where: { $0.build != nil && $0.build != new })?.build else { return nil }
        struct Total { var seconds = 0.0, stutters = 0.0, low = 0.0 }
        struct Key: Hashable { var settings: SessionSettings; var screen: String? }
        func totals(_ build: String) -> [Key: Total] {
            var out: [Key: Total] = [:]
            for s in sessions where s.build == build {
                guard let k = s.settings.map({ Key(settings: $0, screen: s.screen) }) else { continue }
                out[k, default: Total()].seconds += s.seconds
                out[k]!.stutters += Double(s.stutters); out[k]!.low += s.onePercentLow * s.seconds
            }
            return out.filter { $0.value.seconds >= SettingsComparison.minimumSeconds }
        }
        let before = totals(old)
        for (k, n) in totals(new) {
            guard let b = before[k] else { continue }
            let x = n.stutters / (n.seconds / 60), y = b.stutters / (b.seconds / 60)
            if x >= y + 1.5, x >= y * 1.5 { return new }
            if n.low / n.seconds < b.low / b.seconds * 0.75 { return new }
        }
        return nil
    }
}

/// What Medium did about a crash, with the way back.
struct Repair: Equatable {
    var text: String
    /// The game's settings before; nil when none were changed.
    var before: Game?
}

extension Diagnosis.Fix {
    /// Only what needs nobody, deletes nothing and can be taken back.
    var isSafe: Bool {
        switch self { case .installRuntimes, .useDirect3D11, .resetSettings, .restartWindows, .repairBottle: true; default: false }
    }
    var done: String {
        switch self {
        case .installRuntimes: L("Dem Spiel fehlte ein Teil von Microsoft. Medium hat ihn installiert und das Spiel noch einmal gestartet.")
        case .useDirect3D11: L("Das Spiel ist abgestürzt. Medium startet es jetzt mit Direct3D 11.")
        case .resetSettings: L("Das Spiel ist abgestürzt. Medium hat seine Einstellungen zurückgesetzt und es noch einmal gestartet.")
        case .restartWindows: L("Medium hat Windows neu gestartet und das Spiel noch einmal geöffnet.")
        case .repairBottle: L("Medium hat die Windows-Umgebung repariert und das Spiel noch einmal gestartet.")
        default: ""
        }
    }
}

extension LibraryStore {
    /// After a crash at the start. Once per game until it has run properly. Returns whether it starts again.
    func repair(_ id: Game.ID) async -> Bool {
        guard Preferences.Care.repair.isOn, usesRosetta, let g = games.first(where: { $0.id == id }), let fix = diagnoses[id]?.fix, fix.isSafe,
              !mended.contains(id), games.allSatisfy({ $0.id == id || !isRunning($0.id) }) else { return false }
        mended.insert(id)
        Trail.step(.repairs)
        diagnoses[id] = nil
        repairs[id] = Repair(text: fix.done, before: fix == .useDirect3D11 || fix == .resetSettings ? g : nil)
        lastError = nil
        await apply(fix, to: id)
        if lastError != nil { repairs[id] = nil; return false }
        return true
    }

    func undoRepair(_ id: Game.ID) {
        if let old = repairs[id]?.before { modify(id) { $0.profile = old.profile; $0.arguments = old.arguments } }
        repairs[id] = nil
    }

    /// The build a game is at: Steam's number, or when its program was last written.
    func build(of g: Game) -> String? {
        if let id = g.steamAppID { return steamInstalled[id]?.build }
        return (try? URL(filePath: g.exePath).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            .map { String(Int($0.timeIntervalSince1970)) }
    }

    /// After a round has been read: tell once per build, and look for the best settings anew.
    func watchUpdate(_ id: Game.ID) {
        guard Preferences.Care.updates.isOn, let g = games.first(where: { $0.id == id }), let bad = UpdateWatch.worse(sessions[id] ?? []), g.watched != bad else { return }
        modify(id) { g in
            g.watched = bad
            if g.tuning != nil, g.tuning?.state != .off { g.tuning = AutoTune(build: bad) }
        }
        Task { await Notices.send("update-\(id)", g.name, L("Seit dem letzten Update läuft es unruhiger. Medium sucht neue Einstellungen."), to: .game(id)) }
    }
}
