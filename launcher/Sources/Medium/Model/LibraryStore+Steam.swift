import Foundation

extension LibraryStore {

    var steamID: String {
        get { UserDefaults.standard.string(forKey: "steamID").flatMap { $0.isEmpty ? nil : $0 } ?? SteamLocal.detectSteamID() ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "steamID") }
    }

    /// Loads the owned-games list from the Steam Web API and caches it for offline starts.
    func refreshSteam() async {
        scanInstalledSteamApps()
        loadSteamCache()   // show the last list at once; the fresh one replaces it below
        steamLoading = true
        defer { steamLoading = false }
        let cred: SteamWebAPI.Credential
        if let token = await SteamAuth.accessToken() { cred = .accessToken(token) }
        else if let key = Keychain.read(), !key.isEmpty { cred = .apiKey(key) }
        else { steamError = SteamError.noKey.localizedDescription; loadSteamCache(); return }
        guard !steamID.isEmpty else { steamError = SteamError.noSteamID.localizedDescription; loadSteamCache(); return }
        do {
            steamOwned = try await SteamWebAPI.ownedGames(cred, steamID: steamID)
                .sorted { ($0.lastPlayed ?? .distantPast, $0.playtimeMinutes) > ($1.lastPlayed ?? .distantPast, $1.playtimeMinutes) }
            steamError = nil
            try? JSONEncoder().encode(steamOwned).write(to: Paths.support.appending(path: "steam-owned.json"), options: .atomic)
        } catch {
            steamError = error.localizedDescription
            loadSteamCache()
        }
    }

    func loadSteamCache() {
        guard steamOwned.isEmpty, let d = try? Data(contentsOf: Paths.support.appending(path: "steam-owned.json")),
              let list = try? JSONDecoder().decode([SteamApp].self, from: d) else { return }
        steamOwned = list
    }

    func scanInstalledSteamApps() {
        var map: [Int: InstalledSteamApp] = [:]
        for b in bottles { for app in SteamLocal.installedApps(in: b) { map[app.appID] = app } }
        steamInstalled = map
    }

    func details(for appID: Int) async -> SteamStoreDetails? {
        if let d = steamDetails[appID] { return d }
        guard let d = try? await SteamWebAPI.storeDetails(appID: appID) else { return nil }
        steamDetails[appID] = d
        return d
    }

    /// Best settings for a Steam game: from its files when installed, else from the store page.
    func recommendation(for app: SteamApp) async -> Recommendation {
        let store = await details(for: app.appID)
        var analysis: ExeAnalysis?
        if let inst = steamInstalled[app.appID], let exe = PEReader.mainExecutable(in: inst.installDir, gameName: app.name) {
            analysis = await Task.detached { PEReader.analyzeFolder(exe: exe, root: inst.installDir) }.value
        }
        return ProfileAdvisor.recommend(analysis: analysis, store: store, appID: app.appID, chip: SystemInfo.chip)
    }

    /// Adds an installed Steam game to the library with the recommended profile.
    func importSteamGame(_ app: SteamApp) async -> Game.ID? {
        if let existing = games.first(where: { $0.steamAppID == app.appID }) { return existing.id }
        guard let inst = steamInstalled[app.appID] else { return nil }
        let exe = PEReader.mainExecutable(in: inst.installDir, gameName: app.name)
        let rec = await recommendation(for: app)
        var g = Game(name: app.name, exePath: exe?.path ?? inst.installDir.path, bottleID: inst.bottleID)
        g.steamAppID = app.appID
        g.profile = rec.profile
        if let exe { g.analysis = PEReader.analyzeFolder(exe: exe, root: inst.installDir) }
        games.append(g)
        save()
        return g.id
    }

    /// Re-reads a game's files and applies the recommended settings.
    func applyRecommendation(to id: Game.ID) async -> Recommendation? {
        guard var g = games.first(where: { $0.id == id }) else { return nil }
        let exe = URL(filePath: g.exePath)
        let root = g.steamAppID.flatMap { steamInstalled[$0]?.installDir } ?? exe.deletingLastPathComponent()
        let analysis = await Task.detached { PEReader.analyzeFolder(exe: exe, root: root) }.value
        let store: SteamStoreDetails? = if let a = g.steamAppID { await details(for: a) } else { nil }
        let rec = ProfileAdvisor.recommend(analysis: analysis, store: store, appID: g.steamAppID, chip: SystemInfo.chip)
        g.analysis = analysis
        g.profile = rec.profile
        if g.arguments.isEmpty, let hint = rec.suggestedArguments { g.arguments = hint }
        update(g)
        return rec
    }

    // MARK: Windows Steam client in a bottle

    func installSteamClient(in bottleID: Bottle.ID) async {
        guard let b = bottle(bottleID) else { return }
        busy.insert("steam-install")
        defer { busy.remove("steam-install") }
        do {
            let setup = Paths.support.appending(path: "Downloads/SteamSetup.exe")
            try FileManager.default.createDirectory(at: setup.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: setup.path) {
                let (tmp, resp) = try await SteamWebAPI.session.download(from: URL(string: "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe")!)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw SteamError.http((resp as? HTTPURLResponse)?.statusCode ?? 0) }
                try FileManager.default.moveItem(at: tmp, to: setup)
            }
            _ = try await GameLauncher.runWine([setup.path, "/S"], in: b)
            scanInstalledSteamApps()
        } catch {
            lastError = "Steam konnte nicht installiert werden: \(error.localizedDescription)"
        }
    }

    /// Opens the Windows Steam client's install dialog for a game.
    func installSteamGame(_ appID: Int, in bottleID: Bottle.ID) async {
        guard let b = bottle(bottleID) else { return }
        guard SteamLocal.hasSteam(b) else {
            lastError = "In der Flasche „\(b.name)“ ist Steam für Windows noch nicht installiert."
            return
        }
        do { _ = try await GameLauncher.runWine([SteamLocal.steamExe(in: b).path, "steam://install/\(appID)"], in: b) }
        catch { lastError = error.localizedDescription }
    }
}
