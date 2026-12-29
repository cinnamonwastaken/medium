import Foundation

/// A mod the user dropped on a game. Medium keeps its own copy, so it can go in and out of the game's folder.
struct GameMod: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var isOn = false
    /// Every file, as a path from the game's folder.
    var files: [String]
    /// Where most of it goes, for the user.
    var place: String
    var added = Date.now
    /// Out only while the store updates the game; goes in again by itself.
    var comesBack: Bool?
}

enum ModError: LocalizedError {
    case empty, unreadable, unsafe, clash(String), graphics
    var errorDescription: String? {
        switch self {
        case .empty: L("Darin sind keine Dateien.")
        case .unreadable: L("Medium kann dieses Archiv nicht öffnen.")
        case .unsafe: L("Dieses Archiv will Dateien außerhalb des Spielordners ablegen. Medium lädt es nicht.")
        case .clash(let n): L("Ändert dieselben Dateien wie „\(n)“. Schalte den anderen Mod zuerst aus.")
        case .graphics: L("Dieser Mod ersetzt die Grafik von Windows. Das geht mit Medium nicht.")
        }
    }
}

/// Files only, no state: runs away from the main thread. What a mod replaces is kept and comes back when it goes.
struct ModFolder: Sendable {
    /// The game's folder.
    var game: URL
    /// Medium's folder for this game's mods.
    var home: URL
    /// The folder of the program, from the game's folder ("" = the same).
    var exeFolder: String
    private var fm: FileManager { .default }
    private var list: URL { home.appending(path: "mods.json") }
    private var originals: URL { home.appending(path: "originals", directoryHint: .isDirectory) }
    /// What a mod replaced, written before the first file moves: Medium may be ended in the middle.
    private func note(_ m: GameMod) -> URL { home.appending(path: "\(m.id.uuidString).replaced") }
    private func replaced(_ m: GameMod) -> Set<String> { Set((try? Data(contentsOf: note(m))).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []) }
    private func copy(_ m: GameMod) -> URL { home.appending(path: m.id.uuidString, directoryHint: .isDirectory) }

    /// There is a list, but it says nothing: it must not be written over.
    var isDamaged: Bool { fm.fileExists(atPath: list.path) && (try? Data(contentsOf: list)).flatMap { try? JSONDecoder().decode([GameMod].self, from: $0) } == nil }
    func read() -> [GameMod] { (try? Data(contentsOf: list)).flatMap { try? JSONDecoder().decode([GameMod].self, from: $0) } ?? [] }
    func save(_ mods: [GameMod]) throws {
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try JSONEncoder().encode(mods).write(to: list, options: .atomic)
    }

    // MARK: Taking one in

    func add(_ source: URL) throws -> GameMod {
        let work = home.appending(path: "new-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        var isFolder: ObjCBool = false
        fm.fileExists(atPath: source.path, isDirectory: &isFolder)
        if isFolder.boolValue { try fm.copyItem(at: source, to: work.appending(path: source.lastPathComponent)) }
        else if ["zip", "7z", "rar", "tar", "gz", "tgz", "xz"].contains(source.pathExtension.lowercased()) {
            let p = Process()
            p.executableURL = URL(filePath: "/usr/bin/tar")   // reads zip, 7z and rar too, and refuses paths that lead out
            p.arguments = ["-xf", source.path, "-C", work.path]
            p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw ModError.unreadable }
        } else { try fm.copyItem(at: source, to: work.appending(path: source.lastPathComponent)) }

        let files = try Self.files(in: work)
        guard !files.isEmpty else { throw ModError.empty }
        let graphics: Set = ["d3d9.dll", "d3d10core.dll", "d3d11.dll", "d3d12.dll", "dxgi.dll", "opengl32.dll"]
        guard !files.contains(where: { graphics.contains(($0 as NSString).lastPathComponent.lowercased()) }) else { throw ModError.graphics }
        let (strip, base) = Self.place(files, folders: folders(), exeFolder: exeFolder)
        var mod = GameMod(name: source.deletingPathExtension().lastPathComponent, files: [], place: base)
        for f in files {
            let to = ([base] + f.split(separator: "/").dropFirst(strip).map(String.init)).filter { !$0.isEmpty }.joined(separator: "/")
            let dst = copy(mod).appending(path: to)
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: work.appending(path: f), to: dst)
            mod.files.append(to)
        }
        return mod
    }

    /// Plain files only. A link could lead anywhere.
    static func files(in folder: URL) throws -> [String] {
        let root = folder.resolvingSymlinksInPath().path + "/"
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return [] }
        var out: [String] = []
        for case let u as URL in all {
            let v = try u.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            let path = u.resolvingSymlinksInPath().path
            guard v.isSymbolicLink != true, path.hasPrefix(root), !u.pathComponents.contains("..") else { throw ModError.unsafe }
            guard v.isRegularFile == true, u.lastPathComponent != ".DS_Store", !path.contains("/__MACOSX/") else { continue }
            out.append(String(path.dropFirst(root.count)))
        }
        return out.sorted()
    }

    /// Folders of the game, a few levels deep.
    private func folders() -> [String] {
        guard let all = fm.enumerator(at: game, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        let root = game.resolvingSymlinksInPath().path + "/"
        var out: [String] = []
        for case let u as URL in all {
            guard (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            if all.level >= 4 { all.skipDescendants() }
            out.append(String(u.resolvingSymlinksInPath().path.dropFirst(root.count)))
        }
        return out
    }

    /// Where a mod belongs: how many wrapping folders to leave out, and the folder in the game. Pure, for the tests.
    static func place(_ files: [String], folders: [String], exeFolder: String) -> (strip: Int, base: String) {
        let top = Set(folders.filter { !$0.contains("/") }.map { $0.lowercased() })
        let loaders: Set = ["bepinex", "melonloader", "reframework", "doorstop_libs"]
        var strip = 0
        func parts(_ f: String) -> [String] { f.split(separator: "/").dropFirst(strip).map { $0.lowercased() } }
        while let first = parts(files[0]).first, files.allSatisfy({ parts($0).count > 1 && parts($0).first == first }), !top.contains(first), !loaders.contains(first) { strip += 1 }
        let firsts = Set(files.compactMap { parts($0).count > 1 ? parts($0).first : nil }), ends = files.map { ($0 as NSString).pathExtension.lowercased() }
        if !firsts.isDisjoint(with: loaders) { return (strip, exeFolder) }
        if !firsts.isDisjoint(with: top) { return (strip, "") }
        if ends.contains("pak"), let paks = folders.first(where: { $0.lowercased().hasSuffix("content/paks") }) { return (strip, paks + "/~mods") }
        if ends.contains("dll") {
            if let p = folders.first(where: { $0.lowercased().hasSuffix("bepinex/plugins") }) { return (strip, p) }
            if folders.contains(where: { $0.lowercased() == "melonloader" }) { return (strip, folders.first { $0.lowercased() == "mods" } ?? "Mods") }
            return (strip, exeFolder)
        }
        if ends.contains("asi") { return (strip, exeFolder) }
        return (strip, folders.filter { ["mods", "addons"].contains(($0 as NSString).lastPathComponent.lowercased()) }.min { $0.count < $1.count } ?? "")
    }

    // MARK: On and off

    func turnOn(_ mod: GameMod, others: [GameMod]) throws {
        let mine = Set(mod.files.map { $0.lowercased() })
        if let o = others.first(where: { $0.id != mod.id && $0.isOn && !mine.isDisjoint(with: $0.files.map { $0.lowercased() }) }) { throw ModError.clash(o.name) }
        // What was done so far, to undo exactly that when something fails (a full disk, a file in use).
        var moved: [String] = [], placed: [String] = []
        let takes = mod.files.filter { fm.fileExists(atPath: game.appending(path: $0).path) || fm.fileExists(atPath: originals.appending(path: $0).path) }
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try JSONEncoder().encode(takes).write(to: note(mod), options: .atomic)
        do {
            for f in mod.files {
                let dst = game.appending(path: f), kept = originals.appending(path: f)
                try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: kept.path) {
                    // Left from a time that was cut off in the middle: that one is the game's, and what lies there the mod's.
                    if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
                    moved.append(f)
                } else if fm.fileExists(atPath: dst.path) {
                    try fm.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.moveItem(at: dst, to: kept)
                    moved.append(f)
                }
                placed.append(f)
                try fm.copyItem(at: copy(mod).appending(path: f), to: dst)
            }
        } catch {
            for f in placed { try? fm.removeItem(at: game.appending(path: f)) }
            for f in moved { try? fm.moveItem(at: originals.appending(path: f), to: game.appending(path: f)) }
            throw error
        }
    }

    /// `updated`: the game got a new version since, so a file that is neither the mod's nor the old one is the game's own.
    func turnOff(_ mod: GameMod, updated: Bool = false) throws {
        let took = replaced(mod)
        for f in mod.files {
            let dst = game.appending(path: f), kept = originals.appending(path: f), own = copy(mod).appending(path: f)
            let had = fm.fileExists(atPath: kept.path)
            if fm.fileExists(atPath: dst.path) {
                if fm.contentsEqual(atPath: dst.path, andPath: own.path) { try fm.removeItem(at: dst) }
                else if had, updated || fm.contentsEqual(atPath: dst.path, andPath: kept.path) { try fm.removeItem(at: kept); continue }   // the game's own again
                else if !had, took.contains(f) { continue }   // came back already, before this was cut off
                else {
                    // Medium's copy may be gone (cleaned up by hand): the mod still has to come out of the game.
                    if fm.fileExists(atPath: own.path) { try fm.removeItem(at: own) } else { try fm.createDirectory(at: own.deletingLastPathComponent(), withIntermediateDirectories: true) }
                    try fm.moveItem(at: dst, to: own)
                }   // settings changed while playing go with the mod
            }
            if had { try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true); try fm.moveItem(at: kept, to: dst) }
            var up = dst.deletingLastPathComponent()
            while up.path.hasPrefix(game.path + "/"), (try? fm.contentsOfDirectory(atPath: up.path))?.isEmpty == true { try fm.removeItem(at: up); up = up.deletingLastPathComponent() }
        }
    }

    /// Every mod off, so the game stands as it came. Medium's copies stay.
    /// `comesBack`: only for an update of the game (`comeBack`).
    func putBack(comesBack: Bool = false) throws {
        var mods = read()
        for i in mods.indices where mods[i].isOn { try turnOff(mods[i]); mods[i].isOn = false; mods[i].comesBack = comesBack ? true : nil; try save(mods) }
    }

    /// The mods that made way for an update go in again, oldest first.
    func comeBack() throws {
        var mods = read()
        for i in mods.indices.reversed() where mods[i].comesBack == true {
            mods[i].comesBack = nil
            if !mods[i].isOn { try turnOn(mods[i], others: mods); mods[i].isOn = true }
            try save(mods)
        }
    }

    /// After an update of the game: switched-on mods go in again, oldest first, and the game's new files are kept for later.
    /// Returns how many mods needed it.
    func placeAgain() throws -> Int {
        let mods = read().filter(\.isOn).reversed()
        var n = 0
        for m in mods {
            var touched = false
            for f in m.files {
                let dst = game.appending(path: f), own = copy(m).appending(path: f), kept = originals.appending(path: f)
                guard fm.fileExists(atPath: own.path), !fm.contentsEqual(atPath: dst.path, andPath: own.path) else { continue }
                if fm.fileExists(atPath: dst.path) {
                    // No original kept: the file is the mod's own and was changed while playing.
                    guard fm.fileExists(atPath: kept.path) else { continue }
                    try fm.removeItem(at: kept)
                    try fm.moveItem(at: dst, to: kept)
                }
                try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: own, to: dst)
                touched = true
            }
            if touched { n += 1 }
        }
        return n
    }

    func remove(_ mod: GameMod, updated: Bool = false) throws {
        if mod.isOn { try turnOff(mod, updated: updated) }
        if fm.fileExists(atPath: copy(mod).path) { try fm.trashItem(at: copy(mod), resultingItemURL: nil) }
        try? fm.removeItem(at: note(mod))
    }

    /// Files Windows would otherwise answer with its own: loaders like BepInEx hide behind them.
    func stoodIn(_ mod: GameMod) -> [String] {
        let known: Set = ["winhttp", "version", "winmm", "dinput8", "dsound", "wininet"]
        return mod.files.filter { ($0 as NSString).deletingLastPathComponent.lowercased() == exeFolder.lowercased() && $0.lowercased().hasSuffix(".dll") }
            .map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased() }.filter(known.contains)
    }
}

extension LibraryStore {
    func modFolder(_ g: Game) -> ModFolder? {
        guard !g.isMacProgram, !g.exePath.isEmpty || g.steamAppID != nil else { return nil }
        let exe = URL(filePath: g.exePath).deletingLastPathComponent()
        let root = g.steamAppID.flatMap { steamInstalled[$0]?.installDir } ?? exe
        guard FileManager.default.fileExists(atPath: root.path) else { return nil }
        let below = exe.path.hasPrefix(root.path + "/") ? String(exe.path.dropFirst(root.path.count + 1)) : ""
        return ModFolder(game: root, home: Paths.support.appending(path: "Mods/\(g.id.uuidString)", directoryHint: .isDirectory), exeFolder: below)
    }

    /// Wine takes its own DLLs first unless told otherwise, per program.
    func updateLoaders(_ g: Game, _ folder: ModFolder, before: [GameMod], after: [GameMod]) async {
        guard usesRosetta, let b = bottle(g.bottleID) else { return }
        let old = Set(before.filter(\.isOn).flatMap(folder.stoodIn)), new = Set(after.filter(\.isOn).flatMap(folder.stoodIn))
        for d in new.subtracting(old) { try? await RosettaRuntime.preferOwn(d, exe: g.exeName, true, bottle: b) }
        for d in old.subtracting(new) { try? await RosettaRuntime.preferOwn(d, exe: g.exeName, false, bottle: b) }
    }

    func toggleGoal(_ goal: String, in id: Game.ID) {
        guard let i = games.firstIndex(where: { $0.id == id }) else { return }
        if let k = games[i].goals.firstIndex(of: goal) { games[i].goals.remove(at: k) } else { games[i].goals = (games[i].goals + [goal]).suffix(3) }
        saveSoon()
    }
}
