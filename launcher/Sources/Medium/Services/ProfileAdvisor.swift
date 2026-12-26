import Foundation

enum GraphicsAPI: String, Codable, CaseIterable, Comparable {
    case ddraw, opengl, d3d9, d3d10, d3d11, d3d12, vulkan
    static func < (a: Self, b: Self) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }
    /// The API a game that loads several will most likely run on here: engines that offer D3D11 next
    /// to D3D12 (UE4/5, Unity) take D3D11 when D3D12 is missing or weak, which is the DXMT path.
    static func used<S: Sequence>(from apis: S) -> GraphicsAPI? where S.Element == GraphicsAPI {
        let set = Set(apis)
        return set.contains(.d3d11) ? .d3d11 : set.max()
    }

    var title: String {
        switch self {
        case .ddraw: "DirectDraw"
        case .opengl: "OpenGL"
        case .d3d9: "Direct3D 9"
        case .d3d10: "Direct3D 10"
        case .d3d11: "Direct3D 11"
        case .d3d12: "Direct3D 12"
        case .vulkan: "Vulkan"
        }
    }
}

enum CPUArch: String, Codable { case x86, x64, arm64, arm64ec, unknown
    var title: String {
        switch self {
        case .x86: "32-Bit x86"
        case .x64: "64-Bit x64"
        case .arm64: "ARM64"
        case .arm64ec: "ARM64EC"
        case .unknown: L("Unbekannt")
        }
    }
}

enum GameEngine: String, Codable { case unityMono, unityIL2CPP, unreal, source, other
    var title: String {
        switch self {
        case .unityMono: "Unity (Mono)"
        case .unityIL2CPP: "Unity (IL2CPP)"
        case .unreal: "Unreal Engine"
        case .source: "Source"
        case .other: L("Unbekannt")
        }
    }
}

/// What we learn from a game's files without running it.
struct ExeAnalysis: Codable, Hashable {
    var exe: String
    var arch: CPUArch = .unknown
    var graphics: Set<GraphicsAPI> = []
    var dotNet = false
    var engine: GameEngine = .other
    var antiCheat: [String] = []
    /// Which rules found this; older results are looked at again (`addInstalledGames`).
    var rules: Int?
    /// 2: a Source game is no longer taken for Unreal because of a folder named "engine".
    static let currentRules = 2
}

// MARK: - PE reader

enum PEReader {
    /// Reads machine type, imported DLLs (normal + delay-load) and the CLR flag.
    static func analyze(_ url: URL) -> ExeAnalysis? {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count > 0x40 else { return nil }
        func u16(_ o: Int) -> Int? { o + 2 <= d.count ? Int(d[d.startIndex + o]) | Int(d[d.startIndex + o + 1]) << 8 : nil }
        func u32(_ o: Int) -> Int? { guard let a = u16(o), let b = u16(o + 2) else { return nil }; return a | b << 16 }
        func cstr(_ o: Int) -> String? {
            guard o >= 0, o < d.count else { return nil }
            let end = d[(d.startIndex + o)...].prefix(260).firstIndex(of: 0) ?? d.endIndex
            return String(decoding: d[(d.startIndex + o)..<end], as: UTF8.self)
        }
        guard u16(0) == 0x5A4D, let pe = u32(0x3C), u32(pe) == 0x4550,
              let machine = u16(pe + 4), let nsec = u16(pe + 6), let optSize = u16(pe + 20) else { return nil }
        let opt = pe + 24
        guard let magic = u16(opt) else { return nil }
        let dirBase = opt + (magic == 0x20B ? 112 : 96)
        let secBase = opt + optSize

        func fileOffset(_ rva: Int) -> Int? {
            for i in 0..<nsec {
                let s = secBase + i * 40
                guard let vsize = u32(s + 8), let va = u32(s + 12), let rawSize = u32(s + 16), let raw = u32(s + 20) else { return nil }
                if rva >= va && rva < va + max(vsize, rawSize) { return rva - va + raw }
            }
            return nil
        }

        var a = ExeAnalysis(exe: url.path)
        a.rules = ExeAnalysis.currentRules
        a.arch = switch machine {
        case 0x14C: .x86
        case 0x8664: .x64
        case 0xAA64: .arm64
        case 0xA641: .arm64ec
        default: .unknown
        }
        var dlls: [String] = []
        // Import directory (index 1): 20-byte descriptors, name RVA at +12.
        if let rva = u32(dirBase + 8), rva != 0, var o = fileOffset(rva) {
            while let nameRVA = u32(o + 12), nameRVA != 0, dlls.count < 512 {
                if let no = fileOffset(nameRVA), let n = cstr(no) { dlls.append(n.lowercased()) }
                o += 20
            }
        }
        // Delay-load imports (index 13): 32-byte descriptors, name RVA at +4.
        if let rva = u32(dirBase + 13 * 8), rva != 0, var o = fileOffset(rva) {
            while let nameRVA = u32(o + 4), nameRVA != 0, dlls.count < 1024 {
                if let no = fileOffset(nameRVA), let n = cstr(no) { dlls.append(n.lowercased()) }
                o += 32
            }
        }
        a.dotNet = (u32(dirBase + 14 * 8) ?? 0) != 0
        for dll in dlls {
            switch dll {
            case "ddraw.dll": a.graphics.insert(.ddraw)
            case "opengl32.dll": a.graphics.insert(.opengl)
            case "d3d9.dll": a.graphics.insert(.d3d9)
            case "d3d10.dll", "d3d10_1.dll": a.graphics.insert(.d3d10)
            case "d3d11.dll": a.graphics.insert(.d3d11)
            case "d3d12.dll": a.graphics.insert(.d3d12)
            case "vulkan-1.dll": a.graphics.insert(.vulkan)
            default: break
            }
        }
        return a
    }

    /// Adds what the install folder tells us: engine, extra graphics DLLs, anti-cheat.
    static func analyzeFolder(exe: URL, root: URL) -> ExeAnalysis? {
        guard var a = analyze(exe) else { return nil }
        let fm = FileManager.default
        let names = Set((fm.enumerator(at: root, includingPropertiesForKeys: nil,
                                       options: [.skipsHiddenFiles, .skipsPackageDescendants])?
            .prefix(4000).compactMap { ($0 as? URL)?.lastPathComponent.lowercased() }) ?? [])
        // Source keeps its parts in bin (64-bit ones a folder deeper). Asked for by name: the list above ends after 4000 files.
        let bins = ["bin", "bin/win64", "bin/x64"].map { root.appending(path: $0) }
        func inBin(_ n: String) -> Bool { bins.contains { fm.fileExists(atPath: $0.appending(path: n).path) } }
        // Unreal has a folder "Engine" at the top or one below. Deeper ones say nothing: Portal 2 has platform/materials/engine.
        func hasEngineFolder() -> Bool {
            let top = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            return ([root] + top).contains { fm.fileExists(atPath: $0.appending(path: "Engine/Binaries").path) || fm.fileExists(atPath: $0.appending(path: "Engine/Config").path) }
        }
        if names.contains("unityplayer.dll") { a.engine = names.contains("gameassembly.dll") ? .unityIL2CPP : .unityMono }
        else if names.contains("hl2.exe") || inBin("engine.dll") && inBin("vphysics.dll") { a.engine = .source }
        else if exe.lastPathComponent.lowercased().contains("-shipping") || hasEngineFolder() { a.engine = .unreal }
        // Its program only starts bin/launcher.dll; the renderer is loaded later.
        if a.engine == .source, a.graphics.isEmpty, inBin("shaderapidx9.dll") { a.graphics.insert(.d3d9) }
        if a.engine == .unreal || a.engine == .unityIL2CPP || a.engine == .unityMono {
            // These engines pick their renderer at runtime and load it dynamically.
            if names.contains("d3d12") || names.contains("d3d12core.dll") { a.graphics.insert(.d3d12) }
            if a.graphics.isEmpty { a.graphics.insert(.d3d11) }
        }
        if names.contains("easyanticheat") || names.contains("start_protected_game.exe") || names.contains { $0.hasPrefix("easyanticheat") } {
            a.antiCheat.append("Easy Anti-Cheat")
        }
        if names.contains("battleye") || names.contains("beservice.exe") || names.contains { $0.hasPrefix("beclient") } {
            a.antiCheat.append("BattlEye")
        }
        if names.contains("vgc.exe") || names.contains("vgk.sys") { a.antiCheat.append("Riot Vanguard") }
        return a
    }

    /// Picks the most likely game executable in an install folder.
    /// Programs an installer left, the likeliest game first; helpers and uninstallers are left out.
    static func likely(_ all: [URL], name: String) -> [URL] {
        let skip = ["unins", "crash", "redist", "setup", "dotnet", "prereq", "cleanup", "report", "helper", "touchup", "installer", "update"]
        let key = name.lowercased().filter(\.isLetter)
        func points(_ u: URL) -> Int {
            let n = u.deletingPathExtension().lastPathComponent.lowercased().filter(\.isLetter)
            let size = ((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1_000_000
            return size + (n.count > 2 && key.contains(n) ? 5_000 : 0) + (u.path.contains("/Engine/") ? -20_000 : 0)
        }
        let own = key.replacing(/^(setup|installer|install)/, with: "")   // "setup_game.exe" installs "game.exe"
        return all.filter { u in named(u, own) || !skip.contains { u.lastPathComponent.lowercased().contains($0) } }
            .map { ($0, points($0)) }.sorted { ($0.1, $1.0.path) > ($1.1, $0.0.path) }.map(\.0)
    }

    /// "Crashlands.exe" is no crash reporter when the game is called that. `game`: its name, letters only.
    private static func named(_ exe: URL, _ game: String) -> Bool {
        let n = exe.deletingPathExtension().lastPathComponent.lowercased().filter(\.isLetter)
        return n.count > 5 && game.hasPrefix(n) && n != "installer"
    }

    static func mainExecutable(in root: URL, gameName: String) -> URL? {
        let skip = ["unins", "crash", "redist", "setup", "vc_redist", "dxsetup", "dotnet", "ue4prereq", "ueprereq",
                    "cleanup", "report", "helper", "easyanticheat", "beservice", "touchup", "installer"]
        let fm = FileManager.default
        var best: (URL, Int)?
        let key = gameName.lowercased().filter(\.isLetter)
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return nil }
        for case let url as URL in e {
            if e.level > 5 { e.skipDescendants(); continue }
            guard url.pathExtension.lowercased() == "exe" else { continue }
            let n = url.deletingPathExtension().lastPathComponent.lowercased()
            // "eac" only as a word of its own: Peacemaker and Beach are games.
            if !named(url, key), skip.contains(where: n.contains) || n.split(whereSeparator: { !$0.isLetter }).contains("eac") { continue }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            var score = size / 1_000_000
            if n.hasSuffix("-shipping") { score += 10_000 }
            if !key.isEmpty, key.hasPrefix(n.filter(\.isLetter)) || n.filter(\.isLetter).hasPrefix(key) { score += 5_000 }
            if url.path.contains("/Engine/") { score -= 20_000 }
            if best == nil || score > best!.1 { best = (url, score) }
        }
        return best?.0
    }
}

// MARK: - Advisor

struct Recommendation: Hashable {
    enum Verdict: Hashable { case native, good, likely, uncertain, blocked }
    var profile: GameProfile
    var verdict: Verdict
    var reasons: [String]
    var suggestedArguments: String?

    var verdictTitle: String {
        switch verdict {
        case .native: L("Nativ für Mac verfügbar")
        case .good: L("Sollte gut laufen")
        case .likely: L("Läuft wahrscheinlich")
        case .uncertain: L("Unklar")
        case .blocked: L("Läuft voraussichtlich nicht")
        }
    }
}

/// Chooses the fastest settings that should still be correct, and says why.
/// Rules are a starting point; bench/ numbers and per-appid files in profiles/steam/ win.
enum ProfileAdvisor {

    static func recommend(analysis a: ExeAnalysis?, store: SteamStoreDetails?, appID: Int?, chip: ChipInfo, rosetta: Bool = false) -> Recommendation {
        var p = GameProfile()
        var why: [String] = []
        var verdict: Recommendation.Verdict = .uncertain
        var hint: String?

        if store?.nativeMac == true {
            why.append(L("Es gibt eine native Mac-Version. Sie läuft ohne Übersetzung: in Steam für Mac installieren."))
            verdict = .native
        }

        // Graphics: prefer the most direct path to Metal.
        var apis = a?.graphics ?? []
        if apis.isEmpty, let dx = store?.directXVersion {
            apis.insert(dx >= 12 ? .d3d12 : dx >= 11 ? .d3d11 : dx >= 10 ? .d3d10 : .d3d9)
            why.append(L("Grafik laut Steam-Shop: DirectX \(dx) (Spieldateien noch nicht geprüft)."))
        }
        if store?.mentionsVulkan == true, a == nil { apis.insert(.vulkan) }
        let top = apis.max()
        switch top {
        case .d3d12?:
            why.append(rosetta ? L("Direct3D 12 läuft hier über Wine und MoltenVK, mit mehr Zwischenschritten als Direct3D 11.")
                       : chip.supportsKosmicKrisp ? L("Direct3D 12 läuft über vkd3d-proton und KosmicKrisp.")
                       : L("Direct3D 12 läuft über vkd3d-proton und MoltenVK; auf M1/M2 fehlen dafür Funktionen."))
            if apis.contains(.d3d11) {
                let unity = a?.engine == .unityMono || a?.engine == .unityIL2CPP
                let flag = unity ? "-force-d3d11" : "-dx11"
                p.d3d11 = .dxmt
                why.append(L("Das Spiel kann auch Direct3D 11. Damit geht es über DXMT direkt nach Metal statt über Vulkan: Startargument \(flag)."))
                hint = flag
            }
            if verdict != .native { verdict = chip.supportsKosmicKrisp ? .likely : .uncertain }
        case .d3d9? where rosetta:
            why.append(L("Direct3D 9 übersetzt Wine selbst (WineD3D)."))
            if verdict != .native { verdict = .good }
        case .d3d11?, .d3d10?, .d3d9?:
            p.d3d11 = .dxmt
            why.append(L("\(top!.title) geht mit DXMT in einem Schritt nach Metal, ohne Umweg über Vulkan."))
            if verdict != .native { verdict = .good }
        case .vulkan?:
            why.append(L("Vulkan geht direkt an \(chip.supportsKosmicKrisp && !rosetta ? "KosmicKrisp" : "MoltenVK")."))
            if verdict != .native { verdict = .likely }
        case .opengl?, .ddraw?:
            p.d3d11 = .wined3d
            why.append(L("\(top!.title) läuft über Wines eigene Übersetzung (WineD3D/OpenGL)."))
            if verdict != .native { verdict = .likely }
        case nil:
            break
        }

        // CPU: FEX's own default is TSO on, vector and memcpy TSO off ("Gelockert").
        p.tso = .relaxed
        switch a?.engine {
        case _ where rosetta: break   // Rosetta 2 has the x86 memory order in hardware
        case .unityMono?:
            p.tso = .full
            why.append(L("Unity mit Mono erzeugt Code zur Laufzeit. Vollständige TSO-Emulation ist hier sicherer, kostet aber Tempo."))
        case .unreal?, .unityIL2CPP?, .source?:
            why.append(L("\(a!.engine.title): vorkompilierter Code. Gelockerte TSO (FEX-Standard) reicht hier meist aus."))
        default:
            if a?.dotNet == true {
                p.tso = .full
                why.append(L(".NET-Programm: der JIT braucht die strenge x86-Speicherordnung, daher vollständige TSO."))
            } else if a != nil {
                why.append(L("Gelockerte TSO (FEX-Standard): für die meisten Spiele ausreichend."))
            }
        }
        if a?.arch == .x86, !rosetta { why.append(L("32-Bit-Spiel: läuft über FEX im WoW64-Modus.")) }
        if a?.arch == .arm64 || a?.arch == .arm64ec { why.append(L("Das Programm ist bereits ARM-Code und braucht keine x86-Übersetzung.")) }

        p.multiblock = true
        p.msync = true
        p.retina = false
        why.append(L("Retina-Auflösung bleibt aus: weniger Pixel, mehr Bilder pro Sekunde."))

        // Anti-cheat decides whether it runs at all.
        if let ac = a?.antiCheat, !ac.isEmpty {
            verdict = .blocked
            why.insert(L("\(ac.formatted(.list(type: .and))) gefunden. Diese Systeme laufen unter Wine auf macOS nicht; Online-Modi starten deshalb meist nicht."), at: 0)
        }

        // A checked-in profile beats every heuristic.
        if let appID, let text = bundledSteamProfile(appID) {
            p = ProfileEnvironment.profile(fromTOML: text)
            why.insert(L("Geprüftes Profil aus profiles/steam/\(appID).toml verwendet."), at: 0)
        }
        return Recommendation(profile: p, verdict: verdict, reasons: why, suggestedArguments: hint)
    }

    static func bundledSteamProfile(_ appID: Int) -> String? {
        let candidates = [
            Paths.profiles.appending(path: "steam/\(appID).toml"),
            Bundle.main.resourceURL?.appending(path: "profiles/steam/\(appID).toml"),
        ].compactMap { $0 }
        return candidates.lazy.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.first
    }
}
