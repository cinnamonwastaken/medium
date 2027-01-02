import Foundation

/// A game in any of the four stores, with its price.
struct Offer: Identifiable, Hashable, Codable, Sendable {
    var store: GameStore
    var key: String
    var name: String
    var wide: URL?
    var poster: URL?
    var link: URL
    var appID: Int?
    /// As the store writes it; empty when it names none.
    var price = ""
    var cents = 0
    /// The sign beside the price. Prices with different ones cannot be compared.
    var money: String { Offers.money(price) }
    var before: String?
    var discount = 0
    var ends: Date?
    /// The same game elsewhere, for more money.
    var also: [Elsewhere] = []
    struct Elsewhere: Hashable, Codable, Sendable { var store: GameStore; var price: String; var link: URL }
    var id: String { "\(store.rawValue)/\(key)" }
}

/// Free for a while, and prices in the stores: Steam's from Steam, Epic's and GOG's from CheapShark. No account, no key.
enum Offers {
    struct Free: Codable, Sendable { var now: [Offer] = []; var missing: [GameStore] = [] }

    static func free() async -> Free {
        async let steam = twice { await freeOnSteam() }
        await Rates.refresh()   // only CheapShark's prices wait for the bank
        async let others = get(sharkURL(Query(upTo: 0, sale: true))).flatMap { parseShark($0, freeSince: 8) }
        let (s, o) = await (steam, others)
        var out = Free()
        out.missing = (s == nil ? [.steam] : []) + (o == nil ? [.epic, .gog] : [])
        out.now = (o ?? []) + (s ?? [])
        return out
    }

    struct Query: Equatable, Sendable {
        var text = ""
        /// In whole units of the user's currency; 0 = free, nil = any.
        var upTo: Int?
        var sale = false
        var order = Order.best
        /// One of Steam's words for a kind of game. The other stores do not know it.
        var tag: Int?
        /// Only what should run well on this Mac.
        var runs = false
        /// "Fits my life" and "Speaks my language".
        var comfort = Comfort.Filter()
        enum Order: String, CaseIterable, Sendable { case best, cheapest, discount }
        var cheapest: Bool { order == .cheapest }
        /// Only Steam can answer this.
        var steamOnly: Bool { tag != nil || runs || comfort.isOn }
        var filters: Bool { upTo != nil || sale || steamOnly }
        var isEmpty: Bool { text.allSatisfy(\.isWhitespace) && !filters }

        /// The same filters for games that are already here.
        func lets(_ i: ShopItem) -> Bool {
            let cents = i.isFree ? 0 : i.price?.cents
            return (upTo.map { m in cents.map { $0 <= m * 100 } ?? false } ?? true) && (!sale || (i.price?.discount ?? 0) > 0)
                && (tag.map { t in i.facts.tags.contains { $0.id == t } } ?? true) && (!runs || RunRating.quick(i) >= .good) && comfort.lets(i.facts)
        }
        func sorted(_ all: [ShopItem]) -> [ShopItem] {
            func cents(_ i: ShopItem) -> Int { i.isFree ? 0 : i.price?.cents ?? .max }
            let at = Array(all.enumerated())
            return switch order {
            case .best: all
            case .cheapest: at.sorted { (cents($0.element), $0.offset) < (cents($1.element), $1.offset) }.map(\.element)
            case .discount: at.sorted { (-($0.element.price?.discount ?? 0), $0.offset) < (-($1.element.price?.discount ?? 0), $1.offset) }.map(\.element)
            }
        }
    }

    /// Steam, and what CheapShark knows of Epic and GOG.
    /// CheapShark can take seconds; `early` gets Steam's games meanwhile.
    static func search(_ q: Query, early: @Sendable ([Offer]) async -> Void = { _ in }) async -> (found: [Offer], missing: [GameStore]) {
        async let others = onShark(q)
        let s = await twice { await onSteam(q) }
        if let s, !s.isEmpty, !q.steamOnly { await early(put(s, [], q)) }
        let g = await others
        return (put(s ?? [], g ?? [], q), (s == nil ? [.steam] : []) + (g == nil && canLimit(q.upTo) ? [.epic, .gog] : []))
    }
    private static func onShark(_ q: Query) async -> [Offer]? {
        if q.steamOnly { return [] }
        await Rates.refresh()
        return await get(sharkURL(q)).flatMap { parseShark($0) }
    }
    private static func put(_ s: [Offer], _ g: [Offer], _ q: Query) -> [Offer] {
        let limit = q.upTo.map { $0 * 100 } ?? .max
        let found = merge(s.filter { $0.cents <= limit }, g.filter { $0.cents <= limit && (!q.sale || $0.discount > 0) }, cheapest: q.cheapest)
        let sorted = q.order == .discount ? found.enumerated().sorted { (-$0.element.discount, $0.offset) < (-$1.element.discount, $1.offset) }.map(\.element) : found
        return front(sorted, q.text)
    }

    /// Steam's search also finds what only sounds alike: games whose name has every typed word stand in front.
    static func front(_ all: [Offer], _ text: String) -> [Offer] {
        func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let typed = words(text)
        guard !typed.isEmpty else { return all }
        func fits(_ o: Offer) -> Bool { let w = words(o.name); return typed.allSatisfy { t in w.contains { $0.hasPrefix(t) } } }
        return all.filter(fits) + all.filter { !fits($0) }
    }

    /// CheapShark counts in dollars: a limit in other money needs a rate. Without one it is not asked, which says nothing about the stores.
    static func canLimit(_ upTo: Int?, currency: String = PriceRegion.currency, rate: Double? = Rates.perDollar(PriceRegion.currency)) -> Bool {
        (upTo ?? 0) <= 0 || currency == "USD" || rate != nil
    }

    /// Steam turns some requests away when many come at once; a moment later it answers.
    private static func twice<T: Sendable>(_ ask: @Sendable () async -> T?) async -> T? {
        if let first = await ask() { return first }
        try? await Task.sleep(for: .seconds(1.5))
        return Task.isCancelled ? nil : await ask()
    }

    /// What a price is counted in: "27,99 €" and "€27.99" are alike, "$27.99" and "CA$27.99" are not. Empty for free games.
    static func money(_ price: String) -> String {
        guard price.contains(where: \.isNumber) else { return "" }
        return String(price.filter { !$0.isNumber && !$0.isWhitespace && !".,'’-–≈".contains($0) }).uppercased()
    }

    /// One line per game, the cheaper store first; both lists keep their order, taking turns.
    static func merge(_ a: [Offer], _ b: [Offer], cheapest: Bool) -> [Offer] {
        var out: [Offer] = [], at: [String: Int] = [:]
        for i in 0..<max(a.count, b.count) {
            for o in [a, b].compactMap({ $0.indices.contains(i) ? $0[i] : nil }) {
                let name = o.name.lowercased().filter { $0.isLetter || $0.isNumber }
                guard let k = at[name], !name.isEmpty, out[k].store != o.store, out[k].also.isEmpty else { at[name] = out.count; out.append(o); continue }
                // In another currency the smaller number says nothing: the first store stays in front.
                let alike = o.money == out[k].money || o.cents == 0 || out[k].cents == 0
                var (best, rest) = alike && o.cents < out[k].cents ? (o, out[k]) : (out[k], o)
                rest.also = []
                best.also = [.init(store: rest.store, price: rest.price, link: rest.link)]
                out[k] = best
            }
        }
        guard cheapest else { return out }
        // Sorted within the currency of the first list; others follow behind.
        let own = out.first { !$0.money.isEmpty }?.money ?? ""
        func rank(_ o: Offer) -> Int { o.money.isEmpty || o.money == own ? 0 : 1 }
        return out.enumerated().sorted { (rank($0.element), $0.element.cents, $0.offset) < (rank($1.element), $1.element.cents, $1.offset) }.map(\.element)
    }

    // MARK: Steam

    private static func ids(_ q: Query) async -> [Int]? {
        var c = URLComponents(string: "https://store.steampowered.com/search/results/")!
        var items = [("start", "0"), ("count", q.comfort.isOn ? "100" : "50"), ("category1", "998"), ("infinite", "1"), ("cc", SteamShop.country), ("l", Preferences.steamLanguage)]
        let term = q.text.trimmingCharacters(in: .whitespaces)
        if !term.isEmpty { items.append(("term", term)) }
        if let m = q.upTo { items.append(("maxprice", m == 0 ? "free" : String(m))) }
        if q.sale { items.append(("specials", "1")) }
        if q.cheapest { items.append(("sort_by", "Price_ASC")) }
        if let t = q.tag { items.append(("tags", String(t))) }
        c.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        return await get(c.url).flatMap { SteamShop.parseList($0) }
    }

    /// nil = no answer.
    private static func onSteam(_ q: Query) async -> [Offer]? {
        guard let ids = await ids(q) else { return nil }
        return ids.isEmpty ? [] : await SteamShop.items(ids)?.filter { $0.isShown && !$0.comingSoon && (!q.runs || RunRating.quick($0) >= .good) && q.comfort.lets($0.facts) }.compactMap(offer)
    }

    private static func freeOnSteam() async -> [Offer]? {
        guard let ids = await ids(Query(upTo: 0, sale: true)) else { return nil }
        guard !ids.isEmpty else { return [] }
        return await SteamShop.items(ids)?.filter { $0.isShown && $0.price?.discount == 100 }.compactMap(offer)
    }

    static func offer(_ i: ShopItem) -> Offer? {
        guard i.price != nil || i.isFree else { return nil }
        return Offer(store: .steam, key: String(i.appID), name: i.name, wide: SteamApp(appID: i.appID, name: "").headerURL,
                     link: SteamApp(appID: i.appID, name: "").storeURL, appID: i.appID, price: i.price?.text ?? L("Kostenlos"),
                     cents: i.price?.cents ?? 0, before: i.price?.before, discount: i.price?.discount ?? 0, ends: i.price?.ends)
    }

    // MARK: Epic and GOG, through CheapShark

    /// CheapShark watches the shops itself and lets anybody use its list, also for money. Its one condition: people reach
    /// a deal through its link. So `link` is always CheapShark's here, never the shop's own address.
    private static func sharkURL(_ q: Query) -> URL? {
        // CheapShark counts in dollars.
        let rate = PriceRegion.currency == "USD" ? 1 : Rates.perDollar(PriceRegion.currency)
        if !canLimit(q.upTo, rate: rate) { return nil }
        var c = URLComponents(string: "https://www.cheapshark.com/api/1.0/deals")!
        var items = [("storeID", "7,25"), ("pageSize", "60")]
        let term = q.text.trimmingCharacters(in: .whitespaces)
        if !term.isEmpty { items.append(("title", term)) }
        if let m = q.upTo { items.append(("upperPrice", String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), Double(m) / (rate ?? 1)))) }
        if q.sale { items.append(("onSale", "1")) }
        if q.cheapest { items.append(("sortBy", "Price")) }
        if q.order == .discount { items.append(("sortBy", "Savings")) }
        c.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        return c.url
    }

    /// Some things stay at "100 % off" for good: only what became free within `days` is a gift.
    static func parseShark(_ data: Data, freeSince days: Double? = nil, now: Date = .now, currency: String = PriceRegion.currency, rate: Double? = Rates.perDollar(PriceRegion.currency)) -> [Offer]? {
        func dollars(_ v: Double) -> String { PriceRegion.money(dollars: v, currency: currency, rate: rate) }
        // In the money it is shown in, so that it can stand beside Steam's.
        let worth = currency == "USD" ? 1 : rate ?? 1
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        var seen: [String: Int] = [:], out: [Offer] = []
        for d in list {
            func text(_ k: String) -> String? { d[k] as? String }
            guard let store = ["7": GameStore.gog, "25": .epic][text("storeID") ?? ""], let name = text("title"), let id = text("dealID"), let link = LowestPrice.link(id),
                  let price = text("salePrice").flatMap(Double.init), let full = text("normalPrice").flatMap(Double.init), price >= 0, price < 10_000, full > 0, full < 10_000 else { continue }
            if let days { guard price == 0, let t = d["lastChange"] as? Double, now.timeIntervalSince1970 - t < days * 86400 else { continue } }
            let off = price < full ? Int(((1 - price / full) * 100).rounded()) : 0
            let o = Offer(store: store, key: text("gameID") ?? id, name: name, wide: text("thumb").flatMap(URL.init).flatMap { $0.scheme == "https" ? $0 : nil }, link: link,
                          appID: text("steamAppID").flatMap(Int.init), price: price == 0 ? L("Kostenlos") : dollars(price), cents: Int((price * worth * 100).rounded()),
                          before: off > 0 ? dollars(full) : nil, discount: off)
            // In both shops: the cheaper one.
            if let k = seen[o.key] { if o.cents < out[k].cents { out[k] = o } } else { seen[o.key] = out.count; out.append(o) }
        }
        return out
    }

    private static func get(_ url: URL?) async -> Data? {
        // One slow store must not keep the others waiting for long.
        guard let url else { return nil }
        var ask = URLRequest(url: url, timeoutInterval: 8)
        if url.host() == "www.cheapshark.com" { ask.setValue("MediumGameLauncher/1.0", forHTTPHeaderField: "User-Agent") }
        guard let (data, resp) = try? await SteamWebAPI.session.data(for: ask), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

/// What is free right now, and which of it the user was told about.
@MainActor @Observable
final class FreeGames {
    private(set) var found = Offers.Free()
    private(set) var loaded = false
    private(set) var loading = false
    @ObservationIgnored private var asked = Date.distantPast
    @ObservationIgnored private var countries = 0

    static let told = "toldFreeGames"
    static var tells: Bool { UserDefaults.standard.bool(forKey: Preferences.Key.tellFree) }

    /// Prices of another country are asked for.
    func forgetPrices() { countries += 1; asked = .distantPast; found = .init(); loaded = false }

    /// Goes on when the page closes: coming back meanwhile found it empty for good.
    func refresh() async {
        guard !loading, asked.timeIntervalSinceNow < -3600 else { return }
        loading = true
        await Task { await load() }.value
    }

    private func load() async {
        defer { loading = false }
        var new = Offers.Free(), of = -1
        // Another country chosen while asking: that answer is in the wrong money.
        while of != countries { of = countries; new = await Offers.free() }
        loaded = true
        if new.missing.count < 3 { asked = .now }
        found = new
        let old = UserDefaults.standard.stringArray(forKey: Self.told)
        let news = Self.news(new.now, told: old)
        // The first look decides what is old: with a store missing, its games would all be news the next time.
        if old == nil ? new.missing.isEmpty : !news.isEmpty { UserDefaults.standard.set((news.map(\.id) + (old ?? [])).prefix(400).map { $0 }, forKey: Self.told) }
        if old != nil, Self.tells { await tell(news) }
    }

    nonisolated static func news(_ now: [Offer], told: [String]?) -> [Offer] { now.filter { told?.contains($0.id) != true } }

    private func tell(_ news: [Offer]) async {
        guard let first = news.first else { return }
        let title = news.count == 1 ? L("\(first.name) ist gerade kostenlos") : L("\(news.count) Spiele sind gerade kostenlos")
        let text = news.count == 1 ? L("Bei \(first.store.title). Hol es dir, dann gehört es dir.") : news.prefix(3).map { "\($0.name) (\($0.store.title))" }.joined(separator: ", ")
        await Notices.send("free", title, text, to: .freeGames)
    }

    /// Now and then while Medium is open, not during a game.
    func watch(_ store: LibraryStore) async {
        while !Task.isCancelled {
            if Self.tells, !store.anyGameRunning { await refresh() }
            try? await Task.sleep(for: .seconds(3 * 3600), tolerance: .seconds(600))
        }
    }
}

extension Preferences.Key { static let tellFree = "tellAboutFreeGames" }
