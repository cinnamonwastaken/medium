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
        case newCode(String)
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
            return .approved(account: r["account_name"] as? String ?? "", steamID: steamID)
        }
        if let url = r["new_challenge_url"] as? String, !url.isEmpty { return .newCode(url) }
        return .waiting(scanned: r["had_remote_interaction"] as? Bool ?? false)
    }

    /// A valid access token, refreshed from the stored refresh token when it is about to expire.
    /// Keychain reads run off the main thread: macOS may ask for the login password first.
    static func accessToken() async -> String? {
        let (access, refresh) = await Task.detached(priority: .userInitiated) {
            (Keychain.read(account: "access"), Keychain.read(account: "refresh"))
        }.value
        if let t = access, let exp = jwtExpiry(t), exp > Date().addingTimeInterval(300) { return t }
        guard let refresh, let sid = jwtSubject(refresh) else { return nil }
        guard let r = try? await post("GenerateAccessTokenForApp", ["refresh_token": refresh, "steamid": sid]),
              let t = r["access_token"] as? String else { return nil }
        Keychain.write(t, account: "access")
        return t
    }

    static var isSignedIn: Bool { Keychain.exists(account: "refresh") }

    static func signOut() {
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
        case .eresult(let r) where Self.expiredCodes.contains(r): "Der QR-Code ist abgelaufen."
        case .eresult(let r): "Steam hat die Anmeldung abgelehnt (Code \(r)). Versuch es noch einmal."
        case .unexpected: "Steam hat unerwartet geantwortet. Versuch es noch einmal."
        }
    }
}
