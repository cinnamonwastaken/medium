import Foundation

extension LibraryStore {

    var steamID: String {
        get { UserDefaults.standard.string(forKey: "steamID").flatMap { $0.isEmpty ? nil : $0 } ?? SteamLocal.foundSteamID ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "steamID") }
    }

    /// Who a request is for: after signing out, or as somebody else, its answer is nobody's.
    var steamStamp: String { "\(shop.signOuts) \(steamID)" }

    /// What is held belongs to one account. Under another it goes, before anything is shown.
    private func settleSteamAccount() {
        let id = steamID, key = "steamDataOwner"
        guard !id.isEmpty else { return }
        if let held = UserDefaults.standard.string(forKey: key), held != id { forgetSteamData() }
        UserDefaults.standard.set(id, forKey: key)
    }

    private func forgetSteamData() {
        shop.forgetAccount()
        steamOwned = []; steamFamily = []; steamAchievements = [:]; achievementLists = [:]; steamIsFresh = false; steamError = nil
        steamSignInExpired = false
        forgetRefunds(); forgetAlmostDone()
        try? FileManager.default.removeItem(at: Paths.support.appending(path: "steam-owned.json"))
        try? FileManager.default.removeItem(at: Self.familyFile)
        Task { await ShopPage.forget() }   // the store window's own sign-in goes too
    }

    /// Loads the owned-games list from the Steam Web API and caches it for offline starts.
    func refreshSteam() async {
        watchSteam()
        settleSteamAccount()
        loadSteamCache()   // show the last list at once; the fresh one replaces it below
        steamLoading = true
        defer { steamLoading = false }
        let began = steamStamp
        guard let cred = await steamCredential() else {
            // Asked again to tell "no connection" from "no longer signed in".
            let offline = await SteamAuth.freshToken().offline
            guard began == steamStamp else { return }
            steamSignInExpired = SteamAuth.isSignedIn && !offline
            steamError = offline ? L("Steam ist gerade nicht erreichbar. Medium zeigt die letzte Liste.") : steamSignInExpired ? L("Die Anmeldung bei Steam ist abgelaufen.") : SteamError.noKey.localizedDescription
            return
        }
        guard began == steamStamp else { return }
        guard !steamID.isEmpty else { steamError = SteamError.noSteamID.localizedDescription; loadSteamCache(); return }
        // On its own: somebody without a single game of their own still plays what the family lends.
        Task { await refreshFamily(cred, began) }
        do {
            let found = try await SteamWebAPI.ownedGames(cred, steamID: steamID)
            guard began == steamStamp else { return }
            steamOwned = found
                .sorted { ($0.lastPlayed ?? .distantPast, $0.playtimeMinutes) > ($1.lastPlayed ?? .distantPast, $1.playtimeMinutes) }
            steamError = nil
            steamIsFresh = true
            steamSignInExpired = false
            try? JSONEncoder().encode(steamOwned).write(to: Paths.support.appending(path: "steam-owned.json"), options: .atomic)
            noteSeen(found)
            fetchAlmostDoneLater()
        } catch where began != steamStamp {
        } catch {
            steamError = error.localizedDescription
            loadSteamCache()
        }
    }

    private static var familyFile: URL { Paths.support.appending(path: "steam-family.json") }

    /// Without an answer the last list stays. Steam tells about a family only with the sign-in, not with a developer key.
    private func refreshFamily(_ cred: SteamWebAPI.Credential, _ began: String) async {
        guard case .accessToken = cred else { return }
        let found = try? await SteamWebAPI.familyGames(cred, steamID: steamID)
        guard began == steamStamp else { return }
        familyState = found == nil ? .silent : found?.inFamily == true ? .member : .none
        guard let found = found?.games else { return }
        steamFamily = found
        try? JSONEncoder().encode(found).write(to: Self.familyFile, options: .atomic)
    }

    /// Fetches the list once per launch, and only for someone who signed in.
    func refreshSteamIfNeeded() async {
        await Task.detached { _ = SteamAuth.isSignedIn; _ = Keychain.exists() }.value   // the first look asks the keychain
        guard !steamIsFresh, !steamLoading, SteamAuth.isSignedIn || Keychain.exists() else { return }
        await refreshSteam()
    }

    /// The sign-in token, else the Web API key; nil when neither exists.
    func steamCredential() async -> SteamWebAPI.Credential? {
        if let token = await SteamAuth.accessToken() { return .accessToken(token) }
        if let key = Keychain.read(), !key.isEmpty { return .apiKey(key) }
        return nil
    }

    func achievements(for appID: Int) async -> AchievementProgress? {
        if let cached = steamAchievements[appID] { return cached }
        let began = steamStamp
        guard !steamID.isEmpty, let cred = await steamCredential(), began == steamStamp else { return nil }
        // A failed request (offline) is not an answer: ask again next time.
        // The QR sign-in needs the newer address; the whole list is read there and kept for the page.
        if case .accessToken = cred {
            guard let list = await achievementList(for: appID), began == steamStamp else { return nil }
            let have = list.count(where: \.isUnlocked)
            // None: the user has none yet, or Steam did not say. Better no number than a wrong one.
            let p = have == 0 ? nil : AchievementProgress(unlocked: have, total: list.count)
            steamAchievements[appID] = .some(p)
            return p
        }
        do {
            let p = try await SteamWebAPI.achievements(cred, steamID: steamID, appID: appID)
            guard began == steamStamp else { return nil }
            steamAchievements[appID] = .some(p)
            return p
        } catch { return nil }
    }

    /// Playtime Steam reports for the account, in minutes.
    func steamPlaytime(_ appID: Int) -> Int? { steamByID[appID]?.playtimeMinutes }

    func loadSteamCache() {
        if steamFamily.isEmpty, let d = try? Data(contentsOf: Self.familyFile), let list = try? JSONDecoder().decode([SteamApp].self, from: d) { steamFamily = list }
        loadAlmostDone()
        guard steamOwned.isEmpty, let d = try? Data(contentsOf: Paths.support.appending(path: "steam-owned.json")),
              let list = try? JSONDecoder().decode([SteamApp].self, from: d) else { return }
        steamOwned = list
    }

    func scanInstalledSteamApps() {
        var map: [Int: InstalledSteamApp] = [:]
        for b in bottles { for app in SteamLocal.apps(in: b) where app.isComplete && app.appID != SteamLocal.redistributables { map[app.appID] = app } }
        if steamInstalled != map { steamInstalled = map }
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
        if let inst = steamInstalled[app.appID] { analysis = await Self.scan(inst).analysis }
        return ProfileAdvisor.recommend(analysis: analysis, store: store, appID: app.appID, chip: SystemInfo.chip, rosetta: usesRosetta)
    }

    /// Finds and reads a game's executable. Walks the install folder (tens of thousands of files for
    /// a big game), so never on the main thread.
    nonisolated static func scan(_ inst: InstalledSteamApp) async -> (exe: URL?, analysis: ExeAnalysis?) {
        await Task.detached(priority: .userInitiated) {
            guard let exe = PEReader.mainExecutable(in: inst.installDir, gameName: inst.name) else { return (nil, nil) }
            return (exe, PEReader.analyzeFolder(exe: exe, root: inst.installDir))
        }.value
    }

    /// Adds an installed Steam game to the library with the recommended profile.
    func importSteamGame(_ app: SteamApp) async -> Game.ID? {
        if let existing = games.first(where: { $0.steamAppID == app.appID }) { return existing.id }
        guard let inst = steamInstalled[app.appID] else { return nil }
        let (exe, analysis) = await Self.scan(inst)
        let rec = ProfileAdvisor.recommend(analysis: analysis, store: await details(for: app.appID), appID: app.appID, chip: SystemInfo.chip, rosetta: usesRosetta)
        // Added by a second click while the files were being read.
        if let existing = games.first(where: { $0.steamAppID == app.appID }) { return existing.id }
        var g = Game(name: app.name, exePath: exe?.path ?? inst.installDir.path, bottleID: inst.bottleID)
        g.steamAppID = app.appID
        g.profile = rec.profile
        // Only engines known to take the switch; for others it stays a hint.
        if [.unreal, .unityMono, .unityIL2CPP].contains(analysis?.engine) { g.arguments = rec.suggestedArguments ?? "" }
        Preferences.applyDefaults(to: &g.profile)
        g.trackpad = .standard
        g.analysis = analysis
        g.cover = steamCovers["\(app.appID)"]
        games.append(g)
        steamCovers["\(app.appID)"] = nil
        save()
        settleMarks()
        return g.id
    }

    /// Re-reads a game's files and applies the recommended settings.
    func applyRecommendation(to id: Game.ID) async -> Recommendation? {
        guard let g = games.first(where: { $0.id == id }) else { return nil }
        let exe = URL(filePath: g.exePath)
        let root = g.steamAppID.flatMap { steamInstalled[$0]?.installDir } ?? exe.deletingLastPathComponent()
        let analysis = await Task.detached { PEReader.analyzeFolder(exe: exe, root: root) }.value
        let store: SteamStoreDetails? = if let a = g.steamAppID { await details(for: a) } else { nil }
        let rec = ProfileAdvisor.recommend(analysis: analysis, store: store, appID: g.steamAppID, chip: SystemInfo.chip, rosetta: usesRosetta)
        modify(id) { g in
            g.analysis = analysis
            // Taste, not compatibility: the user's own choices survive.
            let own = g.profile
            g.profile = rec.profile
            g.profile.fpsLimit = own.fpsLimit; g.profile.metalHUD = own.metalHUD
            g.profile.metalFXUpscaling = own.metalFXUpscaling; g.profile.retina = own.retina
            if g.arguments.isEmpty, let hint = rec.suggestedArguments { g.arguments = hint }
        }
        return rec
    }

    // MARK: Windows Steam client in a bottle

    func installSteamClient(in bottleID: Bottle.ID) async {
        guard let b = bottle(bottleID) else { return }
        // A second game that needs Steam waits for the same installation.
        if busy.contains("steam-install") {
            while busy.contains("steam-install") { try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return } }
            return
        }
        busy.insert("steam-install")
        defer { busy.remove("steam-install") }
        do {
            // Inside the bottles folder, so the Linux VM sees it too.
            let setup = Paths.bottles.appending(path: ".downloads/SteamSetup.exe")
            try FileManager.default.createDirectory(at: setup.deletingLastPathComponent(), withIntermediateDirectories: true)
            // A page of a hotel's Wi-Fi saved under this name would come back at every try.
            func isProgram(_ f: URL) -> Bool { (try? Data(contentsOf: f, options: .mappedIfSafe)).map { $0.count > 500_000 && $0.starts(with: [0x4D, 0x5A]) } ?? false }
            if !isProgram(setup) {
                try? FileManager.default.removeItem(at: setup)
                let (tmp, resp) = try await SteamWebAPI.session.download(from: URL(string: "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe")!)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw SteamError.http((resp as? HTTPURLResponse)?.statusCode ?? 0) }
                guard isProgram(tmp) else { throw URLError(.cannotDecodeContentData) }
                try FileManager.default.moveItem(at: tmp, to: setup)
            }
            _ = try await runWine([setup.path, "/S"], in: b)
            watchSteam()
            if !SteamLocal.hasSteam(b) {
                try? FileManager.default.removeItem(at: setup)
                lastError = L("Der Steam-Installer ist durchgelaufen, aber Steam fehlt danach in der Flasche „\(b.name)“.")
            }   // its files come before the first start (`fetchSteamClient`)
        } catch {
            Reports.problem(.steamInstall, error)
            lastError = L("Steam konnte nicht installiert werden: \(error.localizedDescription)")
        }
    }

    /// Steam's own files, before its first start in a bottle and after an update. Whoever comes meanwhile waits for the same download.
    func fetchSteamClient(in b: Bottle) async throws {
        let root = SteamLocal.steamRoot(in: b)
        guard usesRosetta, !RosettaRuntime.clientComplete(in: root) || RosettaRuntime.updateWaits(in: root) else { return }
        if let t = steamFetching[b.id] { return try await t.value }
        let t = Task.detached { try await RosettaRuntime.fetchClient(in: b) }
        steamFetching[b.id] = t
        busy.insert("steam-files")
        defer { steamFetching[b.id] = nil; if steamFetching.isEmpty { busy.remove("steam-files") } }
        watchSteam(expecting: 60)
        try await t.value
    }

    /// Opens the Windows Steam client's install dialog for a game.
    func installSteamGame(_ appID: Int, in bottleID: Bottle.ID) async {
        guard let b = bottle(bottleID) else { return }
        let e = entry(steamApp(appID) ?? SteamApp(appID: appID, name: shop.items[appID]?.name ?? ""))
        guard isAllowed(e, then: { [weak self] in Task { await self?.installSteamGame(appID, in: bottleID) } }) else { return }
        // A double click would ask Steam twice.
        guard busy.insert("ask-\(appID)").inserted else { return }
        defer { busy.remove("ask-\(appID)") }
        if !SteamLocal.hasSteam(b) {
            await installSteamClient(in: bottleID)   // dependencies come along, no extra step
            guard SteamLocal.hasSteam(b) else { return }
        }
        // From the sofa nobody can answer Steam's dialog.
        if Couch.shared.on {
            if await installQuietly(e.name, appID, in: b) { return }
            Couch.shared.steamAsks = true
        }
        watchSteam(expecting: 900)   // the user still has to click through Steam's dialog
        await openSteamURL("steam://install/\(appID)", in: b)
    }

    /// Installs without Steam's dialog: puts the game on Steam's own list of installed games, marked as not loaded yet.
    /// Steam reads that list when it starts and fetches what is missing. false: Steam has to ask after all.
    private func installQuietly(_ name: String, _ appID: Int, in b: Bottle) async -> Bool {
        let root = SteamLocal.steamRoot(in: b), file = root.appending(path: "steamapps/appmanifest_\(appID).acf"), fm = FileManager.default
        guard usesRosetta, !anyGameRunning, launching.isEmpty, SteamLocal.isSignedIn(b), !fm.fileExists(atPath: file.path),
              let order = SteamLocal.order(appID, name: name), !fm.fileExists(atPath: root.appending(path: "steamapps/common/\(order.folder)").path) else { return false }
        busy.insert("install-\(appID)")
        defer { busy.remove("install-\(appID)") }
        guard await quitSteam(in: b) else { return false }
        let data = Data(order.text.utf8)
        do {
            try data.write(to: file, options: .withoutOverwriting)
            try await RosettaRuntime.prepareBottle(b)
            try await fetchSteamClient(in: b)
            let args = try RosettaRuntime.steamArguments(preparing: b)
            if steamRequest[b.id] == nil { steamRequest[b.id] = ["-silent"] }   // a game started meanwhile keeps its own
            try RosettaRuntime.process([SteamLocal.steamExe(in: b).path] + args + ["-silent"], bottle: b, cwd: root).run()
        } catch {
            steamRequest[b.id] = nil
            if (try? Data(contentsOf: file)) == data { try? fm.removeItem(at: file) }
            return false
        }
        watchSteam(expecting: 180)
        // Steam writes the entry anew as soon as it takes it.
        for _ in 0..<120 {
            try? await Task.sleep(for: .seconds(1))
            guard let now = try? Data(contentsOf: file) else { return false }
            if now != data { return true }
        }
        try? fm.removeItem(at: file)   // still ours, untouched
        return false
    }

    /// Steam's own uninstall dialog for an installed game. Steam asks before it deletes anything and
    /// keeps cloud saves; Medium keeps the library entry and notices the removal itself.
    func uninstallSteamGame(_ appID: Int, asked: Bool = false) async {
        if !asked, family.isOn, let app = steamApp(appID) { asParent(entry(app)) { Task { await self.uninstallSteamGame(appID, asked: true) } }; return }
        guard let inst = steamInstalled[appID], let b = bottle(inst.bottleID) else { return }
        watchSteam(expecting: 300)
        await openSteamURL("steam://uninstall/\(appID)", in: b)
    }

    /// Steam checks the game's files and downloads what is missing or damaged.
    func validateSteamGame(_ appID: Int) async {
        guard let inst = steamInstalled[appID], let b = bottle(inst.bottleID) else { return }
        watchSteam(expecting: 120)
        await openSteamURL("steam://validate/\(appID)", in: b)
    }

    /// Signs out and forgets the account's games at once, not only after the next start.
    func signOutOfSteam() {
        SteamAuth.signOut()
        Keychain.write("")   // a Web API key would bring the same account straight back
        forgetSteamData()
        UserDefaults.standard.removeObject(forKey: "steamID")
        UserDefaults.standard.removeObject(forKey: "steamDataOwner")
    }

    /// Hands a steam:// link to the Windows Steam client of a bottle (starting it when needed).
    func openSteamURL(_ url: String, in b: Bottle) async {
        let exe = SteamLocal.steamExe(in: b).path
        do {
            switch backend {
            case .rosetta:
                await steamGone(in: b.id)
                try await RosettaRuntime.prepareBottle(b)
                try await fetchSteamClient(in: b)
                if RosettaRuntime.steamStart(in: b) == nil {
                    // This client starts without a game's settings; the next result must not claim any.
                    try? FileManager.default.removeItem(at: SessionStore.framesDir(b).appending(path: "steam.json"))
                }
                let args = try RosettaRuntime.steamArguments(preparing: b)
                steamRequest[b.id] = [url]
                // Not waited for: when this starts Steam, the process lives as long as Steam does.
                try RosettaRuntime.process([exe] + args + [url], bottle: b, cwd: SteamLocal.steamRoot(in: b)).run()
            case .vm:
                _ = try await vm.runWine([exe] + SteamLocal.vmClientArguments + [url], in: b, tool: "medium-steam")
            case .native:
                _ = try await runWine([exe, url], in: b)
            }
        }
        catch { lastError = error.localizedDescription }
    }

    /// How the game starts on this Mac: the backend and the graphics translation.
    func runsWith(_ graphics: GraphicsAPI?) -> InfoItem {
        // Before Wine is there the VM would count as chosen; where it is not offered, nobody has heard of it.
        let backend = backend == .vm && !offersVM ? .rosetta : backend
        let d3d: String = switch graphics {
        case .d3d10?, .d3d11?: backend == .vm ? "DXVK" : "DXMT"
        case .d3d12?: backend == .native ? "vkd3d-proton" : "vkd3d"
        case .d3d9?, .ddraw?: backend == .vm ? "DXVK" : "WineD3D"
        case .vulkan?: "MoltenVK"
        case .opengl?: "OpenGL"
        case nil: ""
        }
        let (name, symbol): (String, String) = switch backend {
        case .rosetta: ("Rosetta", "cpu")
        case .vm: (L("Linux-VM"), "shippingbox")
        case .native: (L("Nativ"), "bolt.horizontal")
        }
        return InfoItem(title: L("Läuft mit"), symbol: symbol, value: d3d.isEmpty ? name : "\(name) · \(d3d)", tint: .cyan)
    }
}
