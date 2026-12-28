import Foundation

/// One thing players made for a game, from Steam's Workshop.
struct WorkshopItem: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var text: String
    var picture: URL?
    var subscribers: Int
    var bytes: Int64
    var updated: Date?
    var tags: [String]
    /// How players voted, 0...100. nil: too few did.
    var liked: Int?
    /// It needs others of the Workshop; Steam takes them along.
    var needsOthers: Bool

    /// Steam's own page of it: comments, reports, the maker.
    var page: URL { URL(string: "https://steamcommunity.com/sharedfiles/filedetails/?id=\(id)")! }
}

/// Steam's Workshop of one game: look, search, subscribe. Steam itself downloads what is subscribed to.
/// Steam documents the questions but not `Subscribe`, so that one may stop working. The same rules in windows/Medium/Core/Workshop.cs.
enum Workshop {
    enum Order: Hashable, CaseIterable { case popular, new, best, mine }
    struct Page: Sendable { var items: [WorkshopItem]; var total: Int }
    static let perPage = 30

    static func page(_ app: Int, _ order: Order, search: String, number: Int, _ cred: SteamWebAPI.Credential) async throws -> Page {
        var q = asked(app, number)
        let words = search.trimmingCharacters(in: .whitespacesAndNewlines)
        // 0 best voted, 1 newest, 3 liked lately, 12 by words.
        q["query_type"] = words.isEmpty ? (order == .new ? "1" : order == .best ? "0" : "3") : "12"
        if words.isEmpty, order == .popular { q["days"] = "30" }
        if !words.isEmpty { q["search_text"] = words }
        for (n, d) in hidden.sorted().enumerated() { q["excluded_content_descriptors[\(n)]"] = "\(d)" }
        return parse(try await SteamWebAPI.call("IPublishedFileService/QueryFiles/v1", cred, q))
    }

    /// What the user subscribed to for this game, up to 500.
    static func mine(_ app: Int, steamID: String, _ cred: SteamWebAPI.Credential) async throws -> [WorkshopItem] {
        var out: [WorkshopItem] = []
        for n in 1...5 {
            var q = asked(app, n); q["type"] = "mysubscriptions"; q["steamid"] = steamID; q["numperpage"] = "100"
            let p = parse(try await SteamWebAPI.call("IPublishedFileService/GetUserFiles/v1", cred, q), all: true)
            out += p.items
            if p.items.isEmpty || n * 100 >= p.total { break }
        }
        return out
    }

    static func subscribe(_ id: String, app: Int, on: Bool, _ cred: SteamWebAPI.Credential) async throws {
        var form = ["publishedfileid": id, "list_type": "1", "appid": "\(app)", "notify_client": "1"]
        if on { form["include_dependencies"] = "1" }
        try await SteamWebAPI.postAsked("IPublishedFileService/\(on ? "Subscribe" : "Unsubscribe")/v1", form, cred)
    }

    private static func asked(_ app: Int, _ number: Int) -> [String: String] {
        ["appid": "\(app)", "page": "\(number)", "numperpage": "\(perPage)", "filetype": "0", "return_vote_data": "1", "return_tags": "1", "return_children": "1",
         "return_details": "1", "return_short_description": "0", "strip_description_bbcode": "1", "language": Preferences.steamLanguage == "german" ? "1" : "0"]
    }

    /// Nudity and what is for adults only (1, 3, 4 in Steam's list) stay on Steam's own page, which asks for the age.
    static let hidden: Set<Int> = [1, 3, 4]

    /// With `all` nothing is left out: the user has it already and must be able to end it.
    static func parse(_ root: [String: Any], all: Bool = false) -> Page {
        let r = root["response"] as? [String: Any]
        let items = (r?["publishedfiledetails"] as? [[String: Any]] ?? []).compactMap { d -> WorkshopItem? in
            guard let id = d["publishedfileid"] as? String, UInt64(id) != nil, (d["result"] as? Int ?? 1) == 1, let title = d["title"] as? String, !title.isEmpty else { return nil }
            if !all, d["banned"] as? Bool == true || !hidden.isDisjoint(with: d["content_descriptorids"] as? [Int] ?? []) { return nil }
            let votes = d["vote_data"] as? [String: Any], up = votes?["votes_up"] as? Int ?? 0, down = votes?["votes_down"] as? Int ?? 0
            return WorkshopItem(id: id, title: title, text: plain(d["file_description"] as? String ?? d["short_description"] as? String ?? ""), picture: picture(d["preview_url"] as? String),
                                subscribers: d["subscriptions"] as? Int ?? 0, bytes: (d["file_size"] as? String).flatMap(Int64.init) ?? (d["file_size"] as? Int).map(Int64.init) ?? 0,
                                updated: (d["time_updated"] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil },
                                tags: (d["tags"] as? [[String: Any]] ?? []).compactMap { $0["display_name"] as? String ?? $0["tag"] as? String },
                                liked: up + down >= 10 ? Int((Double(up) / Double(up + down) * 100).rounded()) : nil, needsOthers: (d["num_children"] as? Int ?? 0) > 0)
        }
        return Page(items: items, total: r?["total"] as? Int ?? items.count)
    }

    /// Only from Steam's own picture servers, and no larger than a card needs.
    static func picture(_ text: String?) -> URL? {
        guard let text, var c = URLComponents(string: text), c.scheme == "https", let host = c.host,
              host.hasSuffix(".steamusercontent.com") || host == "steamuserimages-a.akamaihd.net" || host.hasSuffix(".steamstatic.com") else { return nil }
        if host != "steamuserimages-a.akamaihd.net", !host.hasSuffix(".steamstatic.com") { c.queryItems = [.init(name: "imw", value: "640"), .init(name: "ima", value: "fit"), .init(name: "impolicy", value: "Letterbox"), .init(name: "letterbox", value: "false")] }
        return c.url
    }

    /// Steam's marks for bold, lists and links that are still in the text go; the words stay.
    static func plain(_ s: String) -> String {
        // "\r\n" is one letter to Swift's patterns.
        let text = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacing(/\[(?:img|previewyoutube)[^\]]*\].*?\[\/(?:img|previewyoutube)\]/.ignoresCase().dotMatchesNewlines(), with: "")
            .replacing(/\s*\[\*\]\s*/, with: "\n• ").replacing(/\[\/(?:list|olist|h[1-6])\]/.ignoresCase(), with: "\n").replacing(/\[\/?[a-zA-Z][a-zA-Z0-9]*(?:=[^\]]*)?\]/, with: "").replacing(/\s*\n\s*•/, with: "\n•").replacing(/\n\s*\n\s*\n+/, with: "\n\n")
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(6000))
    }
}

extension SteamWebAPI {
    /// `post`, and once more with the tokens of Steam's shop and its community when the first is refused.
    static func postAsked(_ method: String, _ values: [String: String], _ cred: Credential) async throws {
        do { try await post(method, values, cred) } catch SteamError.http(let status) where [401, 403].contains(status) {
            guard case .accessToken(let first) = cred else { throw SteamError.http(status) }
            for site in ["https://store.steampowered.com/", "https://steamcommunity.com/"] {
                guard let other = await SteamAuth.siteToken(site), other != first else { continue }
                do { try await post(method, values, .accessToken(other)); return } catch SteamError.http(let s) where [401, 403].contains(s) {}
            }
            throw SteamError.http(status)
        }
    }
}
