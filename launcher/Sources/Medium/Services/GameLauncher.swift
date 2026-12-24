import Foundation

enum LaunchError: LocalizedError {
    case wineMissing
    case wineWrongArch(String)
    case exeMissing(String)
    case translated(pid_t)
    case couldNotStart(String)

    var errorDescription: String? {
        switch self {
        case .wineMissing:
            L("Wine ist noch nicht installiert. In den Einstellungen unter „Windows“ siehst du, was fehlt.")
        case .wineWrongArch(let a):
            L("Die installierte Wine-Version enthält \(a). Medium startet nur reine arm64-Programme.")
        case .exeMissing(let path):
            L("Die Datei „\(path)“ wurde nicht gefunden. Wähle sie in den Spieldetails neu aus.")
        case .translated(let pid):
            L("Prozess \(pid) lief unter Rosetta und wurde beendet. Prüfe die installierte Laufzeit.")
        case .couldNotStart(let msg):
            L("Das Spiel konnte nicht gestartet werden: \(msg)")
        }
    }
}

/// Starts a game through Wine with its profile's environment.
enum GameLauncher {

    @MainActor static func launch(_ game: Game, bottle: Bottle, runtime: RuntimeLayout = RuntimeLayout()) throws -> Process {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: runtime.wine.path) else { throw LaunchError.wineMissing }
        if let archs = Shell.run("/usr/bin/lipo", ["-archs", runtime.wine.path]), archs.contains("x86_64") {
            throw LaunchError.wineWrongArch(archs.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let viaSteam = game.steamAppID != nil && SteamLocal.hasSteam(bottle)
        guard viaSteam || fm.fileExists(atPath: game.exePath) else { throw LaunchError.exeMissing(game.exePath) }

        try fm.createDirectory(at: Paths.logs, withIntermediateDirectories: true)
        let log = game.logURL
        fm.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)

        installSystemDLLs(into: bottle, runtime: runtime)
        applyRetina(game.profile.retina && !PowerState.current.saveEnergy, bottle: bottle, runtime: runtime)

        let p = Process()
        p.executableURL = runtime.wine
        let extra = words(game.arguments)
        if viaSteam, let id = game.steamAppID {
            // Steam DRM needs the client running; -applaunch starts it if needed.
            p.arguments = [SteamLocal.steamExe(in: bottle).path, "-applaunch", String(id)] + extra
        } else {
            p.arguments = [game.exePath] + extra
        }
        p.currentDirectoryURL = viaSteam ? SteamLocal.steamRoot(in: bottle) : URL(filePath: game.exePath).deletingLastPathComponent()
        var env = ProcessInfo.processInfo.environment
        env.merge(ProfileEnvironment.environment(for: game.profile, prefix: bottle.prefixURL,
                                                 runtime: runtime, chip: SystemInfo.chip,
                                                 power: .current, cacheKey: game.steamAppID.map(String.init) ?? game.exeName)) { $1 }
        p.environment = env
        p.standardOutput = handle
        p.standardError = handle
        do { try p.run() } catch { throw LaunchError.couldNotStart(error.localizedDescription) }

        // Hard rule 1: assert every process we spawn is native.
        if SystemInfo.isTranslated(pid: p.processIdentifier) == true {
            p.terminate()
            throw LaunchError.translated(p.processIdentifier)
        }
        return p
    }

    /// Start arguments as Windows reads them: spaces divide, quotes hold together, \\" is a quote. Other backslashes belong to paths.
    static func words(_ line: String) -> [String] {
        var out: [String] = [], word = "", quoted = false, begun = false
        var rest = Substring(line)
        while let c = rest.popFirst() {
            if c == "\\", rest.first == "\"" { word.append("\""); rest.removeFirst(); begun = true }
            else if c == "\"" { quoted.toggle(); begun = true }
            else if c.isWhitespace, !quoted { if begun { out.append(word); word = ""; begun = false } }
            else { word.append(c); begun = true }
        }
        if begun { out.append(word) }
        return out
    }

    /// Path B: starts the game in the Linux VM (booting it with its window if needed). The returned
    /// ssh process ends when the game (or, for Steam games, the Steam client) exits.
    @MainActor static func launchInVM(_ game: Game, bottle: Bottle, vm: VMManager) async throws -> Process {
        try await vm.ensureRunning()
        try await vm.prepare(bottle)
        let viaSteam = game.steamAppID != nil && SteamLocal.hasSteam(bottle)
        guard viaSteam || FileManager.default.fileExists(atPath: game.exePath) else { throw LaunchError.exeMissing(game.exePath) }
        let extra = words(game.arguments)
        // DXVK's own frame cap; the rest of the profile has no counterpart in the VM yet.
        let cap = ProfileEnvironment.frameCap(game.profile, power: .current)
        let env = cap > 0 ? ["DXVK_FRAME_RATE": String(cap)] : [:]
        let command: String
        if viaSteam, let id = game.steamAppID {
            command = try VMManager.wineCommand([SteamLocal.steamExe(in: bottle).path] + SteamLocal.vmClientArguments
                                                + ["-applaunch", String(id)] + extra,
                                                bottle: bottle, cwd: SteamLocal.steamRoot(in: bottle), env: env, tool: "medium-steam")
        } else {
            let exe = URL(filePath: game.exePath)
            command = try VMManager.wineCommand([exe.path] + extra, bottle: bottle, cwd: exe.deletingLastPathComponent(), env: env)
        }
        try FileManager.default.createDirectory(at: Paths.logs, withIntermediateDirectories: true)
        return try vm.spawn(command, log: game.logURL)
    }

    /// Rosetta fallback: x86-64 Wine on the Mac itself (RosettaRuntime). Runs translated by design, so
    /// the arm64 assertion of `launch` does not apply here. For Steam games the process lives as long
    /// as the Steam client, and the game writes to whatever log that client has: always the bottle's.
    /// `more`: arguments for this start only.
    @MainActor static func launchWithRosetta(_ game: Game, bottle: Bottle, more: [String] = []) throws -> Process {
        guard RosettaRuntime.wineInstalled else { throw RosettaError.notInstalled }
        let fm = FileManager.default
        let viaSteam = game.steamAppID != nil && SteamLocal.hasSteam(bottle)
        guard viaSteam || fm.fileExists(atPath: game.exePath) else { throw LaunchError.exeMissing(game.exePath) }
        let extra = words(game.arguments)
        let p: Process
        if viaSteam, let id = game.steamAppID {
            // -silent: when this starts Steam, it stays in the background and only the game opens
            // (Steam still shows its prompts, e.g. about cloud saves).
            let steamArgs = try RosettaRuntime.steamArguments(preparing: bottle)
            p = RosettaRuntime.process([SteamLocal.steamExe(in: bottle).path] + steamArgs
                                       + ["-silent", "-applaunch", String(id)] + extra,
                                       bottle: bottle, cwd: SteamLocal.steamRoot(in: bottle))
        } else {
            let exe = URL(filePath: game.exePath)
            let handle = RosettaRuntime.openLog(game.logURL, fresh: true)
            p = RosettaRuntime.process([exe.path] + extra + more, bottle: bottle, cwd: exe.deletingLastPathComponent(), output: handle)
        }
        // Saving energy is a limit Medium can change while playing; DXMT's own stays until the game ends.
        var power = PowerState.current
        if RosettaRuntime.hasLiveLimit { power.savingAllowed = false }
        try ProfileEnvironment.writeDXMTConfig(game.profile, power: power, in: bottle)
        // MetalFX and the HUD are read from the environment only. A Steam game inherits it from the
        // Steam client, so they count when this launch starts Steam.
        p.environment?.merge(ProfileEnvironment.rosetta(game.profile, power: .current)) { $1 }
        do { try p.run() } catch { throw LaunchError.couldNotStart(error.localizedDescription) }
        return p
    }

    /// Wine's mac driver reads RetinaMode from the registry, not the environment.
    /// Only touches the registry when the wanted value differs from the last one applied.
    static func applyRetina(_ on: Bool, bottle: Bottle, runtime: RuntimeLayout) {
        let key = "retina-\(bottle.id.uuidString)"
        guard UserDefaults.standard.object(forKey: key) as? Bool != on else { return }
        let p = Process()
        p.executableURL = runtime.wine
        p.arguments = ["reg", "add", #"HKCU\Software\Wine\Mac Driver"#, "/v", "RetinaMode", "/d", on ? "y" : "n", "/f"]
        p.environment = ProcessInfo.processInfo.environment.merging(wineEnv(bottle, runtime)) { $1 }
        guard (try? p.run()) != nil else { return }
        p.waitUntilExit()
        if p.terminationStatus == 0 { UserDefaults.standard.set(on, forKey: key) }
    }

    /// Runs one wine command in a bottle and waits for it (used for installers and setup).
    static func runWine(_ args: [String], in bottle: Bottle, runtime: RuntimeLayout = RuntimeLayout()) async throws -> Int32 {
        guard FileManager.default.isExecutableFile(atPath: runtime.wine.path) else { throw LaunchError.wineMissing }
        let p = Process()
        p.executableURL = runtime.wine
        p.arguments = args
        p.environment = ProcessInfo.processInfo.environment.merging(wineEnv(bottle, runtime)) { $1 }
        return try await withCheckedThrowingContinuation { c in
            p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
    }

    /// Copies the runtime's PE DLLs into the bottle's system32 when they are missing or differ
    /// (a runtime update replaces them on the next launch).
    static func installSystemDLLs(into bottle: Bottle, runtime: RuntimeLayout) {
        let fm = FileManager.default
        let system32 = bottle.prefixURL.appending(path: "drive_c/windows/system32", directoryHint: .isDirectory)
        guard fm.fileExists(atPath: system32.path) else { return }
        for dll in runtime.systemDLLs {
            let dest = system32.appending(path: dll.lastPathComponent)
            let size = { (u: URL) in (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1 }
            let date = { (u: URL) in (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
            if fm.fileExists(atPath: dest.path), size(dest) == size(dll), date(dest) >= date(dll) { continue }
            try? fm.removeItem(at: dest)
            try? fm.copyItem(at: dll, to: dest)
        }
    }

    /// The environment every Wine call needs, game or not.
    static func wineEnv(_ bottle: Bottle, _ runtime: RuntimeLayout) -> [String: String] {
        ["WINEPREFIX": bottle.prefixURL.path, "WINEDEBUG": "-all",
         "DYLD_FALLBACK_LIBRARY_PATH": runtime.wineLibs.path + ":/usr/local/lib:/usr/lib"]
    }

    /// A bottle Wine has not set up yet (no registry). True right after a runtime install.
    static func needsSetUp(_ bottle: Bottle) -> Bool {
        !FileManager.default.fileExists(atPath: bottle.prefixURL.appending(path: "system.reg").path)
    }

    /// One-time bottle setup: create the prefix and register FEX as the WoW64 emulator (V2).
    static func setUp(_ bottle: Bottle, runtime: RuntimeLayout = RuntimeLayout()) throws {
        try FileManager.default.createDirectory(at: bottle.prefixURL, withIntermediateDirectories: true)
        guard FileManager.default.isExecutableFile(atPath: runtime.wine.path) else { return }
        let env = wineEnv(bottle, runtime)
        let key = #"HKLM\Software\Microsoft\Wow64"#
        let steps: [[String]] = [
            ["wineboot", "--init"],
            ["reg", "add", key + #"\amd64"#, "/ve", "/d", "libarm64ecfex.dll", "/f"],
            ["reg", "add", key + #"\x86"#, "/ve", "/d", "libwow64fex.dll", "/f"],
            ["winecfg", "/v", bottle.windowsVersion.rawValue],
        ]
        for args in steps {
            let p = Process()
            p.executableURL = runtime.wine
            p.arguments = args
            p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
            try p.run()
            p.waitUntilExit()
        }
        installSystemDLLs(into: bottle, runtime: runtime)
    }
}
