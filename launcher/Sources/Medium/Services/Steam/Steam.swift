import Foundation
import Security

/// A game the Steam account owns (from the Web API) plus what we know locally.
struct SteamApp: Identifiable, Codable, Hashable {
    var appID: Int
    var name: String
    var playtimeMinutes: Int = 0
    var lastPlayed: Date?
    /// In the last two weeks; nil when Steam said nothing.
    var recentMinutes: Int?
    /// Somebody of the Steam family owns it and lends it. nil: a game of one's own.
    var isShared: Bool?
    var id: Int { appID }

    var headerURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/header.jpg")! }
    /// Wide library art (1920×620) and the transparent title logo, both from Steam's CDN.
    var heroURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/library_hero.jpg")! }
    var logoURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/logo.png")! }
    /// Portrait library art (600×900), for the cards on the start page.
    var portraitURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/library_600x900.jpg")! }
    var capsuleURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/capsule_184x69.jpg")! }
    var storeURL: URL { URL(string: "https://store.steampowered.com/app/\(appID)")! }
}

struct AchievementProgress: Hashable {
    var unlocked: Int
    var total: Int
}

extension SteamStoreDetails {
    /// The graphics API the store page names, for "Läuft mit".
    var graphicsAPI: GraphicsAPI? {
        switch directXVersion {
        case 12?: .d3d12
        case 11?, 10?: .d3d11
        case 9?: .d3d9
        default: mentionsVulkan ? .vulkan : nil
        }
    }
}

/// A game installed by the Windows Steam client inside one of our bottles.
struct InstalledSteamApp: Hashable {
    var appID: Int
    var name: String
    var installDir: URL
    var bottleID: Bottle.ID
    /// Steam's EAppState bits: 2 update required, 4 fully installed, 256/1024 update running/started.
    var stateFlags = 4
    var bytesToDownload: Int64 = 0, bytesDownloaded: Int64 = 0
    /// Counts up with every update of the game.
    var build: String?

    var isComplete: Bool { stateFlags & 4 != 0 }
    /// Not installed yet, or an update under way (one that is only available is not).
    var isUpdating: Bool { !isComplete || stateFlags & (256 | 1024) != 0 }
}

/// What the Steam store says about a game (store.steampowered.com/api/appdetails).
struct SteamStoreDetails: Codable, Hashable {
    var shortDescription: String
    var developers: [String]
    var releaseDate: String?
    var windowsRequirements: String   // HTML stripped
    var categories: [String]
    var genres: [String]
    var nativeMac: Bool
    var media: ShopMedia?
    /// App numbers of the add-ons and soundtracks.
    var dlc: [Int]? = nil

    /// "DirectX: Version 12" → 12. nil if the store text names none.
    var directXVersion: Int? {
        let text = windowsRequirements.lowercased()
        guard let r = text.range(of: "directx") else { return nil }
        let tail = text[r.upperBound...].prefix(40)
        return tail.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.first { [9, 10, 11, 12].contains($0) }
    }
    var mentionsVulkan: Bool { windowsRequirements.lowercased().contains("vulkan") }
}

enum SteamError: LocalizedError {
    case noKey, noSteamID, http(Int), privateProfile
    var errorDescription: String? {
        switch self {
        case .noKey: L("Du bist noch nicht bei Steam angemeldet. Melde dich per QR-Code an.")
        case .noSteamID: L("Es wurde keine Steam-ID gefunden. Melde dich in Steam für Mac an oder trage die ID in den Einstellungen ein.")
        case .http(let code): L("Steam hat mit Fehler \(code) geantwortet. Prüfe Schlüssel und Steam-ID.")
        case .privateProfile: L("Steam liefert keine Spiele. Prüfe, ob der Schlüssel zu diesem Konto gehört oder die Spieldetails öffentlich sind.")
        }
    }
}

enum SteamWebAPI {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.urlCache = URLCache(memoryCapacity: 1 << 20, diskCapacity: 256 << 20)   // the disk is enough: what is shown is kept decoded anyway
        return URLSession(configuration: c)
    }()

    /// IPlayerService/GetOwnedGames. The key or token is sent in the query string because that is
    /// the only way this endpoint accepts it; it goes to api.steampowered.com over HTTPS only.
    enum Credential { case apiKey(String), accessToken(String) }

    static func ownedGames(_ cred: Credential, steamID: String) async throws -> [SteamApp] {
        var c = URLComponents(string: "https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/")!
        let auth: URLQueryItem = switch cred {
        case .apiKey(let k): .init(name: "key", value: k)
        case .accessToken(let t): .init(name: "access_token", value: t)
        }
        c.queryItems = [
            auth, .init(name: "steamid", value: steamID),
            .init(name: "include_appinfo", value: "1"), .init(name: "include_played_free_games", value: "1"), .init(name: "skip_unvetted_apps", value: "0"),
            .init(name: "format", value: "json"),
        ]
        let (data, resp) = try await privateSession.data(from: c.url!)   // the address carries the token: nothing of it on disk
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw SteamError.http(h.statusCode) }
        struct R: Decodable { struct Inner: Decodable { var games: [G]? }; var response: Inner }
        struct G: Decodable { var appid: Int; var name: String?; var playtime_forever: Int?; var rtime_last_played: Int?; var playtime_2weeks: Int? }
        let r = try JSONDecoder().decode(R.self, from: data)
        guard let games = r.response.games else { throw SteamError.privateProfile }
        return games.map {
            SteamApp(appID: $0.appid, name: $0.name ?? "App \($0.appid)", playtimeMinutes: $0.playtime_forever ?? 0,
                     lastPlayed: ($0.rtime_last_played ?? 0) > 0 ? Date(timeIntervalSince1970: TimeInterval($0.rtime_last_played!)) : nil, recentMinutes: $0.playtime_2weeks)
        }
    }

    /// ISteamUserStats/GetPlayerAchievements: nil when the game has no achievements or the
    /// profile's game details are private.
    static func achievements(_ cred: Credential, steamID: String, appID: Int) async throws -> AchievementProgress? {
        var c = URLComponents(string: "https://api.steampowered.com/ISteamUserStats/GetPlayerAchievements/v1/")!
        let auth: URLQueryItem = switch cred {
        case .apiKey(let k): .init(name: "key", value: k)
        case .accessToken(let t): .init(name: "access_token", value: t)
        }
        c.queryItems = [auth, .init(name: "steamid", value: steamID), .init(name: "appid", value: String(appID))]
        let (data, _) = try await privateSession.data(from: c.url!)   // the address carries the token: nothing of it on disk
        struct R: Decodable {
            struct Stats: Decodable { var success: Bool?; var achievements: [A]? }
            struct A: Decodable { var achieved: Int }
            var playerstats: Stats
        }
        guard let list = (try? JSONDecoder().decode(R.self, from: data))?.playerstats.achievements, !list.isEmpty else { return nil }
        return AchievementProgress(unlocked: list.filter { $0.achieved == 1 }.count, total: list.count)
    }

    static func storeDetails(appID: Int) async throws -> SteamStoreDetails? {
        let url = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&l=\(Preferences.steamLanguage)")!
        let (data, _) = try await session.data(from: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = root["\(appID)"] as? [String: Any], entry["success"] as? Bool == true,
              let d = entry["data"] as? [String: Any] else { return nil }
        let req = (d["pc_requirements"] as? [String: Any]).map { ($0["minimum"] as? String ?? "") + " " + ($0["recommended"] as? String ?? "") } ?? ""
        let names: (String) -> [String] = { key in (d[key] as? [[String: Any]] ?? []).compactMap { $0["description"] as? String } }
        return SteamStoreDetails(
            shortDescription: stripHTML(d["short_description"] as? String ?? ""),
            developers: d["developers"] as? [String] ?? [],
            releaseDate: (d["release_date"] as? [String: Any])?["date"] as? String,
            windowsRequirements: stripHTML(req),
            categories: names("categories"),
            genres: names("genres"),
            nativeMac: ((d["platforms"] as? [String: Any])?["mac"] as? Bool) ?? false,
            media: ShopMedia(d),
            dlc: d["dlc"] as? [Int])
    }

    static func stripHTML(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "<br>", with: "\n").replacingOccurrences(of: "</li>", with: "\n")
        while let r = out.range(of: "<[^>]+>", options: .regularExpression) { out.removeSubrange(r) }
        // One pass, so "&amp;lt;" stays the text "&lt;".
        let named: [Substring: String] = ["quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " ", "amp": "&"]
        return out.replacing(/&(#[0-9]+|#x[0-9a-fA-F]+|quot|apos|lt|gt|nbsp|amp);/) { m -> String in
            let e = m.output.1
            if let s = named[e] { return s }
            let code = e.hasPrefix("#x") ? UInt32(e.dropFirst(2), radix: 16) : UInt32(e.dropFirst())
            return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(m.output.0)
        }
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// What was read out of files, kept until a file changes.
final class FileCache<Value: Sendable>: @unchecked Sendable {
    private struct Kept { var date: Date; var size: Int; var extra: String; var value: Value }
    private var kept: [String: Kept] = [:]
    private let lock = NSLock()

    /// `extra`: whatever else the value depends on.
    func value(_ file: URL, _ extra: String = "", make: () -> Value) -> Value {
        let fresh = URL(filePath: file.path)   // a URL remembers the dates it was asked for once
        guard let v = try? fresh.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]), let date = v.contentModificationDate, let size = v.fileSize else { return make() }
        if let k = lock.withLock({ kept[file.path] }), k.date == date, k.size == size, k.extra == extra { return k.value }
        let made = make()
        lock.withLock { kept[file.path] = Kept(date: date, size: size, extra: extra, value: made) }
        return made
    }
}

enum SteamLocal {
    static let macSteam = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "Steam", directoryHint: .isDirectory)

    /// Looked up once: pages ask for it often.
    static let foundSteamID = detectSteamID()

    /// SteamID64 of the most recent login in Steam for Mac, if any.
    static func detectSteamID() -> String? {
        guard let text = try? String(contentsOf: macSteam.appending(path: "config/loginusers.vdf"), encoding: .utf8) else { return nil }
        let users: [(String, VDF)] = VDF.parse(text)["users"]?.pairs ?? []
        if let recent = users.first(where: { $0.1["mostrecent"]?.string == "1" }) { return recent.0 }
        func stamp(_ u: (String, VDF)) -> Int { Int(u.1["timestamp"]?.string ?? "") ?? 0 }
        return users.max { stamp($0) < stamp($1) }?.0
    }

    static func steamRoot(in bottle: Bottle) -> URL {
        bottle.prefixURL.appending(path: "drive_c/Program Files (x86)/Steam", directoryHint: .isDirectory)
    }
    static func steamExe(in bottle: Bottle) -> URL { steamRoot(in: bottle).appending(path: "steam.exe") }
    /// Someone signed in to the bottle's Steam and stays so.
    static func isSignedIn(_ bottle: Bottle) -> Bool {
        guard let text = try? String(contentsOf: steamRoot(in: bottle).appending(path: "config/loginusers.vdf"), encoding: .utf8) else { return false }
        return (VDF.parse(text)["users"]?.pairs ?? []).contains { $0.1["RememberPassword"]?.string == "1" }
    }

    /// Steam's record of a game that is chosen but not loaded (2 update required, 1024 update started), and its folder.
    static func order(_ appID: Int, name: String) -> (folder: String, text: String)? {
        let kept = name.unicodeScalars.filter { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || " -_.,'&+()!".unicodeScalars.contains($0)) }
        let folder = String(String.UnicodeScalarView(kept)).split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let dir = folder.isEmpty ? "app\(appID)" : folder
        guard appID > 0 else { return nil }
        let title = name.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "").split(whereSeparator: \.isNewline).joined(separator: " ")
        return (dir, """
        "AppState"
        {
        \t"appid"\t\t"\(appID)"
        \t"Universe"\t\t"1"
        \t"name"\t\t"\(title)"
        \t"StateFlags"\t\t"1026"
        \t"installdir"\t\t"\(dir)"
        }

        """)
    }

    static func hasSteam(_ bottle: Bottle) -> Bool { FileManager.default.fileExists(atPath: steamExe(in: bottle).path) }
    /// Steam client switches for the Linux VM. With GPU compositing, Chromium draws Steam's UI from its
    /// GPU process into another process's window, which Wine's X11 driver leaves invisible (the window
    /// shows black); software compositing draws it in the window itself. Seen in the VM, 2026-12-20.
    static let vmClientArguments = ["-cef-disable-gpu", "-cef-disable-gpu-compositing"]

    /// Games the Windows Steam client knows in this bottle (all library folders), finished or not.
    static func apps(in bottle: Bottle) -> [InstalledSteamApp] {
        let root = steamRoot(in: bottle)
        var libraries = [root.appending(path: "steamapps")]
        if let text = try? String(contentsOf: root.appending(path: "steamapps/libraryfolders.vdf"), encoding: .utf8) {
            for (_, lib) in VDF.parse(text)["libraryfolders"]?.pairs ?? [] {
                guard let winPath = lib["path"]?.string else { continue }
                libraries.append(windowsToUnix(winPath, prefix: bottle.prefixURL).appending(path: "steamapps"))
            }
        }
        var out: [InstalledSteamApp] = []
        for lib in Set(libraries) {
            let files = (try? FileManager.default.contentsOfDirectory(at: lib, includingPropertiesForKeys: nil)) ?? []
            for f in files where f.lastPathComponent.hasPrefix("appmanifest_") && f.pathExtension == "acf" {
                // Looked at every few seconds while Steam runs, and most of them never change.
                guard let app = entries.value(f, "\(bottle.id)", make: { entry(f, lib: lib, bottle: bottle.id) }) else { continue }
                out.append(app)
            }
        }
        return out
    }

    private static let entries = FileCache<InstalledSteamApp?>()

    private static func entry(_ f: URL, lib: URL, bottle: Bottle.ID) -> InstalledSteamApp? {
        guard let text = try? String(contentsOf: f, encoding: .utf8) else { return nil }
        let s = VDF.parse(text)["appstate"]
        guard let id = s?["appid"]?.string.flatMap(Int.init), let dir = s?["installdir"]?.string else { return nil }
        return InstalledSteamApp(appID: id, name: s?["name"]?.string ?? dir,
                                     installDir: lib.appending(path: "common/\(dir)", directoryHint: .isDirectory),
                                     bottleID: bottle,
                                     stateFlags: s?["stateflags"]?.string.flatMap(Int.init) ?? 4,
                                     bytesToDownload: s?["bytestodownload"]?.string.flatMap(Int64.init) ?? 0,
                                     bytesDownloaded: s?["bytesdownloaded"]?.string.flatMap(Int64.init) ?? 0,
                                     build: s?["buildid"]?.string)
    }

    /// "Steamworks Common Redistributables": an app to Steam, no game.
    static let redistributables = 228980

    static func windowsToUnix(_ path: String, prefix: URL) -> URL {
        let p = path.replacingOccurrences(of: "\\\\", with: "/").replacingOccurrences(of: "\\", with: "/")
        let drive = p.prefix(1).lowercased()
        // Other drives are links in dosdevices ("z:" is the Mac's root folder).
        let root = drive == "c" ? prefix.appending(path: "drive_c") : prefix.appending(path: "dosdevices/\(drive):").resolvingSymlinksInPath()
        return root.appending(path: String(p.dropFirst(2).drop { $0 == "/" }), directoryHint: .isDirectory)
    }
}

/// Steam secrets (QR sign-in tokens, optional Web API key) live in the login keychain.
enum Keychain {
    /// Test copies leave the user's saved sign-ins alone: macOS would ask for the password after every build.
    private static let isOff = ProcessInfo.processInfo.environment["MEDIUM_QUIET"] != nil

    private static let service = "app.medium.launcher.steam"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Values read once per launch. Reading a secret's data can make macOS ask for the login
    /// password (always after an ad-hoc rebuild), so views must never read it per frame.
    nonisolated(unsafe) private static var cache: [String: String?] = [:]
    nonisolated(unsafe) private static var present: [String: Bool] = [:]
    private static let lock = NSLock()

    /// Whether an item exists, without touching its data (never prompts).
    static func exists(account: String = "api-key") -> Bool {
        if let hit = lock.withLock({ cache[account].map { $0 != nil } ?? present[account] }) { return hit }
        var q = query(account)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard !isOff else { return true }
        let found = SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess
        lock.withLock { present[account] = found }   // lists ask on every redraw
        return found
    }

    static func read(account: String = "api-key") -> String? {
        if let hit = lock.withLock({ cache[account] }) { return hit }
        let value = readUncached(account)
        lock.withLock { cache[account] = .some(value) }
        return value
    }

    private static func readUncached(_ account: String) -> String? {
        #if DEBUG
        // A copy opened for screenshots must not ask for the Keychain password.
        if ProcessInfo.processInfo.environment["MEDIUM_PAGE"] != nil { return nil }
        #endif
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard !isOff, SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// An empty value deletes the item.
    static func write(_ value: String, account: String = "api-key") {
        lock.withLock { cache[account] = .some(value.isEmpty ? nil : value) }
        guard !isOff else { return }
        SecItemDelete(query(account) as CFDictionary)
        guard !value.isEmpty else { return }
        var add = query(account)
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// Where a game's art lives on Steam's CDN. Newer games keep it under hashed paths
/// (…/apps/<id>/<hash>/library_hero.jpg), where the fixed addresses on SteamApp answer 404;
/// IStoreBrowseService/GetItems names the files. Lookups that arrive together share one request, and
/// answers are kept on disk for a week, so the start page needs no lookup at the next launch.
actor SteamArt {
    static let shared = SteamArt()

    /// Addresses to try in order: the named file first, the fixed address as the fallback.
    struct Assets: Sendable {
        var hero: [URL] = []
        var header: [URL] = []
        var portrait: [URL] = []
        var capsule: [URL] = []
        var logo: [URL] = []
    }

    struct Record: Codable, Sendable {
        var hero: String?
        var header: String?
        var portrait: String?
        var capsule: String?
        var fetched = Date()
    }

    static let file = Paths.artCache.appending(path: "steam-art.json")
    private static let maxAge: TimeInterval = 7 * 24 * 3600
    private static let batchSize = 50

    private var records: [Int: Record]?
    private var waiting: [Int: [CheckedContinuation<Assets, Never>]] = [:]
    private var flushScheduled = false

    func assets(for appID: Int) async -> Assets {
        if records == nil {
            records = (try? JSONDecoder().decode([Int: Record].self, from: Data(contentsOf: Self.file))) ?? [:]
        }
        if let r = records?[appID], r.fetched.timeIntervalSinceNow > -Self.maxAge { return Self.assets(appID, r) }
        return await withCheckedContinuation { c in
            waiting[appID, default: []].append(c)
            guard !flushScheduled else { return }
            flushScheduled = true
            Task {
                try? await Task.sleep(for: .milliseconds(15))   // one frame: the rest of the row asks too
                await flush()
            }
        }
    }

    /// Forgets every lookup (Settings → Storage).
    func clear() {
        records = [:]
        try? FileManager.default.removeItem(at: Self.file)
    }

    private func flush() async {
        flushScheduled = false
        let batch = waiting
        waiting = [:]
        let ids = Array(batch.keys)
        for start in stride(from: 0, to: ids.count, by: Self.batchSize) {
            let part = Array(ids[start..<min(start + Self.batchSize, ids.count)])
            let found = await Self.fetch(part)   // nil = no answer (offline): not remembered
            for id in part {
                let r = found.map { $0[id] ?? Record() }
                if let r { records?[id] = r }
                let old = records?[id]           // an expired answer beats none
                for c in batch[id] ?? [] { c.resume(returning: Self.assets(id, r ?? old)) }
            }
        }
        try? FileManager.default.createDirectory(at: Paths.artCache, withIntermediateDirectories: true)
        try? JSONEncoder().encode(records).write(to: Self.file, options: .atomic)
    }

    private static func fetch(_ ids: [Int]) async -> [Int: Record]? {
        let list = ids.map { #"{"appid":\#($0)}"# }.joined(separator: ",")
        var c = URLComponents(string: "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/")!
        c.queryItems = [.init(name: "input_json", value:
            #"{"ids":[\#(list)],"context":{"language":"english","country_code":"DE"},"data_request":{"include_assets":true}}"#)]
        guard let (data, resp) = try? await SteamWebAPI.session.data(from: c.url!),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }

    /// GetItems' answer → file addresses per app. Unknown apps are left out.
    static func parse(_ data: Data) -> [Int: Record]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = (root["response"] as? [String: Any])?["store_items"] as? [[String: Any]] else { return nil }
        var out: [Int: Record] = [:]
        for item in items {
            guard let id = item["id"] as? Int, let assets = item["assets"] as? [String: Any],
                  let format = assets["asset_url_format"] as? String else { continue }
            func address(_ key: String) -> String? {
                (assets[key] as? String).map {
                    "https://shared.akamai.steamstatic.com/store_item_assets/" + format.replacingOccurrences(of: "${FILENAME}", with: $0)
                }
            }
            out[id] = Record(hero: address("library_hero"), header: address("header"),
                             portrait: address("library_capsule_2x") ?? address("library_capsule"),
                             capsule: address("small_capsule"))
        }
        return out
    }

    private static func assets(_ appID: Int, _ r: Record?) -> Assets {
        let plain = SteamApp(appID: appID, name: "")
        func list(_ named: String?, _ fixed: URL) -> [URL] { [named.flatMap { URL(string: $0) }, fixed].compactMap { $0 } }
        return Assets(hero: list(r?.hero, plain.heroURL), header: list(r?.header, plain.headerURL),
                      portrait: list(r?.portrait, plain.portraitURL), capsule: list(r?.capsule, plain.capsuleURL),
                      logo: [plain.logoURL])
    }
}
