import AppKit
import Foundation

/// Around playing: measured sessions, diagnosis and fixes, collections and covers.
extension LibraryStore {

    // MARK: Smoothness

    /// Before a Rosetta launch: collects finished logs, then notes the settings of this start.
    func prepareMeasuring(_ game: Game, bottle: Bottle) async {
        await prepareTrackpad(game, bottle: bottle)
        await collectSessions()
        if Preferences.Care.screens.isOn { modify(game.id) { $0.fit(screen: PlayCare.screen) } }
        let game = games.first { $0.id == game.id } ?? game   // the last round or the screen may have changed its limit
        let power = PowerState.current
        let about = SessionStore.About(build: build(of: game), screen: PlayCare.screen, game: game.id, saving: power.saveEnergy)
        let settings = SessionSettings(fpsLimit: ProfileEnvironment.frameCap(game.profile, power: power),
                                       metalFX: game.profile.metalFXUpscaling, retina: game.profile.retina && !power.saveEnergy, inStep: SessionSettings.step(game.profile))
        let enabled = Preferences.measuresSmoothness, steam = game.steamAppID != nil, alone = !anyGameRunning
        await Task.detached {
            let running = steam && RosettaRuntime.steamStart(in: bottle) != nil
            guard enabled || alone else { return }   // another game is still being measured
            SessionStore.prepare(game, bottle: bottle, enabled: enabled, settings: settings, steamRunning: running)
            if enabled { SessionStore.note(about, for: game, bottle: bottle) }
        }.value
    }

    func collectSessions() async {
        let (g, b) = (games, bottles)
        for id in await Task.detached(priority: .utility, operation: { SessionStore.collect(games: g, bottles: b) }).value {
            let before = Set((sessions[id] ?? []).map(\.date)), known = sessions[id] != nil
            let all = await Task.detached { SessionStore.load(id) }.value
            sessions[id] = all
            if let g = games.first(where: { $0.id == id }) {
                for s in known ? all.filter({ !before.contains($0.date) }) : all.suffix(1) { Reports.played(s, game: g, hot: ranHot.contains(id)) }
            }
            tune(id)
            watchUpdate(id)
        }
    }

    /// Reads every game's results once; a few small files.
    func loadSessions() async {
        let ids = games.map(\.id)
        let all = await Task.detached(priority: .utility) { ids.map { ($0, SessionStore.load($0)) } }.value
        for (id, s) in all where sessions[id] == nil && !s.isEmpty { sessions[id] = s }
        await collectSessions()
    }

    func use(_ s: SessionSettings, for id: Game.ID) {
        guard var g = games.first(where: { $0.id == id }) else { return }
        g.profile.fpsLimit = s.fpsLimit; g.profile.metalFXUpscaling = s.metalFX; g.profile.retina = s.retina
        g.tuning = AutoTune(state: .off)
        update(g)
    }

    // MARK: Trackpad

    /// The layout a game gets, `auto` turned into the one that fits what is known right now.
    func trackpad(for game: Game) -> TrackpadMode {
        // Without a mouse the layout that fits comes on by itself, unless the user ever decided about it.
        var mode = game.trackpad
        if Preferences.Care.controls.isOn, game.trackpadChosen != true, mode == TrackpadMode(),
           UserDefaults.standard.string(forKey: Preferences.Key.trackpad) == nil, TrackpadHardware.isPresent, !PlayCare.hasMouse { mode.preset = .auto }
        return mode.resolved(for: game, details: game.steamAppID.flatMap { steamDetails[$0] })
    }

    /// Before a Rosetta launch. The start never waits for Steam's store page: when that arrives later, the
    /// file is written again and the running game takes it over.
    func prepareTrackpad(_ game: Game, bottle: Bottle) async {
        await trackpad(for: game).writeAndWait(for: game.exeName, in: bottle)
        guard game.trackpad.preset == .auto || game.trackpadChosen != true, let app = game.steamAppID, steamDetails[app] == nil else { return }
        Task {
            guard await details(for: app) != nil else { return }
            writeTrackpad(game.id)
        }
    }

    /// Changes a game's trackpad, also while it runs.
    func setTrackpad(_ mode: TrackpadMode, for id: Game.ID) {
        modify(id) { $0.trackpad = mode; $0.trackpadChosen = true }
        writeTrackpad(id)
    }

    /// Settings → Trackpad → "apply to all games". Changes made for single games go.
    func applyTrackpadToAllGames() {
        let mode = TrackpadMode.standard
        var all = games
        for i in all.indices { all[i].trackpad = mode; all[i].trackpadChosen = nil }
        games = all
        save()
        for g in all { writeTrackpad(g.id) }
    }

    private func writeTrackpad(_ id: Game.ID) {
        guard usesRosetta, let game = games.first(where: { $0.id == id }), let bottle = bottle(game.bottleID) else { return }
        trackpad(for: game).write(for: game.exeName, in: bottle)
    }

    // MARK: Diagnosis

    /// Reads the last log. Without `asked`, only finds with a cause are shown.
    func diagnose(_ id: Game.ID, asked: Bool = false, exitCode: Int32? = nil) async {
        guard let game = games.first(where: { $0.id == id }), let bottle = bottle(game.bottleID) else { return }
        var roots = [URL(filePath: game.exePath).deletingLastPathComponent().appending(path: "_CommonRedist")]
        roots.append(SteamLocal.steamRoot(in: bottle).appending(path: "steamapps/common/Steamworks Shared/_CommonRedist"))
        if let dir = game.steamAppID.flatMap({ steamInstalled[$0]?.installDir }) { roots.append(dir.appending(path: "_CommonRedist")) }
        let ready = canRunWindows, url = logURL(game), from = logStart[id] ?? 0, code = exitCode ?? lastExit[id]
        let found = await Task.detached { () -> Diagnosis? in
            let free = try? Paths.support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
            return LogDoctor.diagnose(log: LogDoctor.tail(of: url, from: from),
                                      .init(game: game, exeExists: FileManager.default.fileExists(atPath: game.exePath), runtimeReady: ready,
                                            redistributables: LogDoctor.redistributables(in: roots), freeBytes: free ?? .max, exitCode: code))
        }.value
        diagnoses[id] = found ?? (asked ? Diagnosis(text: L("Im Protokoll des letzten Starts steht kein bekanntes Problem."), fix: nil) : nil)
    }

    /// Carries out a fix. `.chooseProgram` needs a file from the user, see `relocate`.
    func apply(_ fix: Diagnosis.Fix, to id: Game.ID) async {
        guard let game = games.first(where: { $0.id == id }), let bottle = bottle(game.bottleID), !fixing.contains(id) else { return }
        fixing.insert(id)
        defer { fixing.remove(id) }
        do {
            switch fix {
            case .installRuntimes(let installers):
                for i in installers {
                    let status = try await runWine([i.path] + LogDoctor.silentArguments(for: i), in: bottle)
                    // 3010 (low byte 194): installed, wants a restart. 1638 (102): a newer one is there.
                    guard [0, 194, 102].contains(status) else {
                        lastError = L("Die Installation ist fehlgeschlagen (Status \(status)).")
                        Reports.problem(.parts, game: game, code: status)
                        return
                    }
                }
                play(id)
            case .website(let url): NSWorkspace.shared.open(url)
            case .useDirect3D11:
                modify(id) { $0.arguments = ($0.arguments + " -dx11").trimmingCharacters(in: .whitespaces) }
                play(id)
            case .resetSettings:
                modify(id) {
                    $0.profile.metalFXUpscaling = false; $0.profile.metalHUD = false; $0.profile.retina = false; $0.profile.outOfStep = nil
                    $0.arguments = ""
                }
                play(id)
            case .verifyFiles(let app):
                diagnoses[id] = nil
                await validateSteamGame(app)
            case .restartWindows:
                // This ends everything in the bottle.
                guard !games.contains(where: { $0.id != id && $0.bottleID == bottle.id && isRunning($0.id) }) else { throw RosettaError.inUse }
                if usesRosetta, await !Task.detached(operation: { await RosettaRuntime.stopAllAndWait(in: bottle) }).value {
                    throw RosettaError.inUse
                }
                play(id)
            case .repairBottle:
                _ = try await runWine(["wineboot", "-u"], in: bottle)
                play(id)
            case .installRuntime, .chooseProgram: break
            }
        } catch { lastError = error.localizedDescription }
    }

    /// The user found the game's program again.
    func relocate(_ id: Game.ID, to exe: URL) {
        guard var g = games.first(where: { $0.id == id }) else { return }
        g.exePath = exe.path; g.lastResult = nil; g.analysis = nil
        diagnoses[id] = nil
        update(g)
        Task {   // what the program needs decides the settings and the advice
            if let a = await Task.detached(priority: .utility, operation: { PEReader.analyzeFolder(exe: exe, root: exe.deletingLastPathComponent()) }).value,
               games.first(where: { $0.id == id })?.exePath == exe.path { modify(id) { $0.analysis = a } }
        }
    }

    // MARK: Collections

    func games(in id: GameCollection.ID) -> [Game] {
        guard let c = collections.first(where: { $0.id == id }) else { return [] }
        guard let rule = c.rule else { return games.filter { c.gameIDs.contains($0.id) } }
        let counted = countedMinutes
        return games.filter { g in
            let steam = g.steamAppID.flatMap { app in steamOwned.first { $0.appID == app } }
            return rule.matches(lastPlayed: [g.lastPlayed, steam?.lastPlayed].compactMap { $0 }.max(),
                                minutes: [steam?.playtimeMinutes, counted[entry(g).playKey]].compactMap { $0 }.max(), lastSession: sessions[g.id]?.last)
        }
    }

    @discardableResult
    func addCollection(name: String, rule: CollectionRule?, with first: CatalogEntry? = nil) -> GameCollection.ID {
        let c = GameCollection(name: name, rule: rule)
        collections.append(c)
        if let first { toggle(first, in: c.id) }
        save()
        return c.id
    }

    func renameCollection(_ id: GameCollection.ID, to name: String) {
        guard let i = collections.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        collections[i].name = name
        save()
    }

    /// Only the group goes; its games stay in the library.
    func removeCollection(_ id: GameCollection.ID) {
        collections.removeAll { $0.id == id }
        save()
    }

    func toggle(_ game: Game.ID, in id: GameCollection.ID) {
        guard let i = collections.firstIndex(where: { $0.id == id }), collections[i].rule == nil else { return }
        collections[i].gameIDs.formSymmetricDifference([game])
        save()
    }

    // MARK: Covers

    /// nil puts Steam's art (or the plain tile) back.
    func setCover(_ picture: URL?, for id: Game.ID) {
        Task {
            do {
                let new = try await Task.detached(priority: .userInitiated) { try picture.map(CoverStore.add) }.value
                wear(new, on: id)
            } catch { lastError = L("Das Bild konnte nicht gelesen werden.") }
        }
    }

    /// Everything the user has can wear a picture of theirs.
    func takesCover(_ e: CatalogEntry) -> Bool { e.gameID != nil || e.appID.flatMap(steamApp) != nil }
    func wear(_ cover: String?, on e: CatalogEntry) {
        if let id = e.gameID { return wear(cover, on: id) }
        guard let app = e.appID else { return CoverStore.remove(cover) }
        if let g = games.first(where: { $0.steamAppID == app }) { return wear(cover, on: g.id) }   // installed in the meantime
        let old = steamCovers["\(app)"]
        steamCovers["\(app)"] = cover
        CoverStore.remove(old)
    }
    /// The same with Medium's own copy, made already.
    func wear(_ cover: String?, on id: Game.ID) {
        guard let old = games.first(where: { $0.id == id }) else { return CoverStore.remove(cover) }
        modify(id) { $0.cover = cover }
        CoverStore.remove(old.cover)
    }
}
