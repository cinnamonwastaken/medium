import Foundation

/// The shop inside Medium, the wish list and friends. Everything is read when a page asks for it and kept
/// for a while; only the wish list and its prices are written to disk.
@MainActor @Observable
final class Shop {
    private(set) var lists: [SteamShop.List: [ShopItem]] = [:]
    /// One topic of the shop, by tag.
    private(set) var topics: [Int: [ShopItem]] = [:]
    /// Topics Steam gave no answer for.
    private(set) var silent: Set<Int> = []
    /// Single games asked for by their page.
    var items: [Int: ShopItem] = [:]
    private(set) var reports: [Int: SteamShop.LinuxReport] = [:]
    private(set) var offline = false
    @ObservationIgnored private var alikes: [Int: [ShopItem]] = [:]
    @ObservationIgnored private var series: [Int: [ShopItem]] = [:]
    @ObservationIgnored private var asked: [String: Date] = [:]
    /// Both count up so that an answer still under way knows it is too late.
    @ObservationIgnored private(set) var signOuts = 0
    @ObservationIgnored private var priceChanges = 0
    @ObservationIgnored private var wishesAgain = false

    // MARK: Wish list

    /// Games the user put on Medium's list, newest first.
    private(set) var own: [Int] = []
    /// From the Steam account.
    private(set) var fromSteam: [Int] = []
    private(set) var wished: [ShopItem] = []
    private(set) var wishesLoading = false
    /// Why Steam's list is missing.
    private(set) var wishNote: String?
    /// The lowest price seen, and the price the user was last told about.
    @ObservationIgnored private var prices: [Int: Seen] = [:]
    @ObservationIgnored private var quiet = false

    /// Told only from this discount on, in percent.
    private(set) var targets: [Int: Int] = [:]

    struct Seen: Codable, Hashable { var lowest: Int; var told: Int? }
    private struct File: Codable { var own: [Int] = []; var steam: [Int] = []; var items: [ShopItem] = []; var prices: [Int: Seen] = [:]; var targets: [Int: Int]? }
    nonisolated private static let file = Paths.support.appending(path: "wishlist.json")

    // MARK: Friends

    private(set) var friends: [SteamFriend] = []
    private(set) var friendsNote: String?
    private(set) var friendsLoading = false
    /// Friends looked at since the start.
    @ObservationIgnored var profiles: [String: FriendProfile] = [:]
    @ObservationIgnored var compared: [String: [ComparedAchievement]] = [:]
    var playing: [SteamFriend] { friends.filter { $0.presence == .playing } }

    init() {
        guard let f = (try? Data(contentsOf: Self.file)).flatMap({ try? JSONDecoder().decode(File.self, from: $0) }) else { Paths.keepCopy(of: Self.file); return }
        own = f.own; fromSteam = f.steam; wished = f.items; prices = f.prices; targets = f.targets ?? [:]
    }

    /// Whether to ask again: not before `minutes` have passed since the last answer.
    private func due(_ key: String, minutes: Double) -> Bool {
        guard (asked[key]?.timeIntervalSinceNow ?? -.infinity) < -minutes * 60 else { return false }
        asked[key] = .now
        return true
    }

    /// Another country: every price is asked for anew, and the lowest one seen was in other money.
    func forgetPrices() {
        priceChanges += 1
        lists = [:]; topics = [:]; items = [:]; alikes = [:]; series = [:]; asked = asked.filter { $0.key == "friends" }
        prices = [:]; wished = []; quiet = true; save()
    }

    // MARK: Shop

    func load(_ list: SteamShop.List) async {
        guard due(list.rawValue, minutes: 60) else { return }
        let money = priceChanges
        guard let ids = await SteamShop.ids(list), let found = await SteamShop.items(ids) else {
            asked[list.rawValue] = nil; offline = lists.isEmpty
            return
        }
        guard money == priceChanges else { return await load(list) }   // another country meanwhile
        offline = false
        lists[list] = found.filter(\.isShown)
        remember(found)
    }

    func load(topic tag: Int) async {
        guard due("t\(tag)", minutes: 240) else { return }
        silent.remove(tag)
        let money = priceChanges
        guard let found = await SteamShop.games(tags: [tag]) else {
            asked["t\(tag)"] = nil
            if !Task.isCancelled { silent.insert(tag) }
            return
        }
        guard money == priceChanges else { return await load(topic: tag) }   // another country meanwhile
        topics[tag] = found.filter(\.isShown)
        remember(found)
    }

    /// Prices of games known by number only.
    func load(_ ids: [Int]) async {
        let new = ids.filter { items[$0].map { $0.fetched.timeIntervalSinceNow < -3600 } ?? true }, money = priceChanges
        guard !new.isEmpty, let found = await SteamShop.items(new), money == priceChanges else { return }
        remember(found)
    }

    private func remember(_ found: [ShopItem]) { for i in found { items[i.appID] = i } }

    /// Popular games that share the two most telling tags, the closest first.
    func alike(_ item: ShopItem) async -> [ShopItem] {
        let key = item.appID
        if let hit = alikes[key] { return hit }
        // Tags nearly every game has say nothing.
        let dull: Set<Int> = [19, 21, 492, 4182, 597, 113, 3859, 1756, 4166, 3871, 4191, 9, 599, 122]
        let telling = item.facts.tags.map(\.id).filter { !dull.contains($0) }
        let tags = Array((telling.isEmpty ? item.facts.tags.map(\.id) : telling).prefix(2))
        guard !tags.isEmpty else { return [] }
        var found = await SteamShop.games(tags: tags) ?? []
        if found.count < 8, let first = tags.first { found += await SteamShop.games(tags: [first]) ?? [] }
        remember(found)
        let mine = PickEngine.vector(item.facts)
        var seen: Set<Int> = [key]
        let list = found.filter { $0.isShown && seen.insert($0.appID).inserted }
            .map { ($0, PickEngine.likeness(mine, PickEngine.vector($0.facts))) }.sorted { $0.1 > $1.1 }.prefix(16).map(\.0)
        alikes[key] = list
        return list
    }

    /// What Steam's search finds for the game's series; Series.members sorts it out. Empty when it names none.
    func seriesFound(_ item: ShopItem) async -> [ShopItem] {
        if let hit = series[item.appID] { return hit }
        var terms = [Series.stem(item.name), item.facts.franchise].compactMap { $0 }
        if terms.count == 2, Series.franchise(terms[0]) == Series.franchise(terms[1]) { terms.removeLast() }
        guard !terms.isEmpty else { return [] }
        var found: [ShopItem] = []
        for term in terms {
            guard let some = await SteamShop.named(term) else { return found }   // no answer: asked again next time
            found += some
        }
        remember(found)
        series[item.appID] = found
        return found
    }

    @discardableResult
    func item(_ id: Int) async -> ShopItem? {
        if let hit = items[id], hit.fetched.timeIntervalSinceNow > -3600 { return hit }
        let money = priceChanges
        if let new = await SteamShop.items([id])?.first, money == priceChanges { items[id] = new }
        return items[id]
    }

    func report(_ id: Int) async -> SteamShop.LinuxReport? {
        if let hit = reports[id] { return hit }
        if let new = await SteamShop.linuxReport(id) { reports[id] = new }
        return reports[id]
    }

    // MARK: Wish list

    func isWished(_ id: Int) -> Bool { own.contains(id) || fromSteam.contains(id) }
    /// Steam's own entries are changed on Steam.
    func isOwnWish(_ id: Int) -> Bool { own.contains(id) }

    /// "Tell me from −50 % on". Puts the game on the list too; nil: no such wish.
    func setTarget(_ percent: Int?, for id: Int) {
        targets[id] = percent
        prices[id]?.told = nil
        if percent != nil, !isWished(id) { toggleWish(id) } else { save() }
    }

    /// Takes a game off the wish list on Steam itself. false: Steam did not do it.
    func removeSteamWish(_ id: Int, _ store: LibraryStore) async -> Bool {
        let began = store.steamStamp
        guard let cred = await store.steamCredential(), (try? await SteamWebAPI.removeWish(id, cred)) != nil else { return false }
        guard began == store.steamStamp else { return true }
        fromSteam.removeAll { $0 == id }
        own.removeAll { $0 == id }
        targets[id] = nil
        wished.removeAll { $0.appID == id }
        save()
        return true
    }

    func toggleWish(_ id: Int) {
        if let i = own.firstIndex(of: id) { own.remove(at: i) } else { own.insert(id, at: 0) }
        if !isWished(id) { wished.removeAll { $0.appID == id }; targets[id] = nil }
        else if !wished.contains(where: { $0.appID == id }), let known = items[id] { wished.insert(known, at: 0) }
        save()
        asked["wishes"] = nil
    }

    /// Reads Steam's list and all prices; tells about new sales when the user wants that.
    func refreshWishes(_ store: LibraryStore, force: Bool = false) async {
        // Asked for anew while one is under way (another country): once more after it.
        guard !wishesLoading else { wishesAgain = wishesAgain || force; return }
        guard due("wishes", minutes: force ? 0 : 180) else { return }
        wishesLoading = true
        defer { wishesLoading = false }
        repeat { wishesAgain = false; await readWishes(store) } while wishesAgain
    }

    private func readWishes(_ store: LibraryStore) async {
        func stamp() -> String { "\(store.steamStamp) \(priceChanges)" }
        let began = stamp()
        if !store.steamID.isEmpty {
            let signedIn = store.hasSteamSignIn
            let cred = signedIn ? await store.steamCredential() : nil
            // Without its sign-in a private profile answers with an empty list: what is known stays.
            var list: [Int]?
            if !signedIn || cred != nil { list = try? await SteamWebAPI.wishlist(cred, steamID: store.steamID) }
            guard began == stamp() else { return }
            if let list { fromSteam = list; wishNote = nil }
            else { wishNote = L("Deine Wunschliste von Steam ist gerade nicht erreichbar."); asked["wishes"] = nil }
        }
        // Bought in the meantime: no longer a wish.
        let have = Set(store.steamCatalog.map(\.appID))
        own.removeAll(where: have.contains)
        targets = targets.filter { !have.contains($0.key) }
        var seen: Set<Int> = []
        let ids = (own + fromSteam).filter { !have.contains($0) && seen.insert($0).inserted }
        guard !ids.isEmpty else { wished = []; quiet = false; save(); return }
        let found = await SteamShop.items(ids, whole: true)
        guard began == stamp() else { return }
        guard let found else { asked["wishes"] = nil; return }
        wished = found
        let news = Self.sales(found, &prices, targets: targets)
        save()
        // The user knows these sales, only not in this money.
        if quiet { quiet = false; return }
        await Self.tell(news.filter { Preferences.tellsSales || targets[$0.appID] != nil })
    }

    /// Now and then while Medium is open, not during a game: a sale must not wait until the wish list is opened.
    func watch(_ store: LibraryStore) async {
        try? await Task.sleep(for: .seconds(20))   // the start comes first
        while !Task.isCancelled {
            if Preferences.tellsSales || !targets.isEmpty, !store.anyGameRunning { await refreshWishes(store) }
            try? await Task.sleep(for: .seconds(3 * 3600 + 60), tolerance: .seconds(600))
        }
    }

    /// Which games went on sale since the user was last told. Pure, so that it can be tested.
    nonisolated static func sales(_ items: [ShopItem], _ prices: inout [Int: Seen], targets: [Int: Int] = [:]) -> [ShopItem] {
        var news: [ShopItem] = []
        for i in items {
            guard let p = i.price else { continue }
            var s = prices[i.appID] ?? Seen(lowest: p.cents)
            s.lowest = min(s.lowest, p.cents)
            if p.discount == 0 { s.told = nil }   // over: the next sale is news again
            else if let t = targets[i.appID], p.discount < t { }   // not cheap enough yet
            else if s.told.map({ p.cents < $0 }) ?? true { news.append(i); s.told = p.cents }
            prices[i.appID] = s
        }
        return news
    }

    private static func tell(_ news: [ShopItem]) async {
        guard let first = news.first else { return }
        let title = news.count == 1 ? L("\(first.name) ist im Angebot") : L("\(news.count) Spiele deiner Wunschliste sind im Angebot")
        let text = news.count == 1 ? L("Jetzt \(first.priceText), \(first.price?.discount ?? 0) % günstiger.")
            : news.prefix(3).map { "\($0.name): \($0.priceText)" }.joined(separator: ", ")
        await Notices.send("sale", title, text, to: news.count == 1 ? .steam(first.appID) : .wishes)
    }

    /// macOS asks the user the first time. False when they said no.
    static func askToTell() async -> Bool { await Notices.allow() }

    private func save() {
        let f = File(own: own, steam: fromSteam, items: wished, prices: prices, targets: targets)
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            try? JSONEncoder().encode(f).write(to: Self.file, options: .atomic)
        }
    }

    // MARK: Friends

    func refreshFriends(_ store: LibraryStore, force: Bool = false) async {
        guard store.hasSteamSignIn, !store.steamID.isEmpty else { friends = []; friendsNote = nil; return }
        guard !friendsLoading, due("friends", minutes: force ? 0 : 1) else { return }
        friendsLoading = true
        defer { friendsLoading = false }
        let began = store.steamStamp
        guard let cred = await store.steamCredential() else {
            let offline = await SteamAuth.freshToken().offline
            guard began == store.steamStamp else { return }
            friendsNote = offline ? L("Deine Freunde sind gerade nicht erreichbar.") : L("Die Anmeldung bei Steam ist abgelaufen.")
            return
        }
        do {
            let found = try await SteamWebAPI.friends(cred, steamID: store.steamID)
            guard began == store.steamStamp else { return }
            friends = found
            friendsNote = nil
        } catch where began != store.steamStamp {
        } catch SteamError.http(let code) where code > 0 {
            friendsNote = L("Steam gibt deine Freundesliste nicht heraus (Fehler \(code)). Melde dich in den Einstellungen neu bei Steam an.")
        } catch { friendsNote = L("Deine Freunde sind gerade nicht erreichbar.") }
    }

    /// Signed out: nothing of the account stays.
    func forgetAccount() {
        signOuts += 1
        // A price the user wants to hear about is a mark made in Medium: that game stays on Medium's list.
        own += fromSteam.filter { targets[$0] != nil && !own.contains($0) }
        friends = []; profiles = [:]; compared = [:]; friendsNote = nil; wishNote = nil; fromSteam = []
        wished.removeAll { !own.contains($0.appID) }
        targets = targets.filter { own.contains($0.key) }
        asked["friends"] = nil; asked["wishes"] = nil
        save()
    }

    #if DEBUG
    /// Made-up people for screenshots of a test copy.
    func pretend(_ f: [SteamFriend]) { friends = f }
    #endif
}

extension Preferences {
    static var tellsSales: Bool { UserDefaults.standard.bool(forKey: Key.tellSales) }
}
extension Preferences.Key {
    static let tellSales = "tellAboutSales"
}

extension LibraryStore {
    /// Never touches the secret itself.
    var hasSteamSignIn: Bool { SteamAuth.isSignedIn || Keychain.exists() }

    /// Everything known about how a game will run here.
    func rating(appID: Int?, game: Game? = nil) async -> RunRating {
        let g = game ?? appID.flatMap { id in games.first { $0.steamAppID == id } }
        var input = RunRating.Input(antiCheat: g?.analysis?.antiCheat ?? [], sessions: g.flatMap { sessions[$0.id] } ?? [], chip: SystemInfo.chip)
        input.directX = switch GraphicsAPI.used(from: g?.analysis?.graphics ?? []) { case .d3d9?: 9; case .d3d10?: 10; case .d3d11?: 11; case .d3d12?: 12; default: nil }
        if g?.isMacProgram == true { return RunRating(level: .native, reasons: [L("Ein Mac-Programm. Medium startet es, um alles andere kümmert es sich selbst.")]) }
        if let id = appID {
            async let item = shop.item(id)
            async let report = shop.report(id)
            async let page = details(for: id)
            let (i, r, d) = await (item, report, page)
            input.facts = i?.facts; input.report = r
            // An installed Windows copy is what runs here, whatever else there is.
            input.nativeMac = g == nil && steamInstalled[id] == nil && (d?.nativeMac ?? i?.nativeMac ?? false)
            if input.directX == nil { input.directX = d?.directXVersion }
            input.vulkan = d?.mentionsVulkan ?? false
        }
        return RunRating.rate(input)
    }

    /// The list is public; which ones the user has needs the sign-in. Newest first.
    func achievementList(for appID: Int) async -> [SteamAchievement]? {
        if let hit = achievementLists[appID] { return hit }
        let began = steamStamp, signedIn = hasSteamSignIn
        let cred = signedIn ? await steamCredential() : nil
        guard let list = try? await SteamWebAPI.achievementList(cred, steamID: steamID, appID: appID), began == steamStamp else { return nil }
        // Signed in but no token just now: nothing of the user's own is marked, so ask again next time.
        if !signedIn || cred != nil { achievementLists[appID] = list }
        return list
    }
}
