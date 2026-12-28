import Foundation

/// Games Medium did not start in this session, or whose first program left while the game goes on.
extension LibraryStore {
    /// After a restart of Medium: what still runs counts as running again, with its stop button and its play time.
    func adoptRunningGames() async {
        for (id, since) in await stillRunning(games.filter { (usesRosetta || $0.isMacProgram) && $0.steamAppID == nil && !isRunning($0.id) }) { adopt(id, since: since) }
    }

    /// Whether programs of these games run, and since when. Steam's own games are known from Steam's log.
    func stillRunning(_ list: [Game]) async -> [Game.ID: Date] {
        let mac = Dictionary(list.filter(\.isMacProgram).compactMap { g in
            let all = MacPrograms.running(g)
            return all.isEmpty ? nil : (g.id, all.compactMap(\.launchDate).min() ?? .now)
        }, uniquingKeysWith: { a, _ in a })
        let asked = list.filter { !$0.isMacProgram }.compactMap { g in bottle(g.bottleID).map { (g, $0, otherPrograms(than: g)) } }
        guard !asked.isEmpty else { return mac }
        let windows = await Task.detached(priority: .utility) { () -> [Game.ID: Date] in
            let all = WindowsProcess.all().filter { !$0.isService }
            guard !all.isEmpty else { return [:] }
            var out: [Game.ID: Date] = [:]
            for (g, b, others) in asked {
                let prefix = b.prefixURL.standardizedFileURL.path
                let mine = all.filter { URL(filePath: $0.prefix).standardizedFileURL.path == prefix }
                let folder = URL(filePath: g.exePath).deletingLastPathComponent()
                // Windows' own folder holds more than one program.
                let found = folder.path.lowercased().contains("/drive_c/windows") ? mine.filter { $0.exeName == g.exeName.lowercased() }
                    : WindowsProcess.belonging(to: folder, exe: g.exeName, others: others, in: mine)
                if let t = found.map(\.started).min() { out[g.id] = t }
            }
            return out
        }.value
        return mac.merging(windows) { a, _ in a }
    }

    /// Programs of the other games in the same bottle: a folder can hold more than one game.
    func otherPrograms(than g: Game) -> [URL] {
        games.filter { $0.id != g.id && !$0.isMacProgram && $0.bottleID == g.bottleID && !$0.exePath.isEmpty }.map { URL(filePath: $0.exePath) }
    }

    func adopt(_ id: Game.ID, since: Date) {
        guard adopted[id] == nil, running[id] == nil else { return }
        adopted[id] = since
        noteStart(id, since: since)
        guard adoptWatch == nil else { return }
        adoptWatch = Task { [weak self] in
            while !Task.isCancelled, let self, !adopted.isEmpty {
                do { try await Task.sleep(for: .seconds(4), tolerance: .seconds(1)) } catch { break }
                let asked = Set(adopted.keys)   // another one may join while this looks
                let there = await stillRunning(games.filter { asked.contains($0.id) })
                for id in asked.subtracting(there.keys) where adopted[id] != nil { adopted[id] = nil; await adoptedEnded(id) }
            }
            self?.adoptWatch = nil
        }
    }

    // MARK: A start that takes too long

    /// Gives up on a start. Steam goes again when it only came for this game; otherwise the game is ended should it still come.
    func cancelStart(_ id: Game.ID) {
        guard launching.contains(id), let g = games.first(where: { $0.id == id }) else { return }
        launching.remove(id); slowStarts.remove(id); Timing.forget(id)
        let asked = steamStarts.removeValue(forKey: id) != nil
        guard asked, usesRosetta, let b = bottle(g.bottleID) else { return }
        cancelled[id] = .now
        steamRequest[b.id] = nil
        guard steamRunning.isEmpty, steamDownloads.isEmpty, launching.isEmpty, !steamSettingUp else { return }   // cut off, Steam would have to fetch its files again
        Task { await quitSteam(in: b) }
    }

    func showSteam(for id: Game.ID) async {
        guard let b = games.first(where: { $0.id == id }).flatMap({ bottle($0.bottleID) }) else { return }
        let wanted = steamRequest[b.id]
        await openSteamURL("steam://open/main", in: b)
        steamRequest[b.id] = wanted   // a restart of Steam still brings the game
    }

    // MARK: Installers

    /// Runs a Windows installer in a bottle and gives the programs that were not there before, the likeliest first.
    func runInstaller(_ file: URL, in id: Bottle.ID) async throws -> [URL] {
        guard let b = bottle(id) else { throw InstallerError(text: L("Die Flasche dieses Spiels fehlt.")) }
        guard canRunWindows else { throw RosettaError.notInstalled }
        if usesRosetta { try await RosettaRuntime.prepareBottle(b) }
        let before = await Task.detached { Self.programs(in: b) }.value
        let command = file.pathExtension.lowercased() == "msi" ? ["msiexec", "/i", file.path] : [file.path]
        let status = try await runWine(command, in: b)
        // Many installers hand over to a second program and leave.
        for _ in 0..<1800 {
            try Task.checkCancellation()
            let name = file.lastPathComponent.lowercased()
            let busy = await Task.detached { WindowsProcess.all(in: b).contains { p in
                p.exeName == name || p.exeName == "msiexec.exe" || p.exeName.hasSuffix(".tmp") || Self.isInstaller(p.exeName) } }.value
            if !busy { break }
            try await Task.sleep(for: .seconds(1))
        }
        let new = await Task.detached { Self.programs(in: b).subtracting(before) }.value
        if new.isEmpty, !Self.setupWorked(status) { throw InstallerError(text: L("Die Installation ist fehlgeschlagen (Status \(status)).")) }
        return PEReader.likely(Array(new), name: file.deletingPathExtension().lastPathComponent)
    }

    nonisolated static func isInstaller(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("setup") || n.contains("install")
    }

    /// 0, "restart needed" and "restart started" all mean that it worked.
    nonisolated static func setupWorked(_ status: Int32) -> Bool { [0, 194, 102].contains(status) }

    nonisolated static func programs(in b: Bottle) -> Set<URL> {
        let c = b.prefixURL.appending(path: "drive_c", directoryHint: .isDirectory)
        guard let e = FileManager.default.enumerator(at: c, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        var out: Set<URL> = []
        for case let u as URL in e {
            if e.level == 1, u.lastPathComponent.lowercased() == "windows" { e.skipDescendants(); continue }
            if e.level > 9 { e.skipDescendants(); continue }
            if u.pathExtension.lowercased() == "exe" { out.insert(u.standardizedFileURL) }
        }
        return out
    }

    // MARK: Mods after an update

    /// Steam brought a new version and the mods are not in again yet.
    func isUpdatedSinceMods(_ g: Game) -> Bool {
        guard let was = g.modsBuild, let now = g.steamAppID.flatMap({ steamInstalled[$0]?.build }) else { return false }
        return was != now
    }

    /// Steam's updates bring the game's own files back over a mod's. The mod goes in again, on top of the new ones.
    func renewMods() {
        for g in games {
            guard let app = g.steamAppID, let build = steamInstalled[app]?.build, g.modsBuild != build, !isRunning(g.id), download(for: app) == nil else { continue }
            guard g.modsBuild != nil, let f = modFolder(g) else { modify(g.id) { $0.modsBuild = build }; continue }
            guard modsTried[g.id] != build else { continue }   // under way, or told that it failed
            modsTried[g.id] = build
            Task {
                let r = await Task.detached { Result { try f.placeAgain() } }.value
                guard case .success(let n) = r else {
                    if case .failure(let e) = r { lastError = L("Die Mods von „\(g.name)“ konnten nach dem Update nicht wieder eingesetzt werden: \(e.localizedDescription)") }
                    return
                }
                modify(g.id) { $0.modsBuild = build }
                if n > 0 { await Notices.send("mods-\(g.id)", g.name, L("Das Spiel wurde aktualisiert. Medium hat deine Mods wieder eingesetzt."), to: .game(g.id)) }
            }
        }
    }
}

/// Why a Windows installer brought no game, in the user's words.
struct InstallerError: LocalizedError {
    var text: String
    var errorDescription: String? { text }
}
