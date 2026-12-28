import Foundation
import WebKit

/// Whoever signed in to Steam in Medium is signed in on Steam's own pages in the shop window too. Only the short-lived
/// tokens Steam makes for these two pages go there, as the cookie Steam sets itself; the long-lived one stays in the Keychain.
enum ShopSignIn {
    static let sites = ["https://store.steampowered.com/", "https://checkout.steampowered.com/"]
    static func isSteam(_ u: URL) -> Bool { u.scheme == "https" && u.host() == "store.steampowered.com" }

    /// Waits six seconds at most: without an answer Steam's page asks for a sign-in, as before.
    @MainActor static func carry(into store: WKHTTPCookieStore) async {
        guard SteamAuth.isSignedIn else { return }
        let there = await store.allCookies()
        let jobs = sites.filter { !holds(there, $0) }.map { site in
            Task { @MainActor in
                guard let token = await SteamAuth.siteToken(site), !Task.isCancelled, let c = cookie(token, site) else { return }
                await store.setCookie(c)
            }
        }
        guard !jobs.isEmpty else { return }
        let work = Task { @MainActor in for j in jobs { await j.value } }
        let limit = Task { try await Task.sleep(for: .seconds(6)) }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let once = Once(done)
            Task { await work.value; limit.cancel(); once.go() }
            Task { if (try? await limit.value) != nil { jobs.forEach { $0.cancel() } }; once.go() }
        }
    }
    @MainActor private final class Once {
        private var c: CheckedContinuation<Void, Never>?
        init(_ c: CheckedContinuation<Void, Never>) { self.c = c }
        func go() { c?.resume(); c = nil }
    }

    /// Signed in there already, perhaps with another account on purpose: that stays.
    static func holds(_ cookies: [HTTPCookie], _ site: String, now: Date = .now) -> Bool {
        let host = URL(string: site)?.host()
        return cookies.contains { c in
            c.name == "steamLoginSecure" && c.domain == host
                && ((c.value.removingPercentEncoding ?? c.value).components(separatedBy: "||").last.flatMap(SteamAuth.jwtExpiry) ?? .distantPast) > now.addingTimeInterval(300)
        }
    }

    static func cookie(_ token: String, _ site: String) -> HTTPCookie? {
        guard let host = URL(string: site)?.host(), let id = SteamAuth.jwtSubject(token), let end = SteamAuth.jwtExpiry(token) else { return nil }
        return HTTPCookie(properties: [.name: "steamLoginSecure", .value: "\(id)%7C%7C\(token)", .domain: host, .path: "/", .secure: "TRUE", .expires: end, HTTPCookiePropertyKey("HttpOnly"): "TRUE"])
    }
}
