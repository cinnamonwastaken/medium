import AppKit
import CoreImage.CIFilterBuiltins
import Foundation

/// Steam sign-in by QR code, the same flow the Steam client uses
/// (IAuthenticationService.BeginAuthSessionViaQR → scan in the Steam mobile app → poll).
/// Tokens go to the Keychain; no password ever passes through Medium.
enum SteamAuth {
    struct QRSession: Sendable {
        var clientID: String
        var requestID: String
        var challengeURL: String
        var interval: Double
    }

    enum PollResult: Sendable {
        case waiting(scanned: Bool)
        case newCode(String, client: String?)
        case approved(account: String, steamID: String)
    }

    static let base = "https://api.steampowered.com/IAuthenticationService/"

    private static func post(_ method: String, _ form: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: base + method + "/v1/")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents(); c.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, resp) = try await SteamWebAPI.session.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw SteamError.http(h.statusCode) }
        if let h = resp as? HTTPURLResponse, let r = h.value(forHTTPHeaderField: "x-eresult"), r != "1" {
            throw SteamAuthError.eresult(Int(r) ?? -1)
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["response"] as? [String: Any] ?? [:]
    }

    static func begin() async throws -> QRSession {
        let r = try await post("BeginAuthSessionViaQR", ["device_friendly_name": "Medium (\(Host.current().localizedName ?? "Mac"))",
                                                         "platform_type": "2"])
        guard let cid = r["client_id"] as? String, let rid = r["request_id"] as? String, let url = r["challenge_url"] as? String
        else { throw SteamAuthError.unexpected }
        return QRSession(clientID: cid, requestID: rid, challengeURL: url, interval: (r["interval"] as? Double) ?? 5)
    }

    static func poll(_ s: QRSession) async throws -> PollResult {
        let r = try await post("PollAuthSessionStatus", ["client_id": s.clientID, "request_id": s.requestID])
        if let refresh = r["refresh_token"] as? String, let access = r["access_token"] as? String {
            let steamID = jwtSubject(access) ?? ""
            Keychain.write(refresh, account: "refresh")
            Keychain.write(access, account: "access")
            UserDefaults.standard.set(steamID, forKey: "steamID")
            UserDefaults.standard.set(r["account_name"] as? String ?? "", forKey: "steamAccount")
            await forgetSiteTokens()
            return .approved(account: r["account_name"] as? String ?? "", steamID: steamID)
        }
        if let url = r["new_challenge_url"] as? String, !url.isEmpty { return .newCode(url, client: r["new_client_id"] as? String) }
        return .waiting(scanned: r["had_remote_interaction"] as? Bool ?? false)
    }

    /// A valid access token, refreshed from the stored refresh token when it is about to expire.
    /// Keychain reads run off the main thread: macOS may ask for the login password first.
    static func accessToken() async -> String? { await freshToken().token }

    /// `offline`: Steam could not be asked, so the sign-in may well be fine.
    static func freshToken() async -> (token: String?, offline: Bool) {
        let (access, refresh) = await Task.detached(priority: .userInitiated) {
            (Keychain.read(account: "access"), Keychain.read(account: "refresh"))
        }.value
        if let t = access, let exp = jwtExpiry(t), exp > Date().addingTimeInterval(300) { return (t, false) }
        guard let refresh, let sid = jwtSubject(refresh) else { return (nil, false) }
        var token: String?, offline = false
        do { token = try await post("GenerateAccessTokenForApp", ["refresh_token": refresh, "steamid": sid])["access_token"] as? String }
        catch { offline = isOffline(error) }
        // Medium's sign-in is a web session; Steam may refuse to renew those above and does it like its own web pages do.
        if token == nil, !offline {
            do { token = try await renewWebSession(refresh, steamID: sid) } catch { offline = isOffline(error) }
        }
        guard let token else { return (nil, offline) }
        // Signed out or in anew meanwhile: the old account's token must not come back.
        guard Keychain.read(account: "refresh") == refresh else { return (nil, false) }
        Keychain.write(token, account: "access")
        return (token, false)
    }

    /// No connection, or Steam itself is down: both say nothing about the sign-in.
    static func isOffline(_ error: any Error) -> Bool {
        if error is URLError { return true }
        if case SteamError.http(let code) = error { return code >= 500 || code == 429 }
        return false
    }

    /// What store.steampowered.com does when its session ends: Steam's login server answers with a
    /// one-time ticket, the store turns it into a cookie "steamid||access token". Without the page's name
    /// in `Origin` the login server refuses every such question with 403.
    private static func renewWebSession(_ refresh: String, steamID: String, site: String = "https://store.steampowered.com/") async throws -> String? {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        func form(_ url: URL, _ fields: [String: String], cookie: String? = nil) -> URLRequest {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue(String(site.dropLast()), forHTTPHeaderField: "Origin")
            req.setValue(site, forHTTPHeaderField: "Referer")
            if let cookie { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
            var c = URLComponents(); c.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
            req.httpBody = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
            return req
        }
        let (data, _) = try await session.data(for: form(URL(string: "https://login.steampowered.com/jwt/ajaxrefresh")!,
                                                         ["redir": site],
                                                         cookie: "steamRefresh_steam=\(steamID)%7C%7C\(refresh)"))
        var ticket = webTicket(refreshed: try? JSONSerialization.jsonObject(with: data) as? [String: Any])
        if ticket == nil {
            // The way a fresh sign-in on the web ends; it takes the same long-lived token.
            let id = (0..<12).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
            let (d, _) = try await session.data(for: form(URL(string: "https://login.steampowered.com/jwt/finalizelogin")!, ["nonce": refresh, "sessionid": id, "redir": site]))
            ticket = webTicket(signedIn: try? JSONSerialization.jsonObject(with: d) as? [String: Any], site: site)
        }
        guard let ticket else { return nil }
        let login = ticket.url
        let (_, resp) = try await session.data(for: form(login, ticket.fields))
        guard let http = resp as? HTTPURLResponse, let headers = http.allHeaderFields as? [String: String] else { return nil }
        let value = HTTPCookie.cookies(withResponseHeaderFields: headers, for: login).first { $0.name == "steamLoginSecure" }?.value
        return value?.removingPercentEncoding?.components(separatedBy: "||").last.flatMap { jwtSubject($0) == steamID ? $0 : nil }
    }

    /// Tickets only go to Steam's own addresses.
    private static func ofSteam(_ address: Any?) -> URL? {
        guard let u = (address as? String).flatMap(URL.init), u.scheme == "https", let host = u.host(),
              host == "steampowered.com" || host.hasSuffix(".steampowered.com") || host == "steamcommunity.com" else { return nil }
        return u
    }
    static func webTicket(refreshed r: [String: Any]?) -> (url: URL, fields: [String: String])? {
        guard let r, r["success"] as? Bool == true, let url = ofSteam(r["login_url"]) else { return nil }
        var fields: [String: String] = [:]
        for key in ["steamID", "nonce", "redir", "auth"] { fields[key] = r[key] as? String }
        return (url, fields)
    }
    static func webTicket(signedIn r: [String: Any]?, site: String) -> (url: URL, fields: [String: String])? {
        guard let r, let id = r["steamID"] as? String, let host = URL(string: site)?.host() else { return nil }
        for t in r["transfer_info"] as? [[String: Any]] ?? [] {
            guard let url = ofSteam(t["url"]), url.host() == host, let p = t["params"] as? [String: Any] else { continue }
            return (url, p.compactMapValues { $0 as? String }.merging(["steamID": id]) { a, _ in a })
        }
        return nil
    }

    /// Tokens of Steam's own sites, for questions Steam does not answer to a program's sign-in (friends, the family).
    /// Kept in memory only; after a refusal a site is not asked again for ten minutes.
    @MainActor static func siteToken(_ site: String) async -> String? {
        if let t = spare[site], let exp = jwtExpiry(t), exp > Date().addingTimeInterval(300) { return t }
        guard (spareAsked[site] ?? .distantPast).timeIntervalSinceNow < -600 else { return nil }
        spareAsked[site] = .now
        guard let refresh = await Task.detached(operation: { Keychain.read(account: "refresh") }).value, let sid = jwtSubject(refresh) else { return nil }
        let token = try? await renewWebSession(refresh, steamID: sid, site: site)
        guard await Task.detached(operation: { Keychain.read(account: "refresh") }).value == refresh else { return nil }
        spare[site] = token
        return token
    }
    @MainActor private static var spare: [String: String] = [:]
    @MainActor private static var spareAsked: [String: Date] = [:]
    @MainActor static func forgetSiteTokens() { spare = [:]; spareAsked = [:] }

    static var isSignedIn: Bool { Keychain.exists(account: "refresh") }

    @MainActor static func signOut() {
        forgetSiteTokens()
        Keychain.write("", account: "refresh")
        Keychain.write("", account: "access")
        UserDefaults.standard.removeObject(forKey: "steamAccount")
        try? FileManager.default.removeItem(at: Paths.support.appending(path: "steam-owned.json"))
    }

    // MARK: JWT (claims only; the signature is Steam's business)

    private static func claims(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        guard let d = Data(base64Encoded: b64) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
    static func jwtSubject(_ jwt: String) -> String? { claims(jwt)?["sub"] as? String }
    static func jwtExpiry(_ jwt: String) -> Date? { (claims(jwt)?["exp"] as? Double).map { Date(timeIntervalSince1970: $0) } }

    // MARK: QR image

    static func qrImage(_ text: String, size: CGFloat = 220) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage else { return nil }
        let scale = size / out.extent.width
        let scaled = out.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }
}

enum SteamAuthError: LocalizedError {
    case eresult(Int), unexpected
    /// FileNotFound (9) and Expired (27): the QR session timed out; start a new one.
    static let expiredCodes: Set<Int> = [9, 27]
    var errorDescription: String? {
        switch self {
        case .eresult(let r) where Self.expiredCodes.contains(r): L("Der QR-Code ist abgelaufen.")
        case .eresult(let r): L("Steam hat die Anmeldung abgelehnt (Code \(r)). Versuch es noch einmal.")
        case .unexpected: L("Steam hat unerwartet geantwortet. Versuch es noch einmal.")
        }
    }
}
