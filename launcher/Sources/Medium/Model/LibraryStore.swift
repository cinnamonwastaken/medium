import Foundation
import Observation

/// What the sidebar can select.
enum SidebarItem: Hashable {
    case allGames, recent, favorites, problems
    case bottle(Bottle.ID)
    case steam
    case runtime, systemCheck
}

@MainActor @Observable
final class LibraryStore {
    var games: [Game] = []
    var bottles: [Bottle] = []
    var running: [Game.ID: Process] = [:]
    var runtime: [RuntimeComponent] = []
    var checks: [SystemCheck] = []
    var lastError: String?

    // Steam
    var steamOwned: [SteamApp] = []
    var steamInstalled: [Int: InstalledSteamApp] = [:]
    var steamDetails: [Int: SteamStoreDetails] = [:]
    var steamLoading = false
    var steamError: String?
    var busy: Set<String> = []
    /// Games during which the Mac reached a serious thermal state (hint only, nothing changes).
    var ranHot: Set<Game.ID> = []
    private var thermalObserver: NSObjectProtocol?
    private var stopping: Set<Game.ID> = []
    private var saveTask: Task<Void, Never>?

    // Runtime download (LibraryStore+Runtime.swift)
    var runtimeInstall: RuntimeInstallPhase = .idle
    var runtimeOffer: RuntimeManifest?
    var installedRuntime: InstalledRuntime? = RuntimeInstaller.installed
    var runtimeTask: Task<Void, Never>?

    init() {
        load()
        refreshSystem()
    }

    // MARK: Persistence

    func load() {
        let url = Paths.library
        guard FileManager.default.fileExists(atPath: url.path) else {
            bottles = [Bottle(name: "Standard")]
            save()
            try? GameLauncher.setUp(bottles[0])
            return
        }
        do {
            let snap = try JSONDecoder().decode(LibrarySnapshot.self, from: Data(contentsOf: url))
            games = snap.games
            bottles = snap.bottles.isEmpty ? [Bottle(name: "Standard")] : snap.bottles
            if snap.skipped > 0 {
                let copy = keepCopy(of: url)
                lastError = "\(snap.skipped) Einträge der Mediathek waren unlesbar und fehlen. Die alte Datei liegt als „\(copy)“ im Medium-Ordner."
            }
        } catch {
            // Not saved here: the next save writes a new file, the copy keeps the old one.
            let copy = keepCopy(of: url)
            bottles = [Bottle(name: "Standard")]
            lastError = "Die Mediathek konnte nicht gelesen werden. Die alte Datei liegt als „\(copy)“ im Medium-Ordner."
        }
    }

    /// Dated copy of a library file before anything could overwrite it. Returns its file name.
    private func keepCopy(of url: URL) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        let copy = url.deletingLastPathComponent().appending(path: "library-\(f.string(from: .now)).json")
        try? FileManager.default.copyItem(at: url, to: copy)
        return copy.lastPathComponent
    }

    func save() {
        do {
            try FileManager.default.createDirectory(at: Paths.profiles, withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(LibrarySnapshot(games: games, bottles: bottles)).write(to: Paths.library, options: .atomic)
            for g in games {
                try ProfileEnvironment.toml(g.profile, exeName: g.exeName)
                    .write(to: Paths.profiles.appending(path: "\(g.exeName).toml"), atomically: true, encoding: .utf8)
            }
        } catch {
            lastError = "Die Mediathek konnte nicht gesichert werden: \(error.localizedDescription)"
        }
    }

    func refreshSystem() {
        checks = SystemCheck.all()
        runtime = RuntimeLayout().scan(chip: SystemInfo.chip)
        scanInstalledSteamApps()
    }

    /// Components this Mac actually needs (MoltenVK only below M3, KosmicKrisp only from M3).
    var missingRuntime: [RuntimeComponent] {
        let chip = SystemInfo.chip
        return runtime.filter { c in
            guard c.status == .missing || c.status == .wrongArch else { return false }
            switch c.kind {
            case .moltenvk: return !chip.supportsKosmicKrisp
            case .kosmickrisp: return chip.supportsKosmicKrisp
            default: return true
            }
        }
    }

    var runtimeReady: Bool {
        runtime.contains { $0.kind == .wine && $0.status == .installed }
            && runtime.contains { $0.kind == .fex && $0.status == .installed }
    }

    // MARK: Queries

    func games(for item: SidebarItem) -> [Game] {
        let list: [Game]
        switch item {
        case .allGames: list = games
        case .recent: list = games.filter { $0.lastPlayed != nil }.sorted { $0.lastPlayed! > $1.lastPlayed! }
        case .favorites: list = games.filter(\.favorite)
        case .problems: list = games.filter { if case .failed = $0.lastResult { true } else { false } }
        case .bottle(let id): list = games.filter { $0.bottleID == id }
        case .steam, .runtime, .systemCheck: list = []
        }
        return item == .recent ? list : list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func bottle(_ id: Bottle.ID) -> Bottle? { bottles.first { $0.id == id } }

    // MARK: Edits

    @discardableResult
    func addGame(name: String, exe: URL, bottleID: Bottle.ID) -> Game {
        var game = Game(name: name, exePath: exe.path, bottleID: bottleID)
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "defaultTSO"), let tso = TSOMode(rawValue: raw) { game.profile.tso = tso }
        game.profile.metalHUD = defaults.bool(forKey: "showHUDByDefault")
        let bundled = Paths.profiles.appending(path: "\(exe.lastPathComponent).toml")
        if let text = try? String(contentsOf: bundled, encoding: .utf8) {
            game.profile = ProfileEnvironment.profile(fromTOML: text)
        }
        games.append(game)
        save()
        return game
    }

    func update(_ game: Game) {
        guard let i = games.firstIndex(where: { $0.id == game.id }), games[i] != game else { return }
        games[i] = game
        saveSoon()
    }

    /// Coalesces bursts of edits (typing in a text field) into one disk write.
    func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func remove(_ ids: Set<Game.ID>) {
        games.removeAll { ids.contains($0.id) }
        save()
    }

    @discardableResult
    func addBottle(name: String, version: WindowsVersion) -> Bottle {
        let b = Bottle(name: name, windowsVersion: version)
        bottles.append(b)
        save()
        do { try GameLauncher.setUp(b) } catch { lastError = error.localizedDescription }
        return b
    }

    /// Removes a bottle and moves its Windows folder to the Trash (recoverable).
    func removeBottle(_ id: Bottle.ID) {
        guard let b = bottle(id) else { return }
        guard games.allSatisfy({ $0.bottleID != id }), bottles.count > 1 else {
            lastError = "Eine Flasche mit Spielen kann nicht entfernt werden. Verschiebe oder entferne die Spiele zuerst."
            return
        }
        if FileManager.default.fileExists(atPath: b.prefixURL.path) {
            do { try FileManager.default.trashItem(at: b.prefixURL, resultingItemURL: nil) }
            catch { lastError = "Der Ordner der Flasche konnte nicht in den Papierkorb gelegt werden: \(error.localizedDescription)"; return }
        }
        bottles.removeAll { $0.id == id }
        save()
    }

    // MARK: Play

    func play(_ id: Game.ID) {
        guard var game = games.first(where: { $0.id == id }), running[id] == nil,
              let bottle = bottle(game.bottleID) else { return }
        do {
            let p = try GameLauncher.launch(game, bottle: bottle)
            running[id] = p
            watchThermals()
            game.lastPlayed = .now
            game.lastResult = .ok
            p.terminationHandler = { [weak self] proc in
                let status = proc.terminationStatus
                Task { @MainActor in
                    guard let self else { return }
                    self.running[id] = nil
                    let userStopped = self.stopping.remove(id) != nil
                    if status != 0, !userStopped, var g = self.games.first(where: { $0.id == id }) {
                        g.lastResult = .failed("Beendet mit Status \(status)")
                        self.update(g)
                    }
                }
            }
        } catch {
            game.lastResult = .failed(error.localizedDescription)
            lastError = error.localizedDescription
        }
        update(game)
    }

    /// Event-driven (no polling): macOS posts this when the thermal state changes.
    private func watchThermals() {
        guard thermalObserver == nil else { return }
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            let state = ProcessInfo.processInfo.thermalState
            Task { @MainActor in
                guard let self else { return }
                if state == .serious || state == .critical { self.ranHot.formUnion(self.running.keys) }
                if self.running.isEmpty, let o = self.thermalObserver {
                    NotificationCenter.default.removeObserver(o); self.thermalObserver = nil
                }
            }
        }
    }

    func stop(_ id: Game.ID) {
        guard let p = running[id] else { return }
        stopping.insert(id)
        p.terminate()
    }
}
