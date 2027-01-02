import AppKit
import Observation

/// A page of the window. Game pages open on top of a catalogue.
enum Place: Hashable {
    case home
    case allGames, recent, favorites, problems
    case bottle(Bottle.ID)
    case collection(GameCollection.ID)
    case steam
    case downloads, settings
    case shop, wishes, friends
}

@MainActor @Observable
final class LibraryStore {
    var games: [Game] = [] { didSet {
        if !oldValue.elementsEqual(games, by: { $0.id == $1.id && $0.steamAppID == $1.steamAppID && $0.coverURL == $1.coverURL }) { updateCatalog() }
    } }
    var bottles: [Bottle] = []
    var collections: [GameCollection] = []
    var starred: Set<String> = []
    /// Playing, finished, later (Marks.swift).
    var stages: [String: String] = [:]
    /// When each owned game was first seen in the account (Refund.swift).
    var refundSeen: [String: Double]?
    @ObservationIgnored var refundWatch: Task<Void, Never>?
    /// Nearly finished games (AlmostDone.swift).
    var almostDone: [AlmostDone.Entry] = []
    @ObservationIgnored var almostRecords: [Int: AlmostDone.Record]?
    @ObservationIgnored var almostAsked = (day: "", count: 0)
    @ObservationIgnored var almostBusy = false
    /// This week's card on the start page (SecondChance.swift).
    var secondChance = SecondChance.State()
    /// Measured sessions per game, read when first asked for (LibraryStore+Play.swift).
    var sessions: [Game.ID: [PlaySession]] = [:]
    /// Why the last start failed, per game.
    var diagnoses: [Game.ID: Diagnosis] = [:]
    var fixing: Set<Game.ID> = []
    /// What Medium repaired by itself after a crash (PlayCare.swift), and games it has already tried that with.
    var repairs: [Game.ID: Repair] = [:]
    @ObservationIgnored var mended: Set<Game.ID> = []
    /// The lowest limit a hot Mac needed in the last round.
    var cooled: [Game.ID: Int] = [:]
    let free = FreeGames()
    let care = PlayCare()
    /// Pictures taken in this round (GameShots.swift).
    @ObservationIgnored var pictures: [Game.ID: [URL]] = [:]
    /// The round that just ended, until its card was seen (Recap.swift).
    var recap: Recap?
    @ObservationIgnored var pauses: [Game.ID: Pauses] = [:]
    /// Frozen by the user (QuickMenu.swift).
    var paused: Set<Game.ID> = []
    var running: [Game.ID: Process] = [:]
    /// Games that run without a process of Medium's own (LibraryStore+Running.swift), and since when.
    var adopted: [Game.ID: Date] = [:]
    /// How the first program of an adopted game left, when that was no clean end.
    @ObservationIgnored private var leftWith: [Game.ID: Int32] = [:]
    /// The library could neither be read nor copied: nothing is written over it.
    @ObservationIgnored private var keepsOldLibrary = false
    @ObservationIgnored var adoptWatch: Task<Void, Never>?
    /// Starts Steam has been sitting on for a while.
    var slowStarts: Set<Game.ID> = [] { didSet { if slowStarts != oldValue { hush() } } }
    /// Given up by the user although Steam may still bring them.
    @ObservationIgnored var cancelled: [Game.ID: Date] = [:]
    var runtime: [RuntimeComponent] = []
    var checks: [SystemCheck] = []
    var lastError: String?

    // Steam
    /// Own covers of Steam games that are not installed, so not among `games`; one that joins them takes its cover along.
    var steamCovers = (UserDefaults.standard.dictionary(forKey: "steamCovers") as? [String: String] ?? [:]) {
        didSet { if steamCovers != oldValue { UserDefaults.standard.set(steamCovers, forKey: "steamCovers"); updateCatalog() } }
    }
    /// Lent by the Steam family; not part of `steamOwned`, so that numbers and comparisons stay one's own.
    var steamFamily: [SteamApp] = [] { didSet { if steamFamily != oldValue { updateCatalog() } } }
    var steamOwned: [SteamApp] = [] { didSet { if steamOwned != oldValue { updateCatalog() } } }
    /// Finished installs only; what is still loading is in `steamDownloads` (Downloads.swift).
    var steamInstalled: [Int: InstalledSteamApp] = [:] { didSet { if steamInstalled != oldValue { updateCatalog() } } }
    var steamDownloads: [SteamDownload] = [] { didSet {
        if oldValue.map(\.appID) != steamDownloads.map(\.appID) { updateCatalog() }
    } }
    /// Both follow from the ones above (`updateCatalog`), in the same order.
    var steamCatalog: [SteamApp] = [] { didSet { steamByID = Dictionary(steamCatalog.map { ($0.appID, $0) }, uniquingKeysWith: { a, _ in a }) } }
    /// The same by number: every cover asks for its game.
    private(set) var steamByID: [Int: SteamApp] = [:]
    var steamEntries: [CatalogEntry] = []
    /// Suggestions that fit the user's answers (Taste.swift).
    var picks: [CatalogEntry] = []
    var taste = Taste.load() { didSet { if taste != oldValue { taste.save() } } }
    /// Downloads that finished while Medium was open.
    var finishedDownloads: Set<Int> = []
    /// Apps Steam reports as running.
    var steamRunning: Set<Int> = []
    /// How the last run of a game ended, for "Find Startup Problem".
    @ObservationIgnored var lastExit: [Game.ID: Int32] = [:]
    @ObservationIgnored var steamWatch: Task<Void, Never>?
    @ObservationIgnored var steamExpected = Date.distantPast
    /// Steam for Windows is open, and Medium is closing it right now.
    var steamOpen = false
    var closingSteam = false
    /// Steam clients that were asked to go and have not gone yet.
    @ObservationIgnored var steamLeaving: [Bottle.ID: Task<Bool, Never>] = [:]
    @ObservationIgnored var closedWatch: Task<Void, Never>?
    /// Steam fetches its own files (first start, client update): its window comes later.
    var steamSettingUp = false
    @ObservationIgnored var steamSwapped = Date.distantPast
    /// Steam that Medium started because a game page was opened, and nothing was played yet.
    @ObservationIgnored var headStarted: (bottle: Bottle.ID, at: Date, settings: [String: String])?
    @ObservationIgnored var warming: Set<Game.ID> = []
    /// What Steam was last asked to do, repeated when it has to start again soon after.
    @ObservationIgnored var steamRequest: [Bottle.ID: [String]] = [:] { didSet { steamAsked = .now } }
    @ObservationIgnored var steamAsked = Date.distantPast
    @ObservationIgnored private var hushed: Set<Bottle.ID> = []
    @ObservationIgnored private var hushMarks: [Bottle.ID: UUID] = [:]
    /// Updates whose mods are being put in, or could not be.
    @ObservationIgnored var modsTried: [Game.ID: String] = [:]
    @ObservationIgnored var rescanned: Set<Game.ID> = []
    /// Steam games Medium started, waiting for Steam to report them.
    @ObservationIgnored var steamStarts: [Game.ID: Date] = [:] { didSet { if Set(steamStarts.keys) != Set(oldValue.keys) { hush() } } }
    /// Which start of a game is the latest one.
    @ObservationIgnored private var startTurn: [Game.ID: Int] = [:]
    @ObservationIgnored private var startCount = 0
    @ObservationIgnored var looks = (asked: 0, applied: 0)
    @ObservationIgnored private var awake: (any NSObjectProtocol)?
    /// Where in its Steam client's log a game's last start begins.
    @ObservationIgnored var logStart: [Game.ID: UInt64] = [:]
    /// Bottles whose Steam was started again once because its windows never came.
    @ObservationIgnored var steamFetching: [Bottle.ID: Task<Void, Error>] = [:]
    @ObservationIgnored var steamUnstuck: Set<Bottle.ID> = []
    @ObservationIgnored var startedAt: [Game.ID: Date] = [:]
    var steamDetails: [Int: SteamStoreDetails] = [:]
    /// Unlocked / total Steam achievements per app, loaded when a game page shows (nil = none).
    var steamAchievements: [Int: AchievementProgress?] = [:]
    /// Every achievement of a game with the user's own marked, loaded by its page.
    var achievementLists: [Int: [SteamAchievement]] = [:]
    let shop = Shop()
    /// Medium Mini: rules for a child (Family.swift), and its rows for the start page.
    let family = Family()
    let playLog = PlayLog()
    var juniorShelves: [HomeShelf] = []
    /// Per category what is open to the child: own games, then ones to discover.
    var juniorGames: [JuniorTopic: [CatalogEntry]] = [:]
    /// The category chosen on the start page; nil = all games.
    var juniorTopic: JuniorTopic?
    @ObservationIgnored var juniorFindsFor: AgeGroup?
    @ObservationIgnored var juniorFinds: [(JuniorTopic, [CatalogEntry])] = []
    /// Suggestions in rows of their own, each with a reason (SteamPicks.swift).
    var pickRows: [PickRow] = []
    var homeOrder = HomeOrder.saved { didSet { if homeOrder != oldValue { homeOrder.save() } } }
    /// Steam's facts about the user's own games, for "Pick for me".
    @ObservationIgnored var ownFacts: [Int: GameFacts] = [:]
    @ObservationIgnored private let reminder = PlayReminder()
    var steamLoading = false
    /// The list came from Steam in this session (not only from the cache on disk).
    var steamIsFresh = false
    var steamError: String?
    /// Signed in once, but Steam no longer accepts it: offer the QR code again.
    var steamSignInExpired = false
    /// What Steam last said about a family.
    enum FamilyState { case asking, silent, none, member }
    var familyState = FamilyState.asking
    var busy: Set<String> = []
    /// Games during which the Mac reached a serious thermal state (hint only, nothing changes).
    var ranHot: Set<Game.ID> = []
    private var thermalObserver: NSObjectProtocol?
    private var stopping: Set<Game.ID> = []
    private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var writtenProfiles: [URL: String] = [:]

    // Runtime download (LibraryStore+Runtime.swift)
    var runtimeInstall: RuntimeInstallPhase = .idle
    var runtimeOffer: RuntimeManifest?
    var installedRuntime: InstalledRuntime? = RuntimeInstaller.installed
    var runtimeTask: Task<Void, Never>?

    /// Path B: the Linux VM. Used when neither the native runtime (Path A) nor Rosetta can run.
    let vm = VMManager()
    /// Rosetta fallback (x86-64 Wine on the Mac), preferred over the VM when installed.
    let rosetta = RosettaRuntime()
    /// Games whose start is under way (the VM may still be booting).
    var launching: Set<Game.ID> = []

    init() {
        rosetta.afterInstall = { [weak self] in
            guard let b = self?.bottles.first else { return }
            try await Task.detached { try await RosettaRuntime.warmUp(b) }.value
        }
        load()
        refreshSystem()
        loadSteamCache()   // the start page shows Steam games before anything is fetched
        watchSteam()
        Task.detached(priority: .utility) { Self.wakeFrozen() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.paused.isEmpty == false { Self.wakeFrozen() }
                if !Preferences.closesSteam { self?.leaveHeadStart() }
            }
        }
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
            collections = snap.collections
            starred = snap.starred ?? []
            stages = snap.stages ?? [:]
            bottles = snap.bottles.isEmpty ? [Bottle(name: "Standard")] : snap.bottles
            // A game without its bottle could never start: the first one takes it.
            for i in games.indices where !bottles.contains(where: { $0.id == games[i].bottleID }) { games[i].bottleID = bottles[0].id }
            if snap.skipped > 0 {
                if let copy = keepCopy(of: url) { lastError = L("\(snap.skipped) Einträge der Mediathek waren unlesbar und fehlen. Die alte Datei liegt als „\(copy)“ im Medium-Ordner.") }
            }
        } catch {
            // Not saved here: the next save writes a new file, the copy keeps the old one.
            let copy = keepCopy(of: url)
            Reports.problem(.library, error)
            bottles = [Bottle(name: "Standard")]
            if let copy { lastError = L("Die Mediathek konnte nicht gelesen werden. Die alte Datei liegt als „\(copy)“ im Medium-Ordner.") }
        }
    }

    /// Dated copy of a library file before anything could overwrite it. nil = there is none, then nothing gets saved.
    private func keepCopy(of url: URL) -> String? {
        if let name = Paths.keepCopy(of: url) { return name }
        keepsOldLibrary = true
        lastError = L("Die Mediathek ist beschädigt und ließ sich nicht sichern. Medium speichert nichts, bis du es neu startest. Prüf den freien Speicher.")
        return nil
    }

    func save() {
        guard !keepsOldLibrary else { return }
        do {
            try FileManager.default.createDirectory(at: Paths.profiles, withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(LibrarySnapshot(games: games, bottles: bottles, collections: collections, starred: starred, stages: stages)).write(to: Paths.library, options: .atomic)
            for g in games where !g.isMacProgram {
                // Every change of any game comes by here: only what is different goes to the disk.
                let text = ProfileEnvironment.toml(g.profile, exeName: g.exeName), file = Paths.profiles.appending(path: "\(g.exeName).toml")
                guard writtenProfiles[file] != text else { continue }
                try text.write(to: file, atomically: true, encoding: .utf8)
                writtenProfiles[file] = text
            }
        } catch {
            Reports.problem(.library, error)
            lastError = L("Die Mediathek konnte nicht gesichert werden: \(error.localizedDescription)")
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

    /// Native Wine + FEX are installed (Path A; needs the signed loader to start, see CLAUDE.md V1).
    var nativeReady: Bool {
        runtime.contains { $0.kind == .wine && $0.status == .installed }
            && runtime.contains { $0.kind == .fex && $0.status == .installed }
    }

    enum Backend { case native, rosetta, vm }

    /// Native runtime first (Path A), then Rosetta when installed and chosen, then the Linux VM.
    var backend: Backend {
        if nativeReady { return .native }
        // Without the VM's programs on this Mac there is nothing to prefer over Rosetta.
        return rosetta.isReady && (rosetta.preferred || !offersVM) ? .rosetta : .vm
    }
    var usesVM: Bool { backend == .vm }
    /// The Linux VM needs programs a shared copy of Medium does not bring; there it stays out of sight.
    var offersVM: Bool { vm.isSetUp || vm.missingTools.isEmpty }
    var usesRosetta: Bool { backend == .rosetta }

    var runtimeReady: Bool { nativeReady || usesRosetta || vm.isSetUp }

    /// Windows programs can start now or after an automatic VM setup (no step for the user).
    var canRunWindows: Bool { nativeReady || usesRosetta || vm.missingTools.isEmpty }

    /// Runs one Wine command in a bottle with whichever backend is active.
    func runWine(_ args: [String], in bottle: Bottle) async throws -> Int32 {
        if usesRosetta { return try await RosettaRuntime.run(args, in: bottle) }
        if usesVM { return try await vm.runWine(args, in: bottle) }
        return try await GameLauncher.runWine(args, in: bottle)
    }

    // MARK: Queries

    func games(for item: Place) -> [Game] {
        let list: [Game]
        switch item {
        case .allGames: list = games
        case .recent: list = games.filter { $0.lastPlayed != nil }.sorted { $0.lastPlayed! > $1.lastPlayed! }
        case .favorites: list = games.filter(\.favorite)
        case .problems: list = games.filter { if case .failed = $0.lastResult { true } else { false } }
        case .bottle(let id): list = games.filter { $0.bottleID == id }
        case .collection(let id): list = games(in: id)
        case .home, .steam, .downloads, .settings, .shop, .wishes, .friends: list = []
        }
        return item == .recent ? list : list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Where Steam is, or would go.
    var steamHome: Bottle? { bottles.first { SteamLocal.hasSteam($0) } ?? bottles.first }
    func bottle(_ id: Bottle.ID) -> Bottle? { bottles.first { $0.id == id } }

    // MARK: Edits

    @discardableResult
    func addGame(name: String, exe: URL, bottleID: Bottle.ID) -> Game {
        var game = Game(name: name, exePath: exe.path, bottleID: bottleID)
        if let raw = UserDefaults.standard.string(forKey: Preferences.Key.defaultTSO), let tso = TSOMode(rawValue: raw) { game.profile.tso = tso }
        Preferences.applyDefaults(to: &game.profile)
        // A game added again gets its old settings back; one that only shares a common name
        // ("Game.exe") with another must not take that game's.
        let bundled = Paths.profiles.appending(path: "\(exe.lastPathComponent).toml")
        if !games.contains(where: { $0.exeName == exe.lastPathComponent }), let text = try? String(contentsOf: bundled, encoding: .utf8) {
            game.profile = ProfileEnvironment.profile(fromTOML: text)
        }
        game.trackpad = .standard
        games.append(game)
        save()
        return game
    }

    /// Settings → Games → "apply to all games".
    func applyDefaultsToAllGames() {
        for i in games.indices { Preferences.applyDefaults(to: &games[i].profile) }
        save()
    }

    func update(_ game: Game) {
        guard let i = games.firstIndex(where: { $0.id == game.id }), games[i] != game else { return }
        if games[i].padMap != game.padMap, let b = bottle(game.bottleID) { game.padMap.write(for: game.exeName, in: b) }
        games[i] = game
        saveSoon()
    }

    /// Changes single fields of the entry as it is now. After an `await`, never write an older copy back.
    func modify(_ id: Game.ID, _ change: (inout Game) -> Void) {
        guard var g = games.first(where: { $0.id == id }) else { return }
        change(&g)
        update(g)
    }

    /// Coalesces bursts of edits (typing in a text field) into one disk write.
    func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveTask = nil
            self?.save()
        }
    }

    /// Medium quits: what `saveSoon` still holds goes to the disk.
    func saveNow() {
        guard let t = saveTask else { return }
        t.cancel(); saveTask = nil
        save()
    }

    func remove(_ asked: Set<Game.ID>) {
        var ids = asked
        // Without its entry nobody could end the game any more, and its files are in use.
        if let g = games.first(where: { ids.contains($0.id) && (isRunning($0.id) || launching.contains($0.id)) }) {
            lastError = L("„\(g.name)“ läuft gerade. Beende das Spiel, dann lässt es sich entfernen.")
            return
        }
        for g in games where ids.contains(g.id) {
            // The game's own files come back while Medium still knows which they are.
            do { try modFolder(g)?.putBack() } catch {
                ids.remove(g.id)
                lastError = L("Die Mods von „\(g.name)“ ließen sich nicht ausschalten. Das Spiel bleibt in der Mediathek. \(error.localizedDescription)")
                continue
            }
            // Copies of its mods: nobody would find them again. With a list that cannot be read, the game's own files may still lie there: that folder stays.
            if let f = modFolder(g), !f.isDamaged, FileManager.default.fileExists(atPath: f.home.path) { try? FileManager.default.trashItem(at: f.home, resultingItemURL: nil) }
            CoverStore.remove(g.cover)
        }
        // (Steam games stay in "steamAutoAdded", so they do not come back by themselves.)
        for i in collections.indices { collections[i].gameIDs.subtract(ids) }
        games.removeAll { ids.contains($0.id) }
        save()
    }

    @discardableResult
    func addBottle(name: String, version: WindowsVersion) -> Bottle {
        let b = Bottle(name: name, windowsVersion: version)
        bottles.append(b)
        save()
        if usesVM || usesRosetta {
            // The VM and Rosetta's Wine create the prefix on first use; the folder must exist for sharing.
            try? FileManager.default.createDirectory(at: b.prefixURL, withIntermediateDirectories: true)
        } else {
            do { try GameLauncher.setUp(b) } catch { lastError = error.localizedDescription }
        }
        return b
    }

    /// Removes a bottle and moves its Windows folder to the Trash (recoverable).
    func removeBottle(_ id: Bottle.ID) {
        Task {
            guard let b = bottle(id) else { return }
            // Programs that still run would go on writing into the folder in the Trash.
            guard await Task.detached(operation: { RosettaRuntime.endWaiting(in: b) }).value else { lastError = RosettaError.inUse.localizedDescription; return }
            throwAway(id)
        }
    }

    private func throwAway(_ id: Bottle.ID) {
        guard let b = bottle(id) else { return }
        guard games.allSatisfy({ $0.bottleID != id }), bottles.count > 1 else {
            lastError = L("Eine Flasche mit Spielen kann nicht entfernt werden. Verschiebe oder entferne die Spiele zuerst.")
            return
        }
        if FileManager.default.fileExists(atPath: b.prefixURL.path) {
            do { try FileManager.default.trashItem(at: b.prefixURL, resultingItemURL: nil) }
            catch { lastError = L("Der Ordner der Flasche konnte nicht in den Papierkorb gelegt werden: \(error.localizedDescription)"); return }
        }
        bottles.removeAll { $0.id == id }
        save()
        watchSteam()
    }

    // MARK: Play

    func play(_ id: Game.ID) {
        guard let game = games.first(where: { $0.id == id }), !isRunning(id), !launching.contains(id), isAllowed(entry(game), toPlay: true, then: { [weak self] in self?.play(id) }) else { return }
        if game.isMacProgram { startOnMac(game); return }
        guard let bottle = bottle(game.bottleID) else {
            lastError = L("Die Flasche dieses Spiels fehlt. Wähle in den Spieleinstellungen eine andere.")
            return
        }
        guard canRunWindows else { lastError = RosettaError.notInstalled.localizedDescription; return }
        if let d = download(for: game.steamAppID), !d.isUpdate {
            lastError = L("„\(game.name)“ wird noch geladen.")
            return
        }
        Trail.step(.play)
        Reports.way = "\(backend)"
        diagnoses[id] = nil; lastExit[id] = nil
        ranHot.remove(id)
        cooled[id] = nil
        if !mended.contains(id) { repairs[id] = nil }
        launching.insert(id)
        Timing.starts(id)
        startCount += 1
        let turn = startCount
        startTurn[id] = turn
        // Given up, and perhaps started again since: this start has no say any more.
        let current = { [weak self] in self.map { $0.startTurn[id] == turn && $0.launching.contains(id) } ?? false }
        Task {
            do {
                switch backend {
                case .rosetta: try await startWithRosetta(game, bottle: bottle, current: current)
                case .vm: try await startInVM(game, bottle: bottle, current: current)
                case .native: track(try GameLauncher.launch(game, bottle: bottle), id: id)
                }
                guard startTurn[id] == turn, launching.contains(id) || isRunning(id) else { return }
                modify(id) { $0.lastPlayed = .now; $0.lastResult = .ok }
                if steamStarts[id] == nil { launching.remove(id) }
            } catch {
                guard startTurn[id] == turn else { return }
                launching.remove(id)
                Timing.runs(id, ok: false)
                modify(id) { $0.lastResult = .failed(error.localizedDescription) }
                if usesRosetta { await diagnose(id) }
                Reports.problem(.start, error, game: game, cause: diagnoses[id]?.fix, log: await recentLog(id))
                if diagnoses[id]?.fix == nil { lastError = error.localizedDescription }
            }
        }
    }

    private func startWithRosetta(_ game: Game, bottle: Bottle, current: () -> Bool) async throws {
        await steamGone(in: bottle.id)
        if game.steamAppID != nil, !SteamLocal.hasSteam(bottle) {
            Timing.forget(game.id)
            await installSteamClient(in: bottle.id)
            guard SteamLocal.hasSteam(bottle) else { throw RosettaError.noSteam }
        }
        try await RosettaRuntime.prepareBottle(bottle)
        if game.steamAppID != nil { try await fetchSteamClient(in: bottle) }
        // Settings may have changed while Steam was being installed.
        let game = games.first { $0.id == game.id } ?? game
        // Steam waits with the settings of the game whose page was open. For another game with other ones it starts anew.
        // Never under a running game or a download.
        if let h = headStarted, h.bottle == bottle.id, steamRunning.isEmpty, steamDownloads.isEmpty, steamRequest[bottle.id] == ["-silent"], game.steamAppID != nil,
           h.settings != ProfileEnvironment.rosetta(game.profile, power: .current) {
            headStarted = nil
            await quitSteam(in: bottle)
        }
        await prepareMeasuring(game, bottle: bottle)
        let ready = games.first { $0.id == game.id } ?? game   // the screen may have brought other settings
        await care.freed()
        try await RosettaRuntime.applyRetina(ready.profile.retina && !PowerState.current.saveEnergy, bottle: bottle)
        await care.begin(ready, bottle: bottle, power: .current)
        game.padMap.write(for: game.exeName, in: bottle)
        PadTune.write(for: ControllerMonitor.shared.pads.map(\.name), in: bottle)
        if game.steamAppID != nil { logStart[game.id] = LogDoctor.size(of: RosettaRuntime.bottleLogURL(bottle)) }
        await steamGone(in: bottle.id)
        guard current() else { return }
        cancelled[game.id] = nil
        let p = try GameLauncher.launchWithRosetta(ready, bottle: bottle)
        guard game.steamAppID != nil else { track(p, id: game.id); return }
        // The process is the Steam client, not the game: Steam's log says when the game runs.
        steamStarts[game.id] = .now
        Trail.step(.steamStarts)
        Timing.handedToSteam(game.id)
        steamRequest[bottle.id] = ["-silent", "-applaunch", String(game.steamAppID ?? 0)]
        watchSteam(expecting: 200)
    }

    private func startInVM(_ game: Game, bottle: Bottle, current: () -> Bool) async throws {
        // Steam games need the Windows Steam client in the bottle: install it first.
        if game.steamAppID != nil, !SteamLocal.hasSteam(bottle) {
            try await vm.ensureSetUp()
            await installSteamClient(in: bottle.id)
        }
        guard current() else { return }
        track(try await GameLauncher.launchInVM(game, bottle: bottle, vm: vm), id: game.id)
    }

    /// Where a game's output goes. Under Rosetta a Steam game writes to the log of its Steam client.
    func logURL(_ game: Game) -> URL {
        guard usesRosetta, game.steamAppID != nil, let b = bottle(game.bottleID) else { return game.logURL }
        return RosettaRuntime.bottleLogURL(b)
    }

    /// Steam's own "Launching…" window stays out of sight while Medium shows the start; it comes back when that takes long.
    private func hush() {
        for b in bottles {
            let on = games.contains { $0.bottleID == b.id && steamStarts[$0.id] != nil && !slowStarts.contains($0.id) }
            let slow = games.contains { $0.bottleID == b.id && slowStarts.contains($0.id) }
            guard on != hushed.contains(b.id) else { continue }
            if on { hushed.insert(b.id) } else { hushed.remove(b.id) }
            let mark = UUID(); hushMarks[b.id] = mark
            guard !on, !slow else { SteamHush.set(on, prefix: b.prefixURL, steam: SteamLocal.steamRoot(in: b)); continue }
            Task {   // the game is there: Steam closes its window by itself a few seconds later
                try? await Task.sleep(for: .seconds(8))
                if hushMarks[b.id] == mark { SteamHush.set(false, prefix: b.prefixURL, steam: SteamLocal.steamRoot(in: b)) }
            }
        }
    }

    /// Takes over what Steam reports: games that started, games that ended, starts that never came.
    func follow(running apps: Set<Int>) {
        let began = apps.subtracting(steamRunning), ended = steamRunning.subtracting(apps)
        if steamRunning != apps { steamRunning = apps }
        for g in games {
            guard let app = g.steamAppID else { continue }
            if began.contains(app) {
                startedAt[g.id] = .now
                if steamStarts[g.id] == nil {   // found running (Medium was opened again): it counts from its real start
                    Task { if let since = await stillRunning([g])[g.id], startedAt[g.id] != nil { startedAt[g.id] = since } }
                }
                steamStarts[g.id] = nil; slowStarts.remove(g.id)
                steamRequest[g.bottleID] = nil
                launching.remove(g.id)
                Timing.runs(g.id)
                watchThermals()
                modify(g.id) { $0.lastPlayed = .now; $0.lastResult = .ok }
                if let t = cancelled.removeValue(forKey: g.id), t.timeIntervalSinceNow > -300 { stop(g.id) }
                if lock(entry(g)) != nil {   // started in Steam's own window past Medium Mini, or locked while Steam was still starting
                    diagnoses[g.id] = Diagnosis(text: L("Medium Mini hat „\(g.name)“ gleich wieder beendet, weil das Spiel gesperrt ist."), fix: nil)
                    stop(g.id)
                }
            }
            if ended.contains(app) {
                let since = startedAt.removeValue(forKey: g.id), ran = since.map { Date.now.timeIntervalSince($0) } ?? .infinity
                let stopped = stopping.remove(g.id) != nil
                modify(g.id) { $0.lastPlayed = .now }
                Task {
                    var code: Int32?
                    if !stopped, ran < 60, let since, let b = bottle(g.bottleID) {
                        let file = SteamLocal.steamRoot(in: b).appending(path: "logs/gameprocess_log.txt")
                        code = await Task.detached { LogDoctor.steamExit(LogDoctor.tail(of: file, bytes: 200_000), app: app, since: since) }.value
                    }
                    let failed = !stopped && (ran < 20 || ran < 60 && code.map(LogDoctor.isCrash) == true)
                    await gameEnded(g.id, ran: ran, failed: failed ? L("Das Spiel hat sich gleich wieder beendet.") : nil, exitCode: code)
                }
            }
            // Steam may be waiting for an answer (cloud saves, an update): said after a while, and given up later.
            guard var t = steamStarts[g.id] else { continue }
            // Steam still fetches its own files: the time to wait for the game begins after that.
            if steamSettingUp { Timing.forget(g.id) }
            if steamSettingUp, t.timeIntervalSinceNow < -60 { t = .now.addingTimeInterval(-60); steamStarts[g.id] = t }
            if t.timeIntervalSinceNow < -45, !slowStarts.contains(g.id) { slowStarts.insert(g.id) }
            if t.timeIntervalSinceNow < -240 {
                steamStarts[g.id] = nil; slowStarts.remove(g.id); launching.remove(g.id); steamRequest[g.bottleID] = nil
                Timing.runs(g.id, ok: false)
                Task { Reports.problem(.steam, game: g, log: await recentLog(g.id)) }
                modify(g.id) { $0.lastResult = .failed(L("Steam hat das Spiel nicht gestartet. Öffne das Fenster von Steam: Oft wartet dort eine Frage.")) }
            }
        }
    }

    /// What the last start wrote.
    func recentLog(_ id: Game.ID) async -> String {
        guard let g = games.first(where: { $0.id == id }) else { return "" }
        let url = logURL(g), from = logStart[id] ?? 0
        return await Task.detached { LogDoctor.tail(of: url, from: from) }.value
    }

    private func gameEnded(_ id: Game.ID, ran: TimeInterval, failed: String?, exitCode: Int32? = nil) async {
        let end = Date.now, shots = pictures.removeValue(forKey: id) ?? [], idle = pauses.removeValue(forKey: id)?.length(end) ?? 0
        keepAwake()
        Trail.step(failed == nil ? .gameEnds : .crashed)
        lastExit[id] = exitCode
        if failed == nil, ran > 60 { mended.remove(id) }
        if let failed, let g = games.first(where: { $0.id == id }) {
            await diagnose(id, exitCode: exitCode)
            // An own program that simply closes again is no reason to ask.
            let wrong = exitCode != nil && exitCode != 0 || diagnoses[id] != nil
            var draft: ReportDraft?
            if wrong || g.steamAppID == nil {
                draft = Reports.problem(.ended, game: g, code: exitCode, cause: diagnoses[id]?.fix, log: await recentLog(id), asks: false)
            }
            if await repair(id) { return }
            if wrong, let draft { ReportOffer.shared.offer(draft) }
            // A quick look and quit is not a failure; only call it one when a log agrees.
            if g.steamAppID == nil || diagnoses[id] != nil || exitCode.map({ $0 != 0 }) == true { modify(id) { $0.lastResult = .failed(failed) } }
        }
        // The driver's log is complete a moment after the game is gone.
        try? await Task.sleep(for: .seconds(3))
        await collectSessions()
        if failed == nil { await makeRecap(id, ran: ran, paused: idle, ended: end, pictures: shots) }
    }

    /// Counts and watches a game that is found running.
    func noteStart(_ id: Game.ID, since: Date) { startedAt[id] = since; watchThermals() }
    func adoptedEnded(_ id: Game.ID) async {
        let ran = startedAt.removeValue(forKey: id).map { Date.now.timeIntervalSince($0) } ?? 0
        let stopped = stopping.remove(id) != nil, status = leftWith.removeValue(forKey: id)
        // What stayed may only have been the crash reporter.
        let url = games.first { $0.id == id }?.logURL
        let crashed = status != nil && !stopped ? await Task.detached { url.map { LogDoctor.crashed(LogDoctor.tail(of: $0)) } ?? false }.value : false
        await gameEnded(id, ran: ran, failed: crashed ? L("Beendet mit Status \(status ?? 0)") : nil)
    }

    private func track(_ p: Process, id: Game.ID) {
        running[id] = p
        startedAt[id] = .now
        Timing.runs(id)
        watchThermals()
        p.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            Task { @MainActor in self?.ended(proc, status: status, id: id) }
        }
        // A process that ended before the handler was set would never report.
        if !p.isRunning { ended(p, status: p.terminationStatus, id: id) }
    }

    private func ended(_ p: Process, status: Int32, id: Game.ID) {
        guard running[id] === p else { return }   // reported already
        running[id] = nil
        let began = startedAt.removeValue(forKey: id), ran = began.map { Date.now.timeIntervalSince($0) } ?? 0
        let stopped = stopping.remove(id) != nil
        // Many games leave with an odd status after hours of play: only an early end, or one the
        // log calls a crash, is a failure.
        let url = games.first { $0.id == id }?.logURL
        Task {
            // A launcher that left: the game itself goes on.
            if usesRosetta, !stopped, let g = games.first(where: { $0.id == id }), let since = await stillRunning([g])[id] {
                leftWith[id] = status == 0 ? nil : status
                adopt(id, since: min(since, began ?? since))
                return
            }
            let crashed = await Task.detached { url.map { LogDoctor.crashed(LogDoctor.tail(of: $0)) } ?? false }.value
            let failed = status != 0 && !stopped && (ran < 60 || crashed)
            await gameEnded(id, ran: ran, failed: failed ? L("Beendet mit Status \(status)") : nil)
        }
    }

    /// Event-driven (no polling): macOS posts this when the thermal state changes.
    private func watchThermals() {
        // The game gets the memory: pictures nobody shows come back from the disk later.
        Task { try? await Task.sleep(for: .seconds(8)); if !running.isEmpty || !steamRunning.isEmpty { ArtworkCache.shared.makeRoom() } }
        keepAwake()
        noteHeat()
        Trail.step(.gameRuns)
        guard thermalObserver == nil else { return }
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.noteHeat()
                await self.care.look()
                if !self.anyGameRunning, let o = self.thermalObserver {
                    NotificationCenter.default.removeObserver(o); self.thermalObserver = nil
                }
            }
        }
    }

    /// The display stays on while a game runs: playing with a controller only does not count as activity.
    private func keepAwake() {
        reminder.update(playing: anyGameRunning)
        playLog.update(self)
        care.update(self)
        QuickMenu.shared.update(self)
        paused.formIntersection(games.map(\.id).filter(isRunning))
        if anyGameRunning, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiatedAllowingIdleSystemSleep], reason: "A game is running")
        } else if !anyGameRunning, let a = awake {
            ProcessInfo.processInfo.endActivity(a); awake = nil
        }
    }

    private func noteHeat() {
        let state = ProcessInfo.processInfo.thermalState
        guard state == .serious || state == .critical else { return }
        ranHot.formUnion(games.map(\.id).filter(isRunning))
    }

    /// Ends this game only; Steam, its downloads and other games go on.
    func stop(_ id: Game.ID) {
        guard isRunning(id), let g = games.first(where: { $0.id == id }), let b = bottle(g.bottleID) else { return }
        if g.isMacProgram { stopping.insert(id); MacPrograms.running(g).forEach { $0.terminate() }; return }   // asked as with ⌘Q, so it can save first
        stopping.insert(id)
        resume(id)   // a frozen program cannot end
        if usesRosetta {
            let folder = g.steamAppID.flatMap { steamInstalled[$0]?.installDir }
            let p = running[id]
            let others = otherPrograms(than: g)
            Task.detached {
                await RosettaRuntime.stop(g, folder: folder, others: others, in: b)
                if let p, p.isRunning { p.terminate() }
            }
            return
        }
        if usesVM { vm.stopPrograms(in: b) }   // the game runs in the guest; ending ssh alone would leave it
        running[id]?.terminate()
    }
}
