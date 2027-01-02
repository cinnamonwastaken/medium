import Foundation

// Suggestions for the start page. Steam's public lists are asked for tags and by app number only; who the
// user is and what they answered stays on this Mac. The ranking (`PickEngine`) is plain arithmetic.

// MARK: - What Steam says about a game

/// The few facts the ranking needs, from Steam's public store data.
struct GameFacts: Codable, Hashable, Sendable {
    var appID: Int
    var name = ""
    /// Most used first, with how often users gave them.
    var tags: [Tag] = []
    var reviews = 0
    var percentPositive = 0
    var descriptors: [Int] = []
    /// Steam's player categories (2 = single player, 1 = multiplayer, 9 = co-op, 36 and 49 = against others ...).
    var players: [Int] = []
    var franchise: String?
    var isGame = true
    var vrOnly = false
    var controller = false
    /// Valve marks the game as not running on SteamOS.
    var failsOnLinux = false
    /// Valve tested it on SteamOS or the Steam Deck and it runs.
    var runsOnLinux: Bool? = nil
    var fetched = Date.distantPast
    // All optional: older files have none of them.
    /// Steam's kind: 0 game, 1 demo, 4 add-on, 11 soundtrack.
    var type: Int? = nil
    /// Developers and publishers.
    var makers: [String]? = nil
    /// The first time it came out anywhere.
    var firstReleased: Date? = nil
    /// Feature categories (Comfort.swift).
    var features: [Int]? = nil
    /// Languages by Steam's numbers: menus, subtitles, voices. nil: Steam gave no list.
    var menus: [Int]? = nil
    var subbed: [Int]? = nil
    var voiced: [Int]? = nil
    var demos: [Int]? = nil

    struct Tag: Codable, Hashable, Sendable { var id: Int; var weight: Double }

    func has(_ tag: Int) -> Bool { tags.contains { $0.id == tag } }

    /// Sexual content. Many big role-playing games carry the nudity tag further down their list; only the
    /// first eight tags count.
    var isAdult: Bool {
        isAdultOnly || tags.prefix(8).contains { [12095, 6650, 9130].contains($0.id) }
    }

    /// Steam's own word for it, without the tags of players.
    var isAdultOnly: Bool { !Set(descriptors).isDisjoint(with: [3, 4]) }

    /// Played against others online, and either only that or known not to run on Linux: nearly always
    /// anti-cheat that Wine cannot satisfy.
    var needsAntiCheat: Bool {
        let versus = players.contains(36) || players.contains(49)
        return versus && (failsOnLinux || !players.contains(2))
    }

    /// Fit to be suggested at all, whatever the user likes.
    func isSuitable(owned: Bool) -> Bool {
        isGame && !vrOnly && !isAdult && !needsAntiCheat && !tags.isEmpty
            && reviews >= (owned ? 50 : 500) && percentPositive >= (owned ? 65 : 78)
    }
}

/// Reads and asks Steam's two public store services.
enum SteamFacts {
    static let batchSize = 100

    /// Facts for app numbers. Numbers Steam does not know come back as non-games, so nobody asks again
    /// tomorrow. nil = no answer (offline).
    static func items(_ ids: [Int]) async -> [GameFacts]? {
        let list = ids.map { #"{"appid":\#($0)}"# }.joined(separator: ",")
        guard let found = await ask("IStoreBrowseService/GetItems", #"{"ids":[\#(list)],\#(common)}"#) else { return nil }
        let known = Set(found.map(\.appID))
        return found + ids.filter { !known.contains($0) }.map { GameFacts(appID: $0, isGame: false, fetched: .now) }
    }

    enum Order: Int { case popular = 11, bestRated = 21 }

    /// Released games that carry the tag.
    static func games(tag: Int, order: Order, count: Int = 100) async -> [GameFacts]? {
        await ask("IStoreQueryService/Query", #"""
        {"query":{"start":0,"count":\#(count),"sort":\#(order.rawValue),"filters":{"released_only":true,"type_filters":{"include_games":true},"tagids_must_match":[{"tagids":["\#(tag)"]}]}},\#(common)}
        """#)
    }

    private static var common: String {
        let german = Preferences.steamLanguage == "german"
        return #""context":{"language":"\#(german ? "german" : "english")","country_code":"\#(german ? "DE" : "US")","steam_realm":1},"#
            + #""data_request":{"include_tag_count":16,"include_basic_info":true,"include_reviews":true,"include_platforms":true,"include_supported_languages":true}"#
    }

    private static func ask(_ service: String, _ json: String) async -> [GameFacts]? {
        guard var c = URLComponents(string: "https://api.steampowered.com/\(service)/v1/") else { return nil }
        c.queryItems = [.init(name: "input_json", value: json)]
        guard let url = c.url, let (data, resp) = try? await SteamWebAPI.session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }

    /// The answer of both services → facts. nil when it is not an answer.
    static func parse(_ data: Data, now: Date = .now) -> [GameFacts]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["response"] as? [String: Any] else { return nil }
        return (response["store_items"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["appid"] as? Int, id > 0, item["success"] as? Int == 1 else { return nil }
            var f = GameFacts(appID: id, name: item["name"] as? String ?? "", fetched: now)
            f.isGame = (item["type"] as? Int ?? 0) == 0 && item["visible"] as? Bool != false && !f.name.isEmpty
            f.tags = (item["tags"] as? [[String: Any]] ?? []).compactMap { t in
                (t["tagid"] as? Int).map { .init(id: $0, weight: t["weight"] as? Double ?? 1) }
            }.sorted { $0.weight > $1.weight }
            let reviews = (item["reviews"] as? [String: Any])?["summary_filtered"] as? [String: Any]
            f.reviews = reviews?["review_count"] as? Int ?? 0
            f.percentPositive = reviews?["percent_positive"] as? Int ?? 0
            f.descriptors = item["content_descriptorids"] as? [Int] ?? []
            let categories = item["categories"] as? [String: Any]
            f.players = categories?["supported_player_categoryids"] as? [Int] ?? []
            f.controller = !(categories?["controller_categoryids"] as? [Int] ?? []).isEmpty
            let platforms = item["platforms"] as? [String: Any]
            f.failsOnLinux = platforms?["steam_os_compat_category"] as? Int == 1
            f.runsOnLinux = (platforms?["steam_os_compat_category"] as? Int).map { $0 >= 2 } ?? (platforms?["steam_deck_compat_category"] as? Int).map { $0 >= 2 }
            f.vrOnly = (platforms?["vr_support"] as? [String: Any])?["vrhmd_only"] as? Bool == true
            let info = item["basic_info"] as? [String: Any]
            // An entry can be a bare number.
            f.franchise = (info?["franchises"] as? [Any])?.lazy.compactMap { ($0 as? [String: Any])?["name"] as? String }.first
            f.type = item["type"] as? Int
            let makers = ["developers", "publishers"].flatMap { (info?[$0] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String } }
            f.makers = makers.isEmpty ? nil : makers
            let release = item["release"] as? [String: Any]
            f.firstReleased = ["original_steam_release_date", "original_release_date", "steam_release_date"]
                .compactMap { release?[$0] as? Double }.filter { $0 > 0 }.min().map { Date(timeIntervalSince1970: $0) }
            f.features = categories?["feature_categoryids"] as? [Int]
            if let spoken = item["supported_languages"] as? [[String: Any]] {
                func with(_ key: String) -> [Int] { spoken.compactMap { $0[key] as? Bool == true ? $0["elanguage"] as? Int ?? 0 : nil } }
                f.menus = with("supported"); f.subbed = with("subtitles"); f.voiced = with("full_audio")
            }
            var demos: [Int] = []
            for d in (item["related_items"] as? [String: Any])?["demos"] as? [[String: Any]] ?? [] {
                if let a = d["appid"] as? Int, a > 0, !demos.contains(a) { demos.append(a) }
            }
            f.demos = demos.isEmpty ? nil : demos
            return f
        }
    }
}

// MARK: - Ranking

/// A game the user likes or plays, which pulls similar ones up.
struct PickSource: Hashable, Sendable {
    enum Kind: Hashable, Sendable { case liked, playsOften, playedOften, played }
    var appID: Int
    var name: String
    var kind: Kind
    /// 0...1
    var weight: Double
}

/// A suggestion as it is kept on disk.
struct SavedPick: Codable, Hashable, Sendable {
    var appID: Int
    var name: String
    var reason: String
    var owned: Bool
}

/// A row of suggestions with one reason behind it.
struct PickRow: Identifiable, Hashable, Sendable {
    enum Kind: Codable, Hashable, Sendable {
        /// Like one game the user plays.
        case like(String)
        /// Very well liked by the few who know them.
        case gems
        /// Begun and put aside.
        case unfinished
        /// Owned, never really played.
        case backlog
        /// Something for half an hour.
        case short
        /// To play with others.
        case together
    }
    var kind: Kind
    var entries: [CatalogEntry]
    var id: Kind { kind }

    var title: String {
        switch kind {
        case .like(let name): L("Weil du \(name) spielst")
        case .gems: L("Geheimtipps")
        case .unfinished: L("Da war doch noch was")
        case .backlog: L("Gekauft und nie gespielt")
        case .short: L("Für eine halbe Stunde")
        case .together: L("Mit Freunden")
        }
    }
}

struct SavedRow: Codable, Hashable, Sendable { var kind: PickRow.Kind; var picks: [SavedPick] }

/// Chooses and orders. No clock, no network, no randomness of its own: same input, same result.
enum PickEngine {
    struct Candidate: Sendable {
        var facts: GameFacts
        var owned: Bool
    }

    static let count = 24

    // MARK: Tags

    /// Tags that say little about a game: nearly every game has some of them.
    private static let broad: [Int: Double] = [
        4182: 0, 492: 0, 113: 0, 493: 0, 7481: 0, 1756: 0.2, 19: 0.3, 21: 0.3, 597: 0.3, 3871: 0.2, 4191: 0.1, 3859: 0.3,
        4166: 0.4, 1697: 0.2, 3839: 0.2, 4305: 0.2, 4252: 0.2, 4175: 0.3, 4747: 0.4, 1669: 0.3, 7208: 0.2, 4711: 0.3,
    ]

    /// What only quick hands with a mouse or a gamepad enjoy, and what plays well with a trackpad.
    private static let quick: Set<Int> = [1774, 1663, 3814, 4637, 4758, 4885, 4255, 1646, 1734, 29482, 3877, 1743, 699, 1100687, 5547, 1023537]
    private static let calm: Set<Int> = [9, 1664, 1666, 1742, 3799, 1677, 1698, 4325, 1741, 14139, 32322, 791774, 12472, 4328, 1770, 1654, 97376, 1738, 11014, 6129]

    private static func moodTags(_ m: Taste.Mood) -> [Int] {
        switch m {
        case .relaxed: [1654, 97376, 552282, 5350, 87918]
        case .story: [1742, 7702, 6426, 42152, 6971]
        case .challenge: [4026, 29482, 3877, 1759, 11095]
        case .any: []
        }
    }

    private static func paceTags(_ p: Taste.Pace) -> [Int] {
        switch p {
        case .short: [4234, 1773, 3959, 1716, 5154, 1665, 7178, 597, 8093]
        case .long: [1695, 122, 4364, 1670, 7332, 3810, 220585, 4474, 4434, 1754, 255534]
        case .any: []
        }
    }

    /// How much of a tag a game has, 0...1, measured against its most used tag.
    private static func share(_ f: GameFacts, _ tag: Int) -> Double {
        guard let top = f.tags.first?.weight, top > 0, let t = f.tags.first(where: { $0.id == tag }) else { return 0 }
        return t.weight / top
    }

    private static func best(_ f: GameFacts, _ tags: [Int]) -> Double { tags.map { share(f, $0) }.max() ?? 0 }

    /// How well a game fits a mood and a length alone ("Pick for me").
    static func fit(_ f: GameFacts, mood: Taste.Mood, pace: Taste.Pace) -> Double {
        var s = best(f, moodTags(mood)) + 0.8 * best(f, paceTags(pace))
        if mood == .relaxed { s -= 0.6 * max(share(f, 4026), share(f, 1667), share(f, 29482)) }
        if pace == .short { s -= 0.3 * best(f, paceTags(.long)) }
        return s
    }

    static func vector(_ f: GameFacts) -> [Int: Double] {
        guard let top = f.tags.first?.weight, top > 0 else { return [:] }
        return Dictionary(f.tags.map { ($0.id, $0.weight / top * (broad[$0.id] ?? 1)) }, uniquingKeysWith: { a, _ in a })
            .filter { $0.value > 0 }
    }

    /// Likeness of two games' tags, 0...1. Adds in the order of the tag numbers, so the last digits never differ.
    static func likeness(_ a: [Int: Double], _ b: [Int: Double]) -> Double {
        func length(_ v: [Int: Double]) -> Double { v.values.map { $0 * $0 }.sorted().reduce(0, +).squareRoot() }
        let both = a.keys.filter { b[$0] != nil }.sorted().reduce(0) { $0 + (a[$1] ?? 0) * (b[$1] ?? 0) }
        let size = length(a) * length(b)
        return size > 0 ? both / size : 0
    }

    // MARK: Signals

    /// The most played games, playtime on a log scale, and the liked ones.
    static func sources(played: [SteamApp], liked: Set<Int>, names: [Int: String], now: Date) -> [PickSource] {
        let most = played.filter { $0.playtimeMinutes >= 120 }
            .sorted { ($0.playtimeMinutes, $1.appID) > ($1.playtimeMinutes, $0.appID) }.prefix(12)
        let top = log(1 + Double(most.first?.playtimeMinutes ?? 0) / 60)
        var out = liked.sorted().compactMap { id in
            names[id].map { PickSource(appID: id, name: shortName($0), kind: .liked, weight: 1) }
        }
        for a in most where !liked.contains(a.appID) {
            let often = a.playtimeMinutes >= 600
            let lately = a.lastPlayed.map { now.timeIntervalSince($0) < 180 * 24 * 3600 } ?? false
            out.append(PickSource(appID: a.appID, name: shortName(a.name), kind: often ? (lately ? .playsOften : .playedOften) : .played,
                                  weight: 0.9 * log(1 + Double(a.playtimeMinutes) / 60) / top))
        }
        return out
    }

    /// The tags to ask Steam's store for: the chosen genres (up to four, others tomorrow), then what the
    /// user's own games have in common.
    static func topics(taste: Taste, sources: [PickSource], facts: [Int: GameFacts], day: Int) -> [Int] {
        var out = taste.genres.sorted { (noise(day, $0.number), $0.rawValue) < (noise(day, $1.number), $1.rawValue) }.prefix(4).map(\.tags[0])
        var sum: [Int: Double] = [:]
        for s in sources { if let f = facts[s.appID] { for (t, w) in vector(f) where broad[t] == nil { sum[t, default: 0] += w * s.weight } } }
        for t in taste.tags.sorted(by: { (noise(day, $0), $0) < (noise(day, $1), $1) }).prefix(3) where !out.contains(t) { out.append(t) }
        for (t, _) in sum.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }).prefix(6) where out.count < 7 && !out.contains(t) { out.append(t) }
        return out
    }

    // MARK: Score

    private enum Why: Hashable { case genre(Taste.Genre), tag(Int), game(PickSource), mood, friends }

    private struct Scored {
        var c: Candidate
        var score: Double
        var whys: [(why: Why, amount: Double)]
        var vector: [Int: Double]
    }

    private static func score(_ c: Candidate, taste: Taste, sources: [(PickSource, [Int: Double])], day: Int) -> Scored? {
        let f = c.facts, v = vector(f)
        var whys: [(why: Why, amount: Double)] = []

        let genres = Taste.Genre.allCases.filter(taste.genres.contains)
            .map { g in (why: Why.genre(g), amount: max(share(f, g.tags[0]), 0.8 * best(f, Array(g.tags.dropFirst())))) }
            .sorted { $0.amount > $1.amount }
        // The best match counts in full; more matches help a little.
        var total = (genres.first?.amount ?? 0) + 0.2 * min(1, genres.dropFirst().reduce(0) { $0 + $1.amount })
        whys += genres

        let games = sources.filter { $0.0.appID != f.appID }.map { s in (why: Why.game(s.0), amount: s.0.weight * likeness(v, s.1)) }
            .sorted { $0.amount > $1.amount }
        total += (games.first?.amount ?? 0) + 0.3 * games.dropFirst().prefix(2).reduce(0) { $0 + $1.amount } / 2
        whys += games.prefix(3)

        let tags = taste.tags.sorted().map { t in (why: Why.tag(t), amount: 0.9 * share(f, t)) }.sorted { $0.amount > $1.amount }
        // Two matches say much more than one: space AND base building.
        total += (tags.first?.amount ?? 0) + 0.6 * (tags.dropFirst().first?.amount ?? 0) + 0.2 * min(1, tags.dropFirst(2).reduce(0) { $0 + $1.amount })
        whys += tags.prefix(3)

        // Without a genre or a game behind it there is nothing to say for a suggestion.
        guard (whys.map(\.amount).max() ?? 0) >= 0.25 else { return nil }

        let mood = 0.4 * best(f, moodTags(taste.mood))
        total += mood
        if taste.mood != .any { whys.append((.mood, mood)) }
        if taste.mood == .relaxed { total -= 0.3 * max(share(f, 4026), share(f, 1667), share(f, 29482)) }
        total += 0.2 * best(f, paceTags(taste.pace))

        let together = !Set(f.players).isDisjoint(with: [1, 9, 24, 38, 39]), coop = !Set(f.players).isDisjoint(with: [9, 38, 39])
        switch taste.company {
        case .friends:
            total += coop ? 0.35 : together ? 0.15 : -0.4
            if coop { whys.append((.friends, 0.35)) }
        case .alone: if !f.players.isEmpty, !f.players.contains(2) { total -= 0.8 }
        case .both: break
        }

        switch taste.input {
        case .trackpad: total += 0.3 * best(f, Array(calm)) - 0.6 * best(f, Array(quick))
        case .controller: total += f.controller ? 0.1 : -0.2
        case .mouse, nil: break
        }

        total += 0.2 * Double(f.percentPositive - 70) / 30 + 0.03 * min(6, log10(Double(max(1, f.reviews))))
        // The gentle shuffle: games that fit about equally well take turns from day to day.
        total += 0.12 * noise(day, f.appID)
        return Scored(c: c, score: total, whys: whys, vector: v)
    }

    // MARK: Choosing

    /// About half owned, half new, taking turns; one side fills up what the other lacks.
    static func choose(_ candidates: [Candidate], taste: Taste, sources: [PickSource], facts: [Int: GameFacts], day: Int, stages: [Int: Stage] = [:], limit: Int = count) -> [SavedPick] {
        let known = sources.compactMap { s in facts[s.appID].flatMap { $0.isGame && !$0.isAdult ? (s, vector($0)) : nil } }
        var seen = Set<Int>()
        let fit = candidates.sorted { ($0.owned ? 0 : 1, $0.facts.appID) < ($1.owned ? 0 : 1, $1.facts.appID) }
            .filter { $0.facts.isSuitable(owned: $0.owned) && !taste.liked.contains($0.facts.appID) && !taste.unwanted.contains($0.facts.appID) && stages[$0.facts.appID] != .finished && seen.insert($0.facts.appID).inserted }
            .compactMap { score($0, taste: taste, sources: known, day: day) }
            .map { s in var s = s; s.score += stages[s.c.facts.appID]?.bonus ?? 0; return s }
            .sorted { ($0.score, $1.c.facts.appID) > ($1.score, $0.c.facts.appID) }

        var used: [Why: Int] = [:], franchises = Set<String>()
        var chosen: [Scored] = []
        /// Takes the best ones left, marking down what resembles the ones already taken.
        func take(_ n: Int, from pool: [Scored]) -> [SavedPick] {
            var left = Array(pool.prefix(150)), out: [SavedPick] = []
            var close = left.map { s in chosen.map { likeness(s.vector, $0.vector) }.max() ?? 0 }
            while out.count < n, !left.isEmpty {
                func value(_ i: Int) -> Double {
                    left[i].score - 0.5 * close[i] - 0.06 * Double(used[pickWhy(left[i].whys, used: used), default: 0])
                }
                var top = 0, topValue = value(0)
                for i in left.indices.dropFirst() { let v = value(i); if v > topValue { top = i; topValue = v } }
                let s = left.remove(at: top)
                close.remove(at: top)
                if let name = s.c.facts.franchise, !franchises.insert(name).inserted { continue }
                let why = pickWhy(s.whys, used: used)
                used[why, default: 0] += 1
                chosen.append(s)
                for i in left.indices { close[i] = max(close[i], likeness(left[i].vector, s.vector)) }
                out.append(SavedPick(appID: s.c.facts.appID, name: s.c.facts.name, reason: text(why, taste), owned: s.c.owned))
            }
            return out
        }

        let ownedPool = fit.filter(\.c.owned), newPool = fit.filter { !$0.c.owned }
        var owned = take(limit / 2, from: ownedPool)
        let new = take(limit - owned.count, from: newPool)
        if owned.count + new.count < limit {
            let taken = Set(owned.map(\.appID))
            owned += take(limit - owned.count - new.count, from: ownedPool.filter { !taken.contains($0.c.facts.appID) })
        }
        var out: [SavedPick] = []
        for i in 0..<max(owned.count, new.count) {
            if i < owned.count { out.append(owned[i]) }
            if i < new.count { out.append(new[i]) }
        }
        return out
    }

    /// The rows below the first one. Each has its own rule; a game stands in one row only.
    static func rows(_ candidates: [Candidate], steam: [SteamApp], taste: Taste, sources: [PickSource], facts: [Int: GameFacts],
                     used first: [SavedPick], day: Int, now: Date, stages: [Int: Stage] = [:]) -> [SavedRow] {
        var used = Set(first.prefix(8).map(\.appID))
        let fit = candidates.filter { $0.facts.isSuitable(owned: $0.owned) && !taste.liked.contains($0.facts.appID) && !taste.unwanted.contains($0.facts.appID) && stages[$0.facts.appID] != .finished }
        let minutes = Dictionary(steam.map { ($0.appID, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [SavedRow] = []

        func add(_ kind: PickRow.Kind, _ list: [(Candidate, Double)], least: Int = 5, reason: (Candidate) -> String) {
            var seen = Set<Int>()
            let best = list.filter { !used.contains($0.0.facts.appID) && seen.insert($0.0.facts.appID).inserted }
                .map { ($0.0, $0.1 + (stages[$0.0.facts.appID]?.bonus ?? 0)) }
                .sorted { ($0.1, $1.0.facts.appID) > ($1.1, $0.0.facts.appID) }.prefix(14)
            guard best.count >= least else { return }
            used.formUnion(best.map(\.0.facts.appID))
            out.append(SavedRow(kind: kind, picks: best.map {
                SavedPick(appID: $0.0.facts.appID, name: $0.0.facts.name, reason: reason($0.0), owned: $0.0.owned)
            }))
        }
        func praise(_ c: Candidate) -> String { L("\(c.facts.percentPositive) % mögen es") }

        // Two of the user's games, others tomorrow.
        let favourites = sources.filter { facts[$0.appID]?.tags.isEmpty == false }.prefix(6)
            .sorted { (noise(day, $0.appID), $0.appID) < (noise(day, $1.appID), $1.appID) }.prefix(2)
        for s in favourites {
            guard let v = facts[s.appID].map(vector) else { continue }
            add(.like(s.name), fit.compactMap { c in
                let l = likeness(v, vector(c.facts))
                return l > 0.35 && c.facts.appID != s.appID ? (c, l + 0.05 * noise(day, c.facts.appID)) : nil
            }, reason: praise)
        }

        /// How well a game fits the answers, for the order inside the other rows.
        let known = sources.compactMap { s in facts[s.appID].map { (s, vector($0)) } }
        func fits(_ c: Candidate) -> Double { score(c, taste: taste, sources: known, day: day)?.score ?? 0 }

        add(.gems, fit.filter { !$0.owned && $0.facts.reviews < 6000 && $0.facts.percentPositive >= 92 }.map { ($0, fits($0)) }, reason: praise)
        // Started, never finished: an hour to ten, and at least two months ago.
        let begun = steam.filter { a in (60...600).contains(a.playtimeMinutes) && (a.lastPlayed.map { now.timeIntervalSince($0) > 60 * 86_400 } ?? false) }
        add(.unfinished, begun.compactMap { a in
            guard let f = facts[a.appID], f.isGame, !f.isAdult, stages[a.appID] != .finished else { return nil }
            return (Candidate(facts: f, owned: true), Double(f.percentPositive) / 100 + 0.4 * noise(day, a.appID))
        }, least: 3) { c in L("\(playtimeText(minutes[c.facts.appID]?.playtimeMinutes ?? 0)) gespielt") }
        add(.short, fit.map { ($0, best($0.facts, paceTags(.short))) }.filter { $0.1 > 0.45 }.map { ($0.0, $0.1 + 0.4 * fits($0.0)) }, reason: praise)
        if taste.company != .alone {
            add(.together, fit.filter { !Set($0.facts.players).isDisjoint(with: [9, 38, 39]) }.map { ($0, fits($0)) }, reason: praise)
        }
        add(.backlog, fit.filter(\.owned).map { ($0, fits($0) + Double($0.facts.percentPositive) / 100) }, reason: praise)
        return out
    }

    /// Owned games for the weekly second chance, the best fit first. The reason is a game the user plays where
    /// there is one; else nil.
    static func ranked(_ games: [GameFacts], taste: Taste, sources: [PickSource], facts: [Int: GameFacts], week: Int) -> [(appID: Int, reason: String?)] {
        let known = sources.compactMap { s in facts[s.appID].map { (s, vector($0)) } }
        return games.map { f -> (Int, Double, String?) in
            guard let s = score(Candidate(facts: f, owned: true), taste: taste, sources: known, day: week) else { return (f.appID, noise(week, f.appID) * 0.1, nil) }
            let game = s.whys.filter { if case .game = $0.why { $0.amount >= 0.25 } else { false } }.max { $0.amount < $1.amount }
            return (f.appID, s.score, game.map { text($0.why, taste) })
        }
        .sorted { ($0.1, $1.0) > ($1.1, $0.0) }.map { (appID: $0.0, reason: $0.2) }
    }

    /// Among the reasons that weigh about as much as the best one, the one given least so far.
    private static func pickWhy(_ whys: [(why: Why, amount: Double)], used: [Why: Int]) -> Why {
        let top = whys.map(\.amount).max() ?? 0
        let good = whys.filter { $0.amount >= 0.75 * top }
        var best = good.first
        for w in good.dropFirst() {
            guard let b = best else { break }
            let (n, m) = (used[w.why, default: 0], used[b.why, default: 0])
            if n < m || (n == m && w.amount > b.amount) { best = w }
        }
        return best?.why ?? .friends
    }

    private static func text(_ why: Why, _ taste: Taste) -> String {
        switch why {
        case .genre(let g): g.reason
        case .tag(let t): L("Passt zu „\(TasteTag.title(t) ?? "")“")
        case .game(let s):
            switch s.kind {
            case .liked: L("Weil dir \(s.name) gefällt")
            case .playsOften: L("Weil du \(s.name) oft spielst")
            case .playedOften: L("Weil du \(s.name) oft gespielt hast")
            case .played: L("Weil du \(s.name) gespielt hast")
            }
        case .mood:
            switch taste.mood {
            case .relaxed, .any: L("Weil du es gern entspannt magst")
            case .story: Taste.Genre.story.reason
            case .challenge: L("Weil du Herausforderungen magst")
            }
        case .friends: L("Gut mit Freunden")
        }
    }

    // MARK: Small things

    /// 0..<1, the same for the same day and number on every Mac (SplitMix64).
    static func noise(_ day: Int, _ n: Int) -> Double {
        var z = UInt64(bitPattern: Int64(day)) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(bitPattern: Int64(n))
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(UInt64(1) << 53)
    }

    private static let editions = ["game of the year edition", "goty edition", "director's cut", "director’s cut", "the final cut",
                                   "definitive edition", "enhanced edition", "special edition", "complete edition", "deluxe edition",
                                   "ultimate edition", "legendary edition", "gold edition", "anniversary edition", "farewell edition",
                                   "remastered", "goty"]

    /// The name without trademark signs and "Definitive Edition".
    static func shortName(_ name: String) -> String {
        var s = name.filter { !"™®©".contains($0) }.trimmingCharacters(in: .whitespaces)
        let trailing = CharacterSet(charactersIn: " -–—:")
        for e in editions where s.lowercased().hasSuffix(" " + e) {
            s = String(s.dropLast(e.count)).trimmingCharacters(in: trailing)
        }
        return s
    }

    /// For telling whether two stores mean the same game. Empty when nothing is left.
    static func matchName(_ name: String) -> String {
        shortName(name).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
            .filter { $0.isLetter || $0.isNumber }
    }
}

extension Taste.Genre {
    /// Steam's tags for the genre, the one to search with first.
    var tags: [Int] {
        switch self {
        case .action: [19, 1646, 4106, 4158, 3955]
        case .adventure: [21, 3834, 4106, 1698]
        case .rpg: [122, 4231, 4474, 4434, 17305, 21725]
        case .strategy: [9, 1741, 1676, 14139, 4364, 1670, 1645]
        case .simulation: [599, 4328, 10235, 87918, 12472, 1100687]
        case .puzzle: [1664, 5537, 6129, 1730, 1738]
        case .platformer: [1625, 5379, 5395, 3877, 1628]
        case .shooter: [1774, 1663, 3814, 4637, 1023537]
        case .horror: [1667, 3978, 1721, 7432]
        case .racing: [699, 1644, 1100687, 4102]
        case .sports: [701, 1254546, 7038, 1753, 5914]
        case .rhythm: [1752, 1621]
        case .roguelike: [1716, 3959, 42804, 1091588]
        case .sandbox: [3810, 1662, 1643, 1702, 7332, 1100689]
        case .story: [1742, 3799, 7702, 6426, 5900]
        case .cozy: [97376, 1654, 552282, 87918]
        }
    }

    fileprivate var number: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

// MARK: - Fetching and keeping

/// Keeps the suggestions of the day and fetches new ones when something changed.
@MainActor
final class SteamPicks {
    static let shared = SteamPicks()

    /// Paths.support/picks.json
    struct File: Codable, Sendable {
        var day = 0
        var key = ""
        var picks: [SavedPick] = []
        var rows: [SavedRow]? = []
        var facts: [Int: GameFacts] = [:]
        /// App numbers per search, by tag and order.
        var pools: [String: Pool] = [:]
        struct Pool: Codable, Sendable { var fetched: Date; var ids: [Int] }
    }

    /// Everything the work needs from the library, copied so that it can run off the main thread.
    private struct Input: Sendable {
        var taste: Taste
        var steam: [SteamApp]
        /// Library games that were played, by Steam number and by name.
        var playedApps: [Int: Date]
        var libraryNames: [String]
        var favorites: Set<Int>
        var day: Int
        var key: String
        var stages: [Int: Stage]

        /// Nothing is known about the user: no suggestions.
        var isEmpty: Bool { taste.isEmpty && favorites.isEmpty && !steam.contains { $0.playtimeMinutes >= 120 } }
    }

    private nonisolated static let url = Paths.support.appending(path: "picks.json")
    private var file: File?
    private var running = false, again = false
    private var failed: (key: String, at: Date)?

    func refresh(_ store: LibraryStore) async {
        guard !running else { again = true; return }
        running = true
        // Its own task: leaving the page that asked must not break the work off halfway.
        await Task {
            repeat { again = false; await update(store) } while again
            running = false
        }.value
    }

    /// What was found the last time, while the opening still covers the page: its shelves are then built once,
    /// not again in front of the user. Asks nobody.
    func restore(_ store: LibraryStore) async {
        await read()
        guard let file, !Self.input(store).isEmpty else { return }
        show(file, in: store)
    }

    private func read() async {
        guard file == nil else { return }
        let read = await Task.detached { (try? JSONDecoder().decode(File.self, from: Data(contentsOf: Self.url))) ?? File() }.value
        if file == nil { file = read }
    }

    private func update(_ store: LibraryStore) async {
        await read()
        guard let old = file else { return }
        var input = Self.input(store)
        guard !input.isEmpty else { if !store.picks.isEmpty { store.picks = []; store.pickRows = [] }; return }
        show(old, in: store)
        guard old.key != input.key || old.day != input.day else { return }
        if let failed, failed.key == input.key, failed.at.timeIntervalSinceNow > -600 { return }

        // Answers come click by click: wait for a pause.
        try? await Task.sleep(for: .milliseconds(600))
        input = Self.input(store)
        guard !input.isEmpty else { return }
        var (new, complete) = await Self.work(input, old)
        if !complete {
            failed = (input.key, .now)
            // Offline: what is there stays, unless the known facts give more.
            if new.picks.count < old.picks.count { new.picks = old.picks; new.rows = old.rows }
            new.key = old.key
            new.day = old.day
        }
        file = new
        show(new, in: store)
        let done = new
        await Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            try? JSONEncoder().encode(done).write(to: Self.url, options: .atomic)
        }.value
    }

    private func show(_ file: File, in store: LibraryStore) {
        let first = entries(file.picks, store)
        if store.picks != first { store.picks = first }
        let rows = (file.rows ?? []).map { PickRow(kind: $0.kind, entries: entries($0.picks, store)) }.filter { $0.entries.count >= 3 }
        if store.pickRows != rows { store.pickRows = rows }
    }

    private func entries(_ picks: [SavedPick], _ store: LibraryStore) -> [CatalogEntry] {
        let steam = Dictionary(store.steamCatalog.map { ($0.appID, $0) }, uniquingKeysWith: { a, _ in a })
        let library = Set(store.games.compactMap(\.steamAppID))
        let stages = store.appStages
        return picks.filter { !store.taste.unwanted.contains($0.appID) && stages[$0.appID] != .finished }.compactMap { p in
            var e: CatalogEntry
            if let app = steam[p.appID] {
                // Bought or installed since: no longer a suggestion from the store.
                guard p.owned else { return nil }
                e = store.entry(app)
            } else {
                guard !p.owned, !library.contains(p.appID) else { return nil }
                e = CatalogEntry(SteamApp(appID: p.appID, name: p.name), detail: p.reason, installed: false)
                e.owned = false
            }
            e.detail = p.reason
            return e
        }
    }

    private static func input(_ store: LibraryStore) -> Input {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        let day = (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
        let played = store.games.filter { $0.lastPlayed != nil }
        var t = store.taste
        t.name = ""
        let favorites = Set(store.games.filter(\.favorite).compactMap(\.steamAppID)).union(store.starred.compactMap { $0.hasPrefix("steam/") ? Int($0.dropFirst(6)) : nil })
        // Which games there are and what was answered; playtimes count from the next day on.
        let parts = [t.genres.map(\.rawValue).sorted().joined(separator: ","), t.company.rawValue, t.pace.rawValue, t.mood.rawValue,
                     t.input?.rawValue ?? "", "rows1", t.tags.sorted().description, t.liked.sorted().description + (t.unwanted.isEmpty ? "" : "-" + t.unwanted.sorted().description), favorites.sorted().description,
                     store.steamCatalog.map(\.appID).sorted().description,
                     store.stages.sorted { $0.key < $1.key }.description,
                     Preferences.steamLanguage]
        return Input(taste: t, steam: store.steamCatalog,
                     playedApps: Dictionary(played.compactMap { g in g.steamAppID.flatMap { a in g.lastPlayed.map { (a, $0) } } }, uniquingKeysWith: max),
                     libraryNames: store.games.map(\.name),
                     favorites: favorites, day: day, key: fingerprint(parts.joined(separator: "|")), stages: store.appStages)
    }

    /// Short and the same after a restart (FNV-1a), so the file holds no answers in words.
    private static func fingerprint(_ s: String) -> String {
        String(s.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16)
    }

    /// The day's work. `complete` is false when Steam did not answer everything.
    nonisolated private static func work(_ i: Input, _ old: File) async -> (File, complete: Bool) {
        let now = Date()
        var f = old, complete = true

        // Hardly or never played, and not started just now.
        let backlog = i.steam.filter { a in
            let last = max(a.lastPlayed ?? .distantPast, i.playedApps[a.appID] ?? .distantPast)
            return a.playtimeMinutes < 60 && now.timeIntervalSince(last) > 30 * 24 * 3600
        }
        let most = i.steam.sorted { ($0.playtimeMinutes, $1.appID) > ($1.playtimeMinutes, $0.appID) }.prefix(12)
        let liked = i.taste.liked.union(i.favorites)

        // Facts about the user's own games: asked once a month each, at most 400 at a time.
        var wanted = liked.sorted() + most.map(\.appID)
        let begun = i.steam.filter { (60...600).contains($0.playtimeMinutes) }.map(\.appID)
        wanted += begun.sorted { PickEngine.noise(i.day, $0) < PickEngine.noise(i.day, $1) }.prefix(120)
        wanted += backlog.map(\.appID).sorted { PickEngine.noise(i.day, $0) < PickEngine.noise(i.day, $1) }
        var asked = Set<Int>()
        let missing = wanted.filter { id in
            asked.insert(id).inserted && now.timeIntervalSince(f.facts[id]?.fetched ?? .distantPast) > 30 * 24 * 3600
        }.prefix(400)
        for start in stride(from: 0, to: missing.count, by: SteamFacts.batchSize) {
            guard let found = await SteamFacts.items(Array(missing.dropFirst(start).prefix(SteamFacts.batchSize))) else { complete = false; break }
            for x in found { f.facts[x.appID] = x }
        }

        let sources = PickEngine.sources(played: i.steam, liked: liked, names: f.facts.mapValues(\.name).filter { !$0.value.isEmpty }, now: now)
        let topics = PickEngine.topics(taste: i.taste, sources: sources, facts: f.facts, day: i.day)

        // Searches: the well-known games of each topic, and the best rated of the first two. Good for three days.
        let searches: [(Int, SteamFacts.Order)] = topics.map { ($0, .popular) } + topics.prefix(2).map { ($0, .bestRated) }
        var pool: [Int] = []
        for (tag, order) in searches {
            let name = "\(tag)-\(order.rawValue)"
            if complete, now.timeIntervalSince(f.pools[name]?.fetched ?? .distantPast) > 3 * 24 * 3600 {
                if let found = await SteamFacts.games(tag: tag, order: order) {
                    for x in found { f.facts[x.appID] = x }
                    f.pools[name] = .init(fetched: now, ids: found.map(\.appID))
                } else { complete = false }
            }
            pool += f.pools[name]?.ids ?? []
        }

        let steamIDs = Set(i.steam.map(\.appID)).union(i.playedApps.keys)
        let steamNames = Set((i.steam.map(\.name) + i.libraryNames).map(PickEngine.matchName))
        var candidates = backlog.compactMap { a in f.facts[a.appID].map { PickEngine.Candidate(facts: $0, owned: true) } }
        for id in pool where !steamIDs.contains(id) {
            guard let x = f.facts[id] else { continue }
            let name = PickEngine.matchName(x.name)
            if !steamNames.contains(name) {
                candidates.append(.init(facts: x, owned: false))
            }
        }
        f.picks = PickEngine.choose(candidates, taste: i.taste, sources: sources, facts: f.facts, day: i.day, stages: i.stages)
        f.rows = PickEngine.rows(candidates, steam: i.steam, taste: i.taste, sources: sources, facts: f.facts, used: f.picks, day: i.day, now: now, stages: i.stages)
        f.key = i.key
        f.day = i.day

        // Keep the file small: searches that are over, and facts nothing refers to, go.
        f.pools = f.pools.filter { now.timeIntervalSince($0.value.fetched) < 7 * 24 * 3600 }
        let keep = Set(wanted).union(f.pools.values.flatMap(\.ids)).union(f.picks.map(\.appID)).union((f.rows ?? []).flatMap(\.picks).map(\.appID))
        f.facts = f.facts.filter { keep.contains($0.key) }
        return (f, complete)
    }
}
