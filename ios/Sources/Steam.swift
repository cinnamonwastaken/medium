import Foundation

nonisolated struct Price: Equatable, Sendable { var now: String, before: String?, off: Int, ends: Double }
nonisolated struct Item: Identifiable, Equatable, Sendable {
    var app: Int, name = "", price: Price?, free = false, soon = false, text = "", by = "", review = "", good = 0, shown = true
    var cover: [String], hero: [String], header: [String]
    var id: Int { app }
}
nonisolated struct Gift: Identifiable, Equatable, Sendable { var shop: String, name: String, picture: String?, link: String, before: String?, ends: Double; var id: String { link } }

/// Steam's public shop answers and CheapShark's list of giveaways: no account, no key. The other editions ask the same.
enum Steam {
    private static let lang = german ? "german" : "english"
    private static var land: String { Locale.current.region.map(\.identifier).flatMap { $0.count == 2 ? $0 : nil } ?? "US" }
    private static var kept: [String: (Date, Any)] = [:]
    private static let web: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12; c.httpAdditionalHeaders = ["User-Agent": "Medium"]
        return URLSession(configuration: c)
    }()

    private static func keep<T>(_ key: String, minutes: Double = 30, _ ask: () async -> T?) async -> T? {
        let old = kept[key]
        if let old, old.0.timeIntervalSinceNow > -minutes * 60, let v = old.1 as? T { return v }
        if let new = await ask() { kept[key] = (.now, new); return new }
        return old?.1 as? T
    }
    private static func get(_ url: String) async -> Data? {
        guard let u = URL(string: url), let (d, r) = try? await web.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return d
    }
    private static func ask(_ url: String) async -> Data? {
        if let d = await get(url) { return d }
        do { try await Task.sleep(for: .seconds(1.2)) } catch { return nil }
        return await get(url)
    }
    private static func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
    private static func results(_ more: String) -> String { "https://store.steampowered.com/search/results/?start=0&count=50&category1=998&infinite=1&cc=\(land)&l=\(lang)&\(more)" }

    nonisolated static func ids(_ page: Data?) -> [Int]? {
        guard let page, let o = try? JSONSerialization.jsonObject(with: page) as? [String: Any], let h = o["results_html"] as? String else { return nil }
        var seen: Set<Int> = []
        return h.matches(of: /data-ds-appid="(\d{1,9})"/).compactMap { Int($0.1) }.filter { seen.insert($0).inserted }
    }

    static func items(_ ids: [Int]) async -> [Item]? {
        var all: [Item] = []
        for i in stride(from: 0, to: ids.count, by: 50) {
            let input: [String: Any] = ["ids": ids[i..<min(i + 50, ids.count)].map { ["appid": $0] }, "context": ["language": lang, "country_code": land, "steam_realm": 1] as [String: Any],
                "data_request": ["include_basic_info": true, "include_reviews": true, "include_platforms": true, "include_release": true, "include_assets": true, "include_all_purchase_options": true]]
            guard let j = try? JSONSerialization.data(withJSONObject: input), let a = await ask("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=" + q(String(decoding: j, as: UTF8.self))) else { return all.isEmpty ? nil : all }
            all += await parsed(a)
        }
        for i in all { known[i.app] = i }
        Places.keep(all)
        let order = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return all.sorted { order[$0.app] ?? 0 < order[$1.app] ?? 0 }
    }
    @concurrent private nonisolated static func parsed(_ d: Data) async -> [Item] { parse(d) }

    nonisolated static func parse(_ answer: Data) -> [Item] {
        guard let o = try? JSONSerialization.jsonObject(with: answer) as? [String: Any], let l = (o["response"] as? [String: Any])?["store_items"] as? [[String: Any]] else { return [] }
        return l.compactMap { o in
            guard let app = o["appid"] as? Int, app > 0, let name = o["name"] as? String, !name.isEmpty else { return nil }
            func nice(_ s: Any?) -> String? { (s as? String).flatMap { $0.isEmpty ? nil : $0.replacing(/(\d)€/) { "\($0.1)\u{a0}€" } } }
            let buy = o["best_purchase_option"] as? [String: Any]
            let price = nice(buy?["formatted_final_price"]).map { p in
                Price(now: p, before: nice(buy?["formatted_original_price"]), off: buy?["discount_pct"] as? Int ?? 0,
                      ends: (buy?["active_discounts"] as? [[String: Any]] ?? []).compactMap { $0["discount_end_date"] as? Double }.filter { $0 > 0 }.min() ?? 0)
            }
            let adult = (o["content_descriptorids"] as? [Int] ?? []).contains { $0 == 3 || $0 == 4 }
            let basic = o["basic_info"] as? [String: Any], review = (o["reviews"] as? [String: Any])?["summary_filtered"] as? [String: Any]
            let art = o["assets"] as? [String: Any], form = art?["asset_url_format"] as? String
            func pictures(_ key: String, _ name: String) -> [String] {
                let own = (art?[key] as? String).flatMap { f in f.isEmpty ? nil : form.map { "https://shared.fastly.steamstatic.com/store_item_assets/" + $0.replacingOccurrences(of: "${FILENAME}", with: f) } }
                return [own, plain(app, name)].compactMap(\.self)
            }
            return Item(app: app, name: name, price: price, free: o["is_free"] as? Bool ?? false, soon: (o["release"] as? [String: Any])?["is_coming_soon"] as? Bool ?? false,
                        text: unescape(basic?["short_description"] as? String ?? ""), by: (basic?["developers"] as? [[String: Any]])?.first?["name"] as? String ?? "",
                        review: review?["review_score_label"] as? String ?? "", good: review?["percent_positive"] as? Int ?? 0,
                        shown: o["type"] as? Int ?? 0 == 0 && !adult && (o["platforms"] as? [String: Any])?["windows"] as? Bool != false,
                        cover: pictures("library_capsule", "library_600x900.jpg"), hero: pictures("library_hero", "library_hero.jpg"), header: pictures("header", "header.jpg"))
        }
    }
    nonisolated static func unescape(_ s: String) -> String {
        var s = s.replacing(/<[^>]{1,40}>/, with: "")
        for (a, b) in [("&quot;", "\""), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")] { s = s.replacingOccurrences(of: a, with: b) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    nonisolated static func plain(_ app: Int, _ f: String) -> String { "https://cdn.cloudflare.steamstatic.com/steam/apps/\(app)/\(f)" }

    static var known: [Int: Item] = [:]
    private static var waiting: [Int: [CheckedContinuation<Item?, Never>]] = [:]
    /// Every lookup of the next moment goes into one request.
    static func one(_ app: Int) async -> Item? {
        if let i = known[app] { return i }
        return await withCheckedContinuation { k in
            if waiting.isEmpty {
                Task {
                    try? await Task.sleep(for: .milliseconds(30))
                    let all = waiting; waiting = [:]
                    let got = Dictionary((await items(Array(all.keys)) ?? []).map { ($0.app, $0) }, uniquingKeysWith: { a, _ in a })
                    for (a, list) in all { for w in list { w.resume(returning: got[a]) } }
                }
            }
            waiting[app, default: []].append(k)
        }
    }

    enum Row: String { case top = "filter=topsellers", deals = "specials=1", new = "filter=popularnew&sort_by=Released_DESC" }
    private static func list(_ more: String, _ most: Int) async -> [Item]? {
        guard let i = ids(await ask(results(more))) else { return nil }
        return i.isEmpty ? [] : await items(Array(i.prefix(most)))?.filter(\.shown)
    }
    static func row(_ r: Row) async -> [Item]? { await keep("row \(r)") { await list(r.rawValue, 30) } }
    static func search(_ word: String) async -> [Item]? { await keep("search \(word)") { await list("term=" + q(word), 24) } }

    static func gifts() async -> [Gift]? {
        await keep("gifts", minutes: 60) {
            let s = await list("maxprice=free&specials=1", 50)?.filter { $0.price?.off == 100 }
                .map { Gift(shop: "Steam", name: $0.name, picture: $0.header.first, link: "https://store.steampowered.com/app/\($0.app)", before: $0.price?.before, ends: $0.price?.ends ?? 0) }
            let o = await ask("https://www.cheapshark.com/api/1.0/deals?storeID=7,25&upperPrice=0&onSale=1&pageSize=60").map { shark($0, now: Date.now.timeIntervalSince1970) }
            return s == nil && o == nil ? nil : (o ?? []) + (s ?? [])
        }
    }
    /// CheapShark lets anybody use its list; its one condition is that people reach a deal through its own link. Only what became free within 8 days is a gift.
    nonisolated static func shark(_ answer: Data, now: Double) -> [Gift] {
        var seen: Set<String> = []
        return (try? JSONSerialization.jsonObject(with: answer) as? [[String: Any]] ?? [])?.compactMap { d in
            guard let shop = ["7": "GOG", "25": "Epic Games"][d["storeID"] as? String ?? ""], let id = d["dealID"] as? String, id.wholeMatch(of: /[A-Za-z0-9%\-._~]+/) != nil,
                  Double(d["salePrice"] as? String ?? "") == 0, let before = d["normalPrice"] as? String, Double(before) ?? 0 > 0, now - (d["lastChange"] as? Double ?? 0) <= 8 * 86400,
                  let name = d["title"] as? String, seen.insert(name).inserted else { return nil }
            return Gift(shop: shop, name: name, picture: (d["thumb"] as? String).flatMap { $0.hasPrefix("https://") ? $0 : nil }, link: "https://www.cheapshark.com/redirect?dealID=\(id)", before: "$" + before, ends: 0)
        } ?? []
    }
}
