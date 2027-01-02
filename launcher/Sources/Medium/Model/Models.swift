import Foundation

/// A Wine prefix. Games live in a bottle; one bottle can hold several games.
struct Bottle: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var windowsVersion: WindowsVersion = .win10
    var created = Date()

    /// ~/Library/Application Support/Medium/Bottles/<id>
    var prefixURL: URL { Paths.bottles.appending(path: id.uuidString, directoryHint: .isDirectory) }
}

enum WindowsVersion: String, Codable, CaseIterable, Identifiable {
    case win7, win10, win11
    var id: String { rawValue }
    var title: String {
        switch self {
        case .win7: "Windows 7"
        case .win10: "Windows 10"
        case .win11: "Windows 11"
        }
    }
}

struct Game: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var exePath: String
    var arguments: String = ""
    var bottleID: Bottle.ID
    var favorite = false
    var lastPlayed: Date?
    var lastResult: LaunchResult?
    var profile = GameProfile()
    /// Set for games that came from Steam; they start through the Windows Steam client.
    var steamAppID: Int?
    var analysis: ExeAnalysis?
    /// Remapped controller buttons (Rosetta path).
    var padMap = PadMap()
    /// Trackpad gestures made fit for the game (Rosetta path).
    var trackpad = TrackpadMode()
    /// The search for the frame limit that fits; nil until it has begun.
    var tuning: AutoTune?
    /// The screen it was last set up for, and what it keeps for the others.
    var screen: String?
    var screens: [String: ScreenSettings] = [:]
    /// The build whose worse running has been reported.
    var watched: String?
    /// The trackpad layout was chosen by hand.
    var trackpadChosen: Bool?
    /// Achievements to aim for, at most three.
    var goals: [String] = []
    /// Steam's build the mods were put into.
    var modsBuild: String?
    /// File name of the user's own cover in CoverStore.
    var cover: String?
    /// The same game on Steam, for one from elsewhere: it lends its pictures, nothing else.
    var twin: Int?

    var coverURL: URL? { cover.map(CoverStore.url) }
    var art: ArtSource { ArtSource(appID: steamAppID ?? twin, cover: coverURL) }
    var exeName: String { URL(filePath: exePath).lastPathComponent }
    /// Per game, not per program name: "Game.exe" is common.
    var logURL: URL { Paths.logs.appending(path: "\(exeName)-\(id.uuidString.prefix(8)).log") }
}

enum LaunchResult: Codable, Hashable {
    case ok
    case failed(String)
}

// MARK: - Per-game profile (mirrors profiles/_default.toml)

enum TSOMode: String, Codable, CaseIterable, Identifiable {
    case full, relaxed, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .full: L("Vollständig")
        case .relaxed: L("Gelockert")
        case .off: L("Aus")
        }
    }
    var help: String {
        switch self {
        case .full: L("Emuliert die x86-Speicherordnung überall. Am sichersten, am langsamsten.")
        case .relaxed: L("Keine TSO-Emulation für Vektor-Zugriffe und memcpy/memset.")
        case .off: L("Keine TSO-Emulation. Nur für Spiele, die nachweislich stabil laufen.")
        }
    }
}

enum D3D11Backend: String, Codable, CaseIterable, Identifiable {
    case dxmt, wined3d
    var id: String { rawValue }
    var title: String { self == .dxmt ? "DXMT (Metal)" : "WineD3D (OpenGL)" }
}

enum VulkanDriver: String, Codable, CaseIterable, Identifiable {
    case auto, kosmickrisp, moltenvk
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: L("Automatisch")
        case .kosmickrisp: "KosmicKrisp"
        case .moltenvk: "MoltenVK"
        }
    }
}

struct GameProfile: Codable, Hashable {
    /// FEX's own default: TSO on, vector + memcpy TSO off.
    var tso: TSOMode = .relaxed
    var multiblock = true
    var d3d11: D3D11Backend = .dxmt
    var vulkanDriver: VulkanDriver = .auto
    var metalHUD = false
    var metalFXUpscaling = false
    var msync = true
    var retina = false
    /// 0 = no limit. Applied on top of the battery limit (the lower one wins).
    var fpsLimit = 0
    /// Frames come whenever they are ready instead of in step with the display (rosetta/winemac, patch 0007). nil = no.
    var outOfStep: Bool?
}

enum Paths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "Medium", directoryHint: .isDirectory)
    }()
    static let bottles = support.appending(path: "Bottles", directoryHint: .isDirectory)
    static let runtime = support.appending(path: "Runtime", directoryHint: .isDirectory)
    static let profiles = support.appending(path: "profiles", directoryHint: .isDirectory)
    static let library = support.appending(path: "library.json")

    /// Dated copy of a file that could not be read, before anything writes over it. Gives its name; nil = nothing was copied.
    @discardableResult static func keepCopy(of file: URL) -> String? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HHmmss"
        let name = "\(file.deletingPathExtension().lastPathComponent)-\(f.string(from: .now))", folder = file.deletingLastPathComponent()
        // A file nobody writes over is found damaged again at every start: one copy of it is enough.
        let stem = file.deletingPathExtension().lastPathComponent + "-"
        if let old = (try? fm.contentsOfDirectory(atPath: folder.path))?.first(where: { $0.hasPrefix(stem) && $0.hasSuffix(".json") && fm.contentsEqual(atPath: file.path, andPath: folder.appending(path: $0).path) }) { return old }
        for n in 0..<20 {
            let copy = folder.appending(path: name + (n == 0 ? "" : "-\(n)") + ".json")
            if fm.fileExists(atPath: copy.path) { continue }
            return (try? fm.copyItem(at: file, to: copy)) != nil ? copy.lastPathComponent : nil
        }
        return nil
    }
    static let logs = support.appending(path: "Logs", directoryHint: .isDirectory)
    /// Small lookups that can be fetched again.
    static let artCache: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "app.medium.launcher/Art", directoryHint: .isDirectory)
    /// Persistent shader/pipeline caches per game, so shaders compile once, not every launch.
    static let shaderCache: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "app.medium.launcher/Shaders", directoryHint: .isDirectory)
    /// Where DXMT keeps the prepared shaders of games that run through Rosetta: macOS's cache folder, by program name.
    static let gameShaders: URL = {
        var path = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &path, path.count) > 0 else { return shaderCache }
        return URL(filePath: String(cString: path)).appending(path: "dxmt", directoryHint: .isDirectory)
    }()
}

// MARK: - Tolerant decoding
// library.json outlives app versions: a missing or unknown field falls back to its default
// instead of making the whole file unreadable.

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, or fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}

extension GameProfile {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tso = c.value(.tso, or: tso)
        multiblock = c.value(.multiblock, or: multiblock)
        d3d11 = c.value(.d3d11, or: d3d11)
        vulkanDriver = c.value(.vulkanDriver, or: vulkanDriver)
        metalHUD = c.value(.metalHUD, or: metalHUD)
        metalFXUpscaling = c.value(.metalFXUpscaling, or: metalFXUpscaling)
        msync = c.value(.msync, or: msync)
        retina = c.value(.retina, or: retina)
        fpsLimit = c.value(.fpsLimit, or: fpsLimit)
        outOfStep = (try? c.decodeIfPresent(Bool.self, forKey: .outOfStep)) ?? nil
    }
}

extension Game {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id),
                  name: try c.decode(String.self, forKey: .name),
                  exePath: try c.decode(String.self, forKey: .exePath),
                  bottleID: try c.decode(Bottle.ID.self, forKey: .bottleID))
        arguments = c.value(.arguments, or: arguments)
        favorite = c.value(.favorite, or: favorite)
        lastPlayed = (try? c.decodeIfPresent(Date.self, forKey: .lastPlayed)) ?? nil
        lastResult = (try? c.decodeIfPresent(LaunchResult.self, forKey: .lastResult)) ?? nil
        profile = c.value(.profile, or: profile)
        steamAppID = (try? c.decodeIfPresent(Int.self, forKey: .steamAppID)) ?? nil
        analysis = (try? c.decodeIfPresent(ExeAnalysis.self, forKey: .analysis)) ?? nil
        padMap = c.value(.padMap, or: padMap)
        trackpad = c.value(.trackpad, or: trackpad)
        tuning = (try? c.decodeIfPresent(AutoTune.self, forKey: .tuning)) ?? nil
        screen = (try? c.decodeIfPresent(String.self, forKey: .screen)) ?? nil
        screens = c.value(.screens, or: screens)
        watched = (try? c.decodeIfPresent(String.self, forKey: .watched)) ?? nil
        trackpadChosen = (try? c.decodeIfPresent(Bool.self, forKey: .trackpadChosen)) ?? nil
        goals = c.value(.goals, or: goals)
        modsBuild = (try? c.decodeIfPresent(String.self, forKey: .modsBuild)) ?? nil
        cover = (try? c.decodeIfPresent(String.self, forKey: .cover)) ?? nil
    }
}

extension Bottle {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name))
        windowsVersion = c.value(.windowsVersion, or: windowsVersion)
        created = c.value(.created, or: created)
    }
}

/// What library.json holds. Entries that cannot be read are skipped and counted, so one bad
/// entry never costs the rest of the library.
struct LibrarySnapshot: Codable {
    var games: [Game]
    var bottles: [Bottle]
    var collections: [GameCollection] = []
    /// Favourites without an entry of their own (Marks.swift).
    var starred: Set<String>?
    /// "playing", "finished", "later" by play key (Marks.swift). Words of a newer Medium stay as they are.
    var stages: [String: String]?
    var skipped = 0

    enum CodingKeys: String, CodingKey { case games, bottles, collections, starred, stages }

    init(games: [Game], bottles: [Bottle], collections: [GameCollection] = [], starred: Set<String> = [], stages: [String: String] = [:]) {
        self.stages = stages.isEmpty ? nil : stages
        self.starred = starred.isEmpty ? nil : starred
        self.games = games
        self.bottles = bottles
        self.collections = collections
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let g = try c.decodeIfPresent([Lossy<Game>].self, forKey: .games) ?? []
        let b = try c.decodeIfPresent([Lossy<Bottle>].self, forKey: .bottles) ?? []
        let k = try c.decodeIfPresent([Lossy<GameCollection>].self, forKey: .collections) ?? []
        games = g.compactMap(\.value)
        collections = k.compactMap(\.value)
        bottles = b.compactMap(\.value)
        var lost = 0
        do { starred = try c.decodeIfPresent(Set<String>.self, forKey: .starred) } catch { starred = nil; lost = 1 }
        do { stages = try c.decodeIfPresent([String: String].self, forKey: .stages) } catch { stages = nil; lost += 1 }
        skipped = lost + (g.count - games.count) + (b.count - bottles.count) + (k.count - collections.count)
    }
}

private struct Lossy<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
