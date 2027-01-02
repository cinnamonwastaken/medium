import CommonCrypto
import Foundation
import LocalAuthentication

/// Medium Mini: Medium for a child. Games above the child's age stay visible but locked until a parent says yes
/// with a PIN, and play time has its limits. It guards Medium only: Steam itself and a browser stay as open
/// as the Mac leaves them, and the setup says so.
@MainActor @Observable final class Family {
    enum Lock: Equatable, Sendable { case age(Int), unrated, blocked, time, bedtime
        /// Not about playing: removing a game, or closing Medium while one runs.
        case parents
        /// Asks for time, not for the game.
        var isAboutTime: Bool { self == .time || self == .bedtime }
    }

    /// How long a parent unlocks a game.
    enum Span: CaseIterable, Identifiable, Sendable {
        case hour, twoHours, fourHours, today, forever
        var id: Self { self }
        var title: String {
            switch self {
            case .hour: L("1 Stunde"); case .twoHours: L("2 Stunden"); case .fourHours: L("4 Stunden")
            case .today: L("Nur heute"); case .forever: L("Für immer")
            }
        }
        func end(from now: Date, calendar: Calendar = .current) -> Date {
            switch self {
            case .hour: now.addingTimeInterval(3600)
            case .twoHours: now.addingTimeInterval(7200)
            case .fourHours: now.addingTimeInterval(14400)
            case .today: calendar.nextDate(after: now, matching: DateComponents(hour: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(43200)
            case .forever: .distantFuture
            }
        }
    }

    struct Grant: Codable, Equatable, Sendable { var name: String; var until: Date }
    struct Ask: Codable, Equatable, Identifiable, Sendable { var key: String; var name: String; var appID: Int?; var date: Date; var id: String { key } }

    struct Rules: Codable, Equatable, Sendable {
        /// "For good" also lifts a parent's earlier lock.
        mutating func allow(_ key: String, _ name: String, _ span: Span, now: Date = .now) {
            grants[key] = Grant(name: name, until: span.end(from: now))
            if span == .forever { blocked[key] = nil }
            asks.removeAll { $0.key == key }
        }

        var on = false
        var age = 10
        var salt = Data(), hash = Data()
        var grants: [String: Grant] = [:]
        /// Locked by a parent although the age fits.
        var blocked: [String: String] = [:]
        var asks: [Ask] = []
        /// Minutes a day; 0 is no limit.
        var weekday = 0, weekend = 0
        /// Minutes after midnight.
        var bedtime = false, bedFrom = 20 * 60, bedTo = 7 * 60
        /// End a running game when the time is up, instead of only saying so.
        var endsGames = false
        var extra: [String: Int] = [:]
        var lateUntil = Date.distantPast, freeUntil = Date.distantPast
        var fails = 0, waitUntil = Date.distantPast

        init() {}
        init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            func get<T: Decodable>(_ k: CodingKeys, _ v: inout T) { if let x = try? c.decode(T.self, forKey: k) { v = x } }
            get(.on, &on); get(.age, &age); get(.salt, &salt); get(.hash, &hash); get(.grants, &grants); get(.blocked, &blocked); get(.asks, &asks)
            get(.weekday, &weekday); get(.weekend, &weekend); get(.bedtime, &bedtime); get(.bedFrom, &bedFrom); get(.bedTo, &bedTo); get(.endsGames, &endsGames)
            get(.extra, &extra); get(.lateUntil, &lateUntil); get(.freeUntil, &freeUntil); get(.fails, &fails); get(.waitUntil, &waitUntil)
        }

        /// Whether a game is locked, by age and by what the parents decided. The parents' word goes first.
        func lock(key: String, rating: AgeRating?, now: Date) -> Lock? {
            if let g = grants[key], g.until > now { return nil }
            if blocked[key] != nil { return .blocked }
            guard let a = rating?.age else { return .unrated }
            return a > age ? .age(a) : nil
        }

        /// Minutes left to play, and what ends them. nil: no end in sight.
        func left(played: Int, now: Date, calendar: Calendar = .current) -> (minutes: Int, by: Lock)? {
            guard now >= freeUntil else { return nil }
            var out: (Int, Lock)?
            let limit = calendar.isDateInWeekend(now) ? weekend : weekday
            if limit > 0 { out = (max(limit + extra[PlayLog.day(now, calendar), default: 0] - played, 0), .time) }
            if bedtime, bedFrom != bedTo {
                let c = calendar.dateComponents([.hour, .minute], from: now), m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                let asleep = bedFrom < bedTo ? (bedFrom..<bedTo).contains(m) : m >= bedFrom || m < bedTo
                // Time a parent added counts past the bedtime too, also when they gave it before that.
                let till = max(Int(lateUntil.timeIntervalSince(now) / 60), asleep ? 0 : (bedFrom - m + 1440) % 1440)
                if till < out?.0 ?? .max { out = (till, .bedtime) }
            }
            return out
        }
    }

    /// Something a child may not do alone. `then` runs once a parent allowed it.
    struct Question: Identifiable { let id = UUID(); var entry: CatalogEntry; var lock: Lock; var then: () -> Void }

    private(set) var rules = Rules()
    private(set) var ages: [Int: AgeRating] = [:]
    var question: Question?
    /// Medium was set to Medium Mini, but its rules are gone: stays locked until a parent sets it up again.
    private(set) var isDamaged = false

    var isOn: Bool { rules.on }

    private static let flag = "junior"
    private static var file: URL { Paths.support.appending(path: "junior.json") }
    private static var agesFile: URL { Paths.artCache.appending(path: "ages.json") }

    init() {
        if let data = try? Data(contentsOf: Self.file), let r = try? JSONDecoder().decode(Rules.self, from: data) {
            rules = r
        } else if UserDefaults.standard.bool(forKey: Self.flag) {
            rules.on = true; rules.age = 0; isDamaged = true
            Paths.keepCopy(of: Self.file)
        }
        if let data = try? Data(contentsOf: Self.agesFile), let a = try? JSONDecoder().decode([Int: AgeRating].self, from: data) { ages = a }
    }

    func change(_ edit: (inout Rules) -> Void) {
        var r = rules
        edit(&r)
        let now = Date.now
        r.grants = r.grants.filter { $0.value.until > now }
        r.extra = r.extra.filter { $0.key >= PlayLog.day(now) }
        guard r != rules else { return }
        rules = r
        guard !isDamaged else { return }   // a child's wish must not write empty rules over the parents' own
        UserDefaults.standard.set(r.on, forKey: Self.flag)
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        try? JSONEncoder().encode(r).write(to: Self.file, options: .atomic)
    }

    // MARK: PIN

    /// Slow on purpose: a PIN has few combinations.
    nonisolated static func hash(_ pin: String, salt: Data) -> Data {
        var out = Data(count: 32)
        let n = out.count
        _ = out.withUnsafeMutableBytes { o in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pin, pin.utf8.count, s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 300_000, o.bindMemory(to: UInt8.self).baseAddress, n)
            }
        }
        return out
    }

    func setPIN(_ pin: String) async {
        let salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        let hash = await Task.detached { Self.hash(pin, salt: salt) }.value
        isDamaged = false
        change { $0.salt = salt; $0.hash = hash; $0.fails = 0; $0.waitUntil = .distantPast }
    }

    @ObservationIgnored private var checking = false
    /// After five wrong tries the wait grows with each one.
    func check(_ pin: String) async -> Bool {
        guard !checking, rules.waitUntil <= .now, !rules.hash.isEmpty else { return false }
        checking = true
        defer { checking = false }
        let (salt, hash) = (rules.salt, rules.hash)
        let right = await Task.detached { Self.hash(pin, salt: salt) == hash }.value
        change { r in
            r.fails = right ? 0 : r.fails + 1
            r.waitUntil = r.fails >= 5 ? .now.addingTimeInterval(min(30 * pow(2, Double(r.fails - 5)), 3600)) : .distantPast
        }
        return right
    }

    /// A forgotten PIN: whoever can unlock this Mac may set a new one.
    func confirmWithMac() async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: L("eine neue PIN für Medium Mini festlegen"))) ?? false
    }

    // MARK: Approvals

    func allow(_ e: CatalogEntry, _ span: Span) { change { $0.allow(e.playKey, e.name, span) } }

    func block(_ e: CatalogEntry) { change { $0.blocked[e.playKey] = e.name; $0.grants[e.playKey] = nil } }

    /// The wish for more time stands among the wishes for games.
    nonisolated static let timeKey = "time"
    func askForTime() {
        change { r in
            r.asks.removeAll { $0.key == Self.timeKey }
            r.asks.append(Ask(key: Self.timeKey, name: L("Mehr Spielzeit"), date: .now))
        }
    }

    func ask(for e: CatalogEntry) {
        change { r in
            r.asks.removeAll { $0.key == e.playKey }
            r.asks.append(Ask(key: e.playKey, name: e.name, appID: e.appID, date: .now))
        }
    }

    /// More time today. nil: no end today.
    func addTime(_ minutes: Int?) {
        told = []   // the new end is announced again
        let now = Date.now
        change { r in
            r.asks.removeAll { $0.key == Self.timeKey }
            guard let minutes else { r.freeUntil = Span.today.end(from: now).addingTimeInterval(4 * 3600); return }
            r.extra[PlayLog.day(now), default: 0] += minutes
            r.lateUntil = max(r.lateUntil, now).addingTimeInterval(Double(minutes) * 60)
        }
    }

    // MARK: Ages

    @ObservationIgnored private var wanted: Set<Int> = []
    @ObservationIgnored private var asking: Task<Void, Never>?

    /// Collects for a moment, then asks Steam for all of them at once.
    func need(_ ids: some Sequence<Int>) {
        let old = Date.now.addingTimeInterval(-30 * 86400)
        wanted.formUnion(ids.filter { ages[$0].map { $0.fetched < old || ($0.age != nil && $0.board == nil) } ?? true })
        guard !wanted.isEmpty, asking == nil else { return }
        asking = Task {
            try? await Task.sleep(for: .milliseconds(150))
            while !wanted.isEmpty {
                let part = Array(wanted.prefix(100))
                wanted.subtract(part)
                guard let found = await AgeRating.load(part) else { wanted = []; break }   // offline: asked again when needed
                ages.merge(found) { $1 }
            }
            asking = nil
            let all = ages
            Task.detached(priority: .utility) { [file = Self.agesFile] in
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(all).write(to: file, options: .atomic)
            }
        }
    }

    // MARK: Time

    @ObservationIgnored private var told: Set<Int> = []

    /// Once a minute while a game runs. Returns true when the game has to end now.
    func timePasses(played: Int) async -> Bool {
        guard isOn, let left = rules.left(played: played, now: .now) else { told = []; return false }
        if left.minutes > 15 { told = [] }
        for mark in [15, 5] where left.minutes <= mark && left.minutes > 0 && !told.contains(mark) {
            told.formUnion([15, 5].filter { left.minutes <= $0 })
            await Self.tell(left.minutes == 1 ? L("Noch 1 Minute") : L("Noch \(left.minutes) Minuten"), L("Speichere bald, dann ist für heute Schluss."))
            break
        }
        guard left.minutes == 0 else { return false }
        if !told.contains(0) {
            told.insert(0)
            await Self.tell(left.by == .bedtime ? L("Jetzt ist Schlafenszeit") : L("Die Spielzeit ist um"), rules.endsGames ? L("Das Spiel wird in einer Minute beendet. Speichere jetzt.") : L("Speichere und mach für heute Schluss."))
            return false   // one round to save
        }
        return rules.endsGames
    }

    /// Games whose permission ended while they ran, and were told so.
    @ObservationIgnored private var expired: Set<String> = []

    /// A game that is locked by now although it runs: its hour is over, or a parent locked it. Told once, ended a round later.
    func permissionPasses(_ e: CatalogEntry, lock: Lock?) async -> Bool {
        guard isOn, lock != nil else { expired.remove(e.playKey); return false }
        guard expired.insert(e.playKey).inserted else { return rules.endsGames }
        await Self.tell(lock == .blocked ? L("\(e.name) ist gesperrt") : L("Die Zeit für \(e.name) ist um"), rules.endsGames ? L("Das Spiel wird in einer Minute beendet. Speichere jetzt.") : L("Speichere und mach für heute Schluss."))
        return false
    }

    private static func tell(_ title: String, _ text: String) async { await Notices.send("junior", title, text) }
}

/// From which age a game is fit, as the official boards say it. Steam passes their rating on.
struct AgeRating: Codable, Hashable, Sendable {
    /// nil: nobody rated it.
    var age: Int?
    var reasons: [String] = []
    var fetched = Date.distantPast

    /// Who rated it: "USK", "ESRB", "PEGI" and so on. "default": worked out by Steam from the developer's answers.
    var board: String?
    /// Raised to 18 by Medium, because Steam reports content for adults.
    var isRaised: Bool?

    struct Reason: Hashable, Identifiable { var title: String; var text: String; var symbol: String; var id: String { title } }
    /// In a few words, for one line.
    var words: [String] { why.map(\.title) }

    /// Boards word their reasons in their own language and many ways; a few plain ones cover them.
    var why: [Reason] {
        let all = reasons.joined(separator: " ").lowercased()
        func has(_ parts: String...) -> Bool { parts.contains { all.contains($0) } }
        var out: [Reason] = []
        func add(_ title: String, _ text: String, _ symbol: String) { out.append(Reason(title: title, text: text, symbol: symbol)) }
        if has("drastisch", "explicit viol", "intense viol", "gore") { add(L("Drastische Gewalt"), L("Kämpfe und Verletzungen werden deutlich gezeigt."), "flame") }
        else if has("gewalt", "violence", "blood") { add(L("Gewalt"), L("Es wird gekämpft, oder Figuren werden verletzt."), "flame") }
        if has("horror", "ängstig", "dark atm", "fear") { add(L("Gruselig"), L("Manche Stellen können Angst machen."), "moon") }
        if has("sex", "nud") { add(L("Sexuelle Inhalte"), L("Es geht um Themen für Erwachsene."), "person.2") }
        if has("sprache", "schimpf", "language") { add(L("Schimpfwörter"), L("Figuren fluchen oder beleidigen sich."), "doc.text") }
        if has("alkohol", "drogen", "tabak", "alcohol", "drug", "tobacco") { add(L("Alkohol und Drogen"), L("Sie kommen im Spiel vor."), "cup.and.saucer") }
        if has("krieg") { add(L("Krieg"), L("Das Spiel zeigt Krieg oder spielt mitten darin."), "flag") }
        if has("belast", "burden", "stressful") { add(L("Belastende Themen"), L("Die Geschichte kann traurig machen oder schwer zu verstehen sein."), "heart") }
        if has("gambl", "glücks", "zufällige") { add(L("Glücksspiel"), L("Der Zufall entscheidet, was man für echtes oder gespieltes Geld bekommt."), "dice") }
        if has("kauf", "käufe", "purchas") { add(L("Käufe im Spiel"), L("Im Spiel lässt sich echtes Geld ausgeben."), "bag") }
        if has("chat", "users interact") { add(L("Chats mit Fremden"), L("Andere Spieler können dir schreiben oder mit dir reden."), "network") }
        if has("druck", "pressure") { add(L("Drängt zum Weiterspielen"), L("Das Spiel belohnt es, oft und lange zu spielen."), "clock") }
        return out
    }

    /// How the age came about.
    var how: String {
        if isRaised == true { return L("Steam meldet bei diesem Spiel Inhalte für Erwachsene. Medium zeigt deshalb immer 18, auch wenn eine Stelle es niedriger einstuft.") }
        guard age != nil else { return L("Steam kennt für dieses Spiel keine Altersangabe. Medium weiß also nicht, ab wann es passt, und fragt lieber zuerst deine Eltern.") }
        return switch board?.uppercased() {
        case "USK": L("Die Einstufung kommt von der USK. Sie stuft Spiele in Deutschland nach Alter ein.")
        case "PEGI": L("Die Einstufung kommt von PEGI. Danach richten sich viele Länder in Europa.")
        case "ESRB": L("Die Einstufung kommt vom ESRB. Danach richten sich die USA und Kanada.")
        case "DEFAULT", nil: L("Der Entwickler hat bei Steam Fragen zum Inhalt beantwortet, zum Beispiel zu Gewalt und Sprache. Daraus ergibt sich das Alter.")
        default: L("Die Einstufung kommt von \(board ?? "").")
        }
    }

    /// Steam's word for a rating → years. Numbers stand for themselves; the American letters are from the ESRB.
    static func years(_ s: String) -> Int? {
        switch s.lowercased() {
        case "ec": 3; case "e": 6; case "e10": 10; case "t": 13; case "m": 17; case "ao", "rp18": 18
        case "u", "g": 0; case "pg": 8
        default: s.firstMatch(of: /\d+/).flatMap { Int($0.output) }.flatMap { $0 <= 21 ? $0 : nil }
        }
    }

    static func parse(_ data: Data, now: Date = .now) -> [Int: AgeRating]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let r = root["response"] as? [String: Any] else { return nil }
        var out: [Int: AgeRating] = [:]
        for i in r["store_items"] as? [[String: Any]] ?? [] {
            guard let id = i["appid"] as? Int else { continue }
            let g = i["game_rating"] as? [String: Any]
            var a = AgeRating(age: (g?["rating"] as? String).flatMap(years), fetched: now)
            a.reasons = (g?["descriptors"] as? [String] ?? []).flatMap { $0.split(separator: ";") }
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            // Sexual content and gore keep a game for adults, whatever an old rating says.
            if !Set(i["content_descriptorids"] as? [Int] ?? []).isDisjoint(with: [3, 4]) { a.isRaised = a.age != 18; a.age = 18 }
            // The picture's folder names the board.
            if a.age != nil {
                let parts = (g?["image_url"] as? String)?.split(separator: "/") ?? []
                a.board = parts.count > 1 ? String(parts[parts.count - 2]) : "default"
            }
            out[id] = a
        }
        return out
    }

    /// The Mac's own country first, whatever prices are shown for; Germany rates nearly everything, so it fills the gaps.
    static func load(_ ids: [Int]) async -> [Int: AgeRating]? {
        guard var out = await ask(ids, country: PriceRegion.home) else { return nil }
        let open = ids.filter { out[$0]?.age == nil }
        if !open.isEmpty, PriceRegion.home != "DE", let more = await ask(open, country: "DE") {
            for (id, r) in more where r.age != nil { out[id] = r }
        }
        for id in ids where out[id] == nil { out[id] = AgeRating(fetched: .now) }
        return out
    }

    private static func ask(_ ids: [Int], country: String) async -> [Int: AgeRating]? {
        let list = ids.map { #"{"appid":\#($0)}"# }.joined(separator: ",")
        var c = URLComponents(string: "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/")!
        c.queryItems = [.init(name: "input_json", value: #"{"ids":[\#(list)],"context":{"language":"\#(Preferences.steamLanguage)","country_code":"\#(country)","steam_realm":1},"data_request":{"include_ratings":true,"include_basic_info":true}}"#)]
        guard let (data, resp) = try? await SteamWebAPI.session.data(from: c.url!), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }
}

extension CatalogEntry {
    /// One name for a game however it is listed.
    var playKey: String { appID.map { "steam/\($0)" } ?? gameID.map { "game/\($0)" } ?? id }
}

extension LibraryStore {
    func rating(_ e: CatalogEntry) -> AgeRating? { e.appID.flatMap { family.ages[$0] } }

    /// Why Medium Mini keeps this game closed; nil when it is open or Medium Mini is off.
    func lock(_ e: CatalogEntry) -> Family.Lock? {
        guard family.isOn else { return nil }
        if let l = family.rules.lock(key: e.playKey, rating: rating(e), now: .now) { return l }
        return nil
    }

    /// Also why it may not be played right now: the day's time is used up, or it is bedtime.
    func playLock(_ e: CatalogEntry) -> Family.Lock? {
        if let l = lock(e) { return l }
        guard family.isOn, let left = family.rules.left(played: playLog.minutes(on: .now), now: .now), left.minutes == 0 else { return nil }
        return left.by
    }

    /// Things only a parent may do while Medium Mini is on: `then` runs after the PIN.
    func asParent(_ e: CatalogEntry, then: @escaping () -> Void) {
        guard family.isOn else { then(); return }
        family.question = .init(entry: e, lock: .parents, then: then)
    }

    /// Asks the parents when Medium Mini says no; `then` runs after their yes.
    func isAllowed(_ e: CatalogEntry, toPlay: Bool = false, then: @escaping () -> Void) -> Bool {
        guard family.isOn else { return true }
        guard let lock = toPlay ? playLock(e) : lock(e) else { return true }
        family.question = .init(entry: e, lock: lock, then: then)
        return false
    }
}
