import Foundation
import Security

/// A game the Steam account owns (from the Web API) plus what we know locally.
struct SteamApp: Identifiable, Codable, Hashable {
    var appID: Int
    var name: String
    var playtimeMinutes: Int = 0
    var lastPlayed: Date?
    var id: Int { appID }

    var headerURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/header.jpg")! }
    /// Wide library art (1920×620) and the transparent title logo, both from Steam's CDN.
    var heroURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/library_hero.jpg")! }
    var logoURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/logo.png")! }
    var capsuleURL: URL { URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/capsule_184x69.jpg")! }
    var storeURL: URL { URL(string: "https://store.steampowered.com/app/\(appID)")! }
}

/// A game installed by the Windows Steam client inside one of our bottles.
struct InstalledSteamApp: Hashable {
    var appID: Int
    var name: String
    var installDir: URL
    var bottleID: Bottle.ID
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
        case .noKey: "Du bist noch nicht bei Steam angemeldet. Melde dich per QR-Code an."
        case .noSteamID: "Es wurde keine Steam-ID gefunden. Melde dich in Steam für Mac an oder trage die ID in den Einstellungen ein."
        case .http(let code): "Steam hat mit Fehler \(code) geantwortet. Prüfe Schlüssel und Steam-ID."
        case .privateProfile: "Steam liefert keine Spiele. Prüfe, ob der Schlüssel zu diesem Konto gehört oder die Spieldetails öffentlich sind."
        }
    }
}

enum SteamWebAPI {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 256 << 20)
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
            .init(name: "include_appinfo", value: "1"), .init(name: "include_played_free_games", value: "1"),
            .init(name: "format", value: "json"),
        ]
        let (data, resp) = try await session.data(from: c.url!)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw SteamError.http(h.statusCode) }
        struct R: Decodable { struct Inner: Decodable { var games: [G]? }; var response: Inner }
        struct G: Decodable { var appid: Int; var name: String?; var playtime_forever: Int?; var rtime_last_played: Int? }
        let r = try JSONDecoder().decode(R.self, from: data)
        guard let games = r.response.games else { throw SteamError.privateProfile }
        return games.map {
            SteamApp(appID: $0.appid, name: $0.name ?? "App \($0.appid)", playtimeMinutes: $0.playtime_forever ?? 0,
                     lastPlayed: ($0.rtime_last_played ?? 0) > 0 ? Date(timeIntervalSince1970: TimeInterval($0.rtime_last_played!)) : nil)
        }
    }

    static func storeDetails(appID: Int) async throws -> SteamStoreDetails? {
        let url = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&l=german")!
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
            nativeMac: ((d["platforms"] as? [String: Any])?["mac"] as? Bool) ?? false)
    }

    static func stripHTML(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "<br>", with: "\n").replacingOccurrences(of: "</li>", with: "\n")
        while let r = out.range(of: "<[^>]+>", options: .regularExpression) { out.removeSubrange(r) }
        return out.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum SteamLocal {
    static let macSteam = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "Steam", directoryHint: .isDirectory)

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
    static func hasSteam(_ bottle: Bottle) -> Bool { FileManager.default.fileExists(atPath: steamExe(in: bottle).path) }

    /// Games the Windows Steam client installed in this bottle (all library folders).
    static func installedApps(in bottle: Bottle) -> [InstalledSteamApp] {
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
                guard let text = try? String(contentsOf: f, encoding: .utf8) else { continue }
                let s = VDF.parse(text)["appstate"]
                guard let id = s?["appid"]?.string.flatMap(Int.init), let dir = s?["installdir"]?.string else { continue }
                out.append(InstalledSteamApp(appID: id, name: s?["name"]?.string ?? dir,
                                             installDir: lib.appending(path: "common/\(dir)", directoryHint: .isDirectory),
                                             bottleID: bottle.id))
            }
        }
        return out
    }

    static func windowsToUnix(_ path: String, prefix: URL) -> URL {
        let p = path.replacingOccurrences(of: "\\\\", with: "/").replacingOccurrences(of: "\\", with: "/")
        let drive = p.prefix(1).lowercased()
        return prefix.appending(path: "drive_\(drive)\(p.dropFirst(2))", directoryHint: .isDirectory)
    }
}

/// Steam secrets (QR sign-in tokens, optional Web API key) live in the login keychain.
enum Keychain {
    private static let service = "app.medium.launcher.steam"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Values read once per launch. Reading a secret's data can make macOS ask for the login
    /// password (always after an ad-hoc rebuild), so views must never read it per frame.
    nonisolated(unsafe) private static var cache: [String: String?] = [:]
    private static let lock = NSLock()

    /// Whether an item exists, without touching its data (never prompts).
    static func exists(account: String = "api-key") -> Bool {
        if let hit = lock.withLock({ cache[account] }) { return hit != nil }
        var q = query(account)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess
    }

    static func read(account: String = "api-key") -> String? {
        if let hit = lock.withLock({ cache[account] }) { return hit }
        let value = readUncached(account)
        lock.withLock { cache[account] = .some(value) }
        return value
    }

    private static func readUncached(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// An empty value deletes the item.
    static func write(_ value: String, account: String = "api-key") {
        lock.withLock { cache[account] = .some(value.isEmpty ? nil : value) }
        SecItemDelete(query(account) as CFDictionary)
        guard !value.isEmpty else { return }
        var add = query(account)
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}
