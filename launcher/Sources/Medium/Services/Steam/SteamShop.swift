import Foundation

// Steam's public shop: lists, prices, pictures. Asked by app number, list or tag only; nothing about the
// user goes along except language and country, which decide text and currency.

/// A game as the shop shows it.
struct ShopItem: Codable, Hashable, Identifiable, Sendable {
    var facts: GameFacts
    var price: Price?
    var isFree = false
    var comingSoon = false
    var released: Date?
    var rating = ""
    var summary = ""
    var developer: String?
    /// There is a version for the Mac.
    var nativeMac = false
    var windows = true
    var fetched = Date.distantPast

    var id: Int { facts.appID }
    var appID: Int { facts.appID }
    var name: String { facts.name }

    struct Price: Codable, Hashable, Sendable {
        var text: String
        var cents: Int
        var before: String?
        var discount = 0
        var ends: Date?
    }

    var priceText: String {
        if let price { return price.text }
        return isFree ? L("Kostenlos") : comingSoon ? L("Erscheint bald") : ""
    }

    /// Fit to be shown without being asked for.
    var isShown: Bool { facts.isGame && !facts.vrOnly && !facts.isAdult && windows }

    @MainActor func entry(_ store: LibraryStore) -> CatalogEntry {
        if let app = store.steamApp(appID) { return store.entry(app) }
        var e = CatalogEntry(SteamApp(appID: appID, name: name), detail: priceText, installed: false)
        e.owned = false
        return e
    }
}

enum SteamShop {
    /// Steam's own lists.
    enum List: String, CaseIterable, Sendable {
        case top, deals, new, soon

        fileprivate var query: String {
            switch self {
            case .top: "filter=topsellers"
            case .deals: "specials=1"
            case .new: "filter=popularnew&sort_by=Released_DESC"
            case .soon: "filter=popularcomingsoon"
            }
        }
    }

    static var country: String { PriceRegion.country }

    /// App numbers of a list, best first. nil = no answer.
    static func ids(_ list: List) async -> [Int]? {
        let s = "https://store.steampowered.com/search/results/?query&start=0&count=50&category1=998&infinite=1&cc=\(country)&l=\(Preferences.steamLanguage)&" + list.query
        guard let url = URL(string: s), let (data, resp) = try? await SteamWebAPI.session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parseList(data)
    }

    /// Games with a word in their name and one tag.
    static func search(_ term: String, tag: Int) async -> [ShopItem] {
        var c = URLComponents(string: "https://store.steampowered.com/search/results/")!
        c.queryItems = [("term", term), ("tags", String(tag)), ("start", "0"), ("count", "50"), ("category1", "998"), ("infinite", "1"),
                        ("cc", country), ("l", Preferences.steamLanguage)].map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = c.url, let (data, resp) = try? await SteamWebAPI.session.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
              let ids = parseList(data), !ids.isEmpty else { return [] }
        return await items(ids) ?? []
    }

    /// Games Steam's search finds for a name. nil = no answer.
    static func named(_ term: String) async -> [ShopItem]? {
        var c = URLComponents(string: "https://store.steampowered.com/search/results/")!
        c.queryItems = [("term", term), ("start", "0"), ("count", "50"), ("category1", "998"), ("infinite", "1"),
                        ("cc", country), ("l", Preferences.steamLanguage)].map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = c.url, let (data, resp) = try? await SteamWebAPI.session.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
              let ids = parseList(data) else { return nil }
        return ids.isEmpty ? [] : await items(ids)
    }

    static func parseList(_ data: Data) -> [Int]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let html = root["results_html"] as? String else { return nil }
        var seen: Set<Int> = []
        // A bundle carries several numbers and is no single game.
        return html.matches(of: /data-ds-appid="(\d+)"/).compactMap { Int($0.1) }.filter { seen.insert($0).inserted }
    }

    /// `whole`: a part of the answer is none, for lists that are kept.
    static func items(_ ids: [Int], whole: Bool = false) async -> [ShopItem]? {
        var out: [ShopItem] = []
        for start in stride(from: 0, to: ids.count, by: 50) {
            let part = ids[start..<min(start + 50, ids.count)]
            let list = part.map { #"{"appid":\#($0)}"# }.joined(separator: ",")
            guard let found = await ask("IStoreBrowseService/GetItems", #"{"ids":[\#(list)],\#(common)}"#) else { return whole || out.isEmpty ? nil : out }
            out += found
        }
        let place = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        return out.sorted { place[$0.appID, default: .max] < place[$1.appID, default: .max] }
    }

    /// Popular released games that carry every one of the tags.
    static func games(tags: [Int], order: SteamFacts.Order = .popular, count: Int = 50) async -> [ShopItem]? {
        let must = tags.map { #"{"tagids":["\#($0)"]}"# }.joined(separator: ",")
        return await ask("IStoreQueryService/Query", #"""
        {"query":{"start":0,"count":\#(count),"sort":\#(order.rawValue),"filters":{"released_only":true,"type_filters":{"include_games":true},"tagids_must_match":[\#(must)]}},\#(common)}
        """#)
    }

    private static var common: String {
        #""context":{"language":"\#(Preferences.steamLanguage)","country_code":"\#(country)","steam_realm":1},"#
            + #""data_request":{"include_tag_count":16,"include_basic_info":true,"include_reviews":true,"include_platforms":true,"include_release":true,"include_all_purchase_options":true,"include_supported_languages":true}"#
    }

    private static func ask(_ service: String, _ json: String) async -> [ShopItem]? {
        guard var c = URLComponents(string: "https://api.steampowered.com/\(service)/v1/") else { return nil }
        c.queryItems = [.init(name: "input_json", value: json)]
        guard let url = c.url, let (data, resp) = try? await SteamWebAPI.session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }

    /// "27,99€" as every other store writes it: "27,99 €".
    static func spaced(_ price: String?) -> String? { price?.replacing(/(\d)€/) { "\($0.1)\u{a0}€" } }

    static func parse(_ data: Data, now: Date = .now) -> [ShopItem]? {
        guard let facts = SteamFacts.parse(data, now: now),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = (root["response"] as? [String: Any])?["store_items"] as? [[String: Any]] else { return nil }
        let byID = Dictionary(raw.compactMap { r in (r["appid"] as? Int).map { ($0, r) } }, uniquingKeysWith: { a, _ in a })
        return facts.compactMap { f in
            guard let r = byID[f.appID] else { return nil }
            var i = ShopItem(facts: f, fetched: now)
            i.isFree = r["is_free"] as? Bool ?? false
            if let b = r["best_purchase_option"] as? [String: Any], let text = spaced(b["formatted_final_price"] as? String) {
                let ends = (b["active_discounts"] as? [[String: Any]])?.compactMap { $0["discount_end_date"] as? Double }.min()
                i.price = .init(text: text, cents: number(b["final_price_in_cents"]) ?? 0, before: spaced(b["formatted_original_price"] as? String),
                                discount: b["discount_pct"] as? Int ?? 0, ends: ends.map { Date(timeIntervalSince1970: $0) })
            }
            let release = r["release"] as? [String: Any]
            i.comingSoon = release?["is_coming_soon"] as? Bool ?? false
            i.released = (release?["steam_release_date"] as? Double).map { Date(timeIntervalSince1970: $0) }
            i.rating = ((r["reviews"] as? [String: Any])?["summary_filtered"] as? [String: Any])?["review_score_label"] as? String ?? ""
            let info = r["basic_info"] as? [String: Any]
            i.summary = info?["short_description"] as? String ?? ""
            i.developer = (info?["developers"] as? [[String: Any]])?.first?["name"] as? String
            let platforms = r["platforms"] as? [String: Any]
            i.nativeMac = platforms?["mac"] as? Bool ?? false
            i.windows = platforms?["windows"] as? Bool ?? true
            return i
        }
    }

    /// Steam sends 64-bit numbers as text.
    private static func number(_ v: Any?) -> Int? { v as? Int ?? (v as? String).flatMap(Int.init) }

    // MARK: One game

    /// Steam's own test on SteamOS: the same Wine family Medium uses, so what fails there fails here.
    enum LinuxReport: String, Codable, Sendable { case works, playable, antiCheat, fails, untested }

    static func linuxReport(_ appID: Int) async -> LinuxReport? {
        guard let url = URL(string: "https://store.steampowered.com/saleaction/ajaxgetdeckappcompatibilityreport?nAppID=\(appID)&l=english"),
              let (data, resp) = try? await SteamWebAPI.session.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parseReport(data)
    }

    static func parseReport(_ data: Data) -> LinuxReport? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], root["success"] as? Int == 1 else { return nil }
        guard let r = root["results"] as? [String: Any] else { return .untested }
        let items = (r["resolved_items"] as? [[String: Any]] ?? []) + (r["steamos_resolved_items"] as? [[String: Any]] ?? [])
        if items.contains(where: { ($0["loc_token"] as? String)?.contains("AntiCheat") == true }) { return .antiCheat }
        // The Steam Deck can refuse a game for its small screen or its buttons: SteamOS itself counts more.
        switch r["steamos_resolved_category"] as? Int ?? 0 {
        case 2, 3: return .works
        case 1: return .fails
        default: break
        }
        return switch r["resolved_category"] as? Int ?? 0 { case 3: .works; case 2: .playable; case 1: .fails; default: .untested }
    }
}

/// Pictures and trailers of a game's shop page.
struct ShopMedia: Codable, Hashable, Sendable {
    struct Shot: Codable, Hashable, Identifiable, Sendable { var small: URL; var full: URL; var id: URL { full } }
    struct Trailer: Codable, Hashable, Identifiable, Sendable { var name: String; var still: URL; var stream: URL; var id: URL { stream } }
    var shots: [Shot] = []
    var trailers: [Trailer] = []

    /// From appdetails' "data".
    init(_ d: [String: Any]) {
        func address(_ v: Any?) -> URL? { (v as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } }
        shots = (d["screenshots"] as? [[String: Any]] ?? []).compactMap { s in
            address(s["path_thumbnail"]).flatMap { small in address(s["path_full"]).map { Shot(small: small, full: $0) } }
        }
        trailers = (d["movies"] as? [[String: Any]] ?? []).compactMap { m in
            address(m["hls_h264"]).flatMap { stream in
                address(m["thumbnail"]).map { Trailer(name: m["name"] as? String ?? "", still: $0, stream: stream) }
            }
        }
    }
}
