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
            "Wine ist noch nicht installiert. Öffne „Laufzeit“ in der Seitenleiste, um zu sehen, was fehlt."
        case .wineWrongArch(let a):
            "Die installierte Wine-Version enthält \(a). Medium startet nur reine arm64-Programme."
        case .exeMissing(let path):
            "Die Datei „\(path)“ wurde nicht gefunden. Wähle sie in den Spieldetails neu aus."
        case .translated(let pid):
            "Prozess \(pid) lief unter Rosetta und wurde beendet. Prüfe die installierte Laufzeit."
        case .couldNotStart(let msg):
            "Das Spiel konnte nicht gestartet werden: \(msg)"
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
        let log = Paths.logs.appending(path: "\(game.exeName).log")
        fm.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)

        installSystemDLLs(into: bottle, runtime: runtime)
        applyRetina(game.profile.retina && !PowerState.current.saveEnergy, bottle: bottle, runtime: runtime)

        let p = Process()
        p.executableURL = runtime.wine
        let extra = game.arguments.split(separator: " ").map(String.init)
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
