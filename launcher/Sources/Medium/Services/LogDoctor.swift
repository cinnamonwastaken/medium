import Foundation

/// Why a game did not start, in plain words, and what Medium can do about it.
struct Diagnosis: Hashable {
    enum Fix: Hashable {
        case installRuntimes([URL])      // redistributables already in the bottle
        case website(URL)
        case useDirect3D11
        case resetSettings
        case verifyFiles(Int)
        case chooseProgram
        case restartWindows
        case repairBottle
        case installRuntime

        var title: String {
            switch self {
            case .installRuntimes: L("Fehlende Teile installieren")
            case .website: L("Bei Microsoft laden")
            case .useDirect3D11: L("Mit Direct3D 11 starten")
            case .resetSettings: L("Einstellungen zurücksetzen und starten")
            case .verifyFiles: L("Dateien prüfen")
            case .chooseProgram: L("Programm auswählen …")
            case .restartWindows: L("Windows neu starten und spielen")
            case .repairBottle: L("Flasche reparieren")
            case .installRuntime: L("Windows-Unterstützung installieren")
            }
        }
    }
    var text: String
    var fix: Fix?
}

/// Reads a game's log. Only says what the log or the files show; anything else is "unknown".
enum LogDoctor {
    struct Context {
        var game: Game
        var exeExists = true
        var runtimeReady = true
        /// Installers in the bottle for what may be missing (`redistributables(in:)`).
        var redistributables: [URL] = []
        var freeBytes: Int64 = .max
    }

    /// nil = nothing in the log explains a failure.
    static func diagnose(log: String, _ c: Context) -> Diagnosis? {
        if !c.runtimeReady {
            return Diagnosis(text: L("Die Windows-Unterstützung fehlt. Ohne sie startet kein Windows-Spiel."), fix: .installRuntime)
        }
        if !c.exeExists {
            return Diagnosis(text: L("Das Programm des Spiels liegt nicht mehr an seinem Ort. Vielleicht wurde das Spiel verschoben oder gelöscht."),
                             fix: c.game.steamAppID.map(Diagnosis.Fix.verifyFiles) ?? .chooseProgram)
        }
        if c.freeBytes < 1_000_000_000 || log.contains("No space left on device") {
            return Diagnosis(text: L("Auf deinem Mac ist fast kein Speicherplatz mehr frei. Schaffe Platz und starte das Spiel noch einmal."), fix: nil)
        }
        if let lib = missingLibrary(log, exe: c.game.exeName) { return missing(lib, c) }
        if log.contains("could not load kernel32.dll") {
            return Diagnosis(text: L("Die Windows-Umgebung dieser Flasche ist beschädigt."), fix: .repairBottle)
        }
        if log.contains("wine client error") || log.contains("version mismatch") {
            return Diagnosis(text: L("In der Flasche läuft noch ein älteres Windows. Ein Neustart behebt das."), fix: .restartWindows)
        }
        if let ac = c.game.analysis?.antiCheat, !ac.isEmpty {
            return Diagnosis(text: L("Das Spiel nutzt \(ac.joined(separator: ", ")). Dieser Schutz läuft unter Wine auf dem Mac nicht, daran kann Medium nichts ändern."), fix: nil)
        }
        let graphics = c.game.analysis?.graphics ?? []
        if graphics.contains(.d3d12), graphics.contains(.d3d11), !c.game.arguments.lowercased().contains("-dx11"), crashed(log) {
            return Diagnosis(text: L("Das Spiel ist abgestürzt. Es kann Direct3D 12 und 11; mit Direct3D 11 läuft es hier direkt über Metal."), fix: .useDirect3D11)
        }
        if crashed(log) {
            let p = c.game.profile
            if p.metalFXUpscaling || p.metalHUD || p.retina || !c.game.arguments.isEmpty {
                return Diagnosis(text: L("Das Spiel ist abgestürzt. Vielleicht verträgt es eine deiner Einstellungen nicht."), fix: .resetSettings)
            }
            return Diagnosis(text: L("Das Spiel ist abgestürzt. Oft hilft es, die Spieldateien prüfen zu lassen."),
                             fix: c.game.steamAppID.map(Diagnosis.Fix.verifyFiles))
        }
        return nil
    }

    /// The DLL Wine could not find, for the game itself (Steam's helpers log their own).
    /// `err:module:import_dll Library X.dll (which is needed by L"…\\game.exe") not found`
    static func missingLibrary(_ log: String, exe: String) -> String? {
        var fallback: String?
        for line in log.split(whereSeparator: \.isNewline) where line.contains("import_dll Library ") {
            guard let start = line.range(of: "Library "), let end = line.range(of: " (which is needed by") else { continue }
            let lib = String(line[start.upperBound..<end.lowerBound])
            if line[end.upperBound...].localizedCaseInsensitiveContains(exe) { return lib }
            if !line.localizedCaseInsensitiveContains("steam") { fallback = fallback ?? lib }
        }
        return fallback
    }

    /// A crash before the game set up its graphics is one of Steam's helpers when the game went on to run.
    static func crashed(_ log: String) -> Bool {
        guard let crash = [log.range(of: "Unhandled exception:", options: .backwards), log.range(of: "wine: Unhandled ", options: .backwards)]
            .compactMap({ $0?.lowerBound }).max() else { return false }
        guard let graphics = log.range(of: "Using feature level", options: .backwards)?.lowerBound else { return true }
        return crash > graphics
    }

    private static func missing(_ lib: String, _ c: Context) -> Diagnosis {
        let l = lib.lowercased()
        let is32 = c.game.analysis?.arch == .x86
        if ["msvcp", "vcruntime", "msvcr", "concrt", "vcomp", "mfc"].contains(where: l.hasPrefix) {
            let found = c.redistributables.filter { $0.lastPathComponent.lowercased().hasPrefix("vc") }
            // The newest of its architecture covers 2015 and later; older ones each have their own.
            let year = visualStudioYear(l)
            let match = found.filter { url in
                let path = url.path.lowercased()
                return (is32 ? path.contains("x86") && !path.contains("x64.exe") : path.contains("x64.exe"))
                    && (year == nil || path.contains("/\(year!)/"))
            }.sorted { $0.path < $1.path }
            let text = L("Dem Spiel fehlt \(lib), ein Teil von Microsofts Visual C++.")
            if let newest = match.last { return Diagnosis(text: text, fix: .installRuntimes([newest])) }
            return Diagnosis(text: text, fix: .website(URL(string: "https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist")!))
        }
        if ["d3dx", "d3dcompiler_", "xactengine", "x3daudio", "xaudio"].contains(where: l.hasPrefix) {
            let text = L("Dem Spiel fehlt \(lib), ein Teil von Microsofts DirectX.")
            if let setup = c.redistributables.first(where: { $0.lastPathComponent.lowercased() == "dxsetup.exe" }) {
                return Diagnosis(text: text, fix: .installRuntimes([setup]))
            }
            return Diagnosis(text: text, fix: .website(URL(string: "https://www.microsoft.com/download/details.aspx?id=8109")!))
        }
        return Diagnosis(text: L("Dem Spiel fehlt die Datei \(lib)."), fix: c.game.steamAppID.map(Diagnosis.Fix.verifyFiles))
    }

    /// msvcp100.dll → 2010. nil for 14.x (2015 and later share one package).
    private static func visualStudioYear(_ lib: String) -> Int? {
        for (suffix, year) in [("80", 2005), ("90", 2008), ("100", 2010), ("110", 2012), ("120", 2013)]
        where lib.hasSuffix("\(suffix).dll") && !lib.hasSuffix("1\(suffix).dll") { return year }
        return nil
    }

    /// Installers Steam or the game brought along: Steam's shared folder and `_CommonRedist` in the game.
    static func redistributables(in roots: [URL]) -> [URL] {
        var out: [URL] = []
        for root in roots {
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let f as URL in files {
                let n = f.lastPathComponent.lowercased()
                if n == "dxsetup.exe" || (n.hasPrefix("vc") && n.contains("redist") && n.hasSuffix(".exe")) { out.append(f) }
            }
        }
        return out
    }

    /// Silent switches: DirectX's installer has its own, Visual C++ 2005/2008 only know /q.
    static func silentArguments(for installer: URL) -> [String] {
        if installer.lastPathComponent.lowercased() == "dxsetup.exe" { return ["/silent"] }
        let path = installer.path
        return path.contains("/2005/") || path.contains("/2008/") ? ["/q"] : ["/quiet", "/norestart"]
    }

    /// The end of a log is what matters; crash logs can reach hundreds of megabytes.
    /// `from`: only what was written after this position (the file is read whole if it started over since).
    static func tail(of url: URL, from: UInt64 = 0, bytes: UInt64 = 2_000_000) -> String {
        guard let h = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: max(end > bytes ? end - bytes : 0, from <= end ? from : 0))
        return String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
    }

    static func size(of url: URL) -> UInt64 {
        UInt64((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0)
    }
}
