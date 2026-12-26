import Foundation
import Observation
import Security
import UIKit

nonisolated let german = Locale.preferredLanguages.first?.hasPrefix("de") == true
nonisolated func t(_ en: String, _ de: String) -> String { german ? de : en }
let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"

/// `min`: played minutes, `last`: seconds since 1970.
nonisolated struct Game: Identifiable, Equatable, Sendable { var id: String, app: Int?, name: String, min: Int, installed: Bool, favorite: Bool, locked: Bool, last: Double }
/// state: 0 playing, 1 online, 2 away, 3 offline.
nonisolated struct Friend: Identifiable, Equatable, Sendable { var id: String, name: String, state: Int, avatar: String?, game: String?, app: Int?, seen: Double }
nonisolated struct Trophy: Equatable, Sendable { var name: String, detail: String, icon: String?, share: Double, done: Bool, at: Double }
nonisolated struct Loading: Equatable, Sendable { var app: Int, name: String, title: String, part: Double, speed: Double, paused: Bool }
nonisolated struct Running: Equatable, Sendable { var id: String, app: Int?, name: String, paused: Bool, starting: Bool }

/// Medium names what is wrong; the app says it in its own language.
func words(_ s: String) -> String {
    switch s {
    case "signin": t("Sign in to Steam in Medium on the computer to see your friends.", "Melde dich in Medium am Computer bei Steam an, um deine Freunde zu sehen.")
    case "parents": t("Only a parent may do that.", "Das dürfen nur deine Eltern.")
    case "driver": t("Games on Windows need the ViGEmBus driver for this. Medium's settings show how.", "Spiele unter Windows brauchen dafür den Treiber ViGEmBus. Medium zeigt in den Einstellungen, wie.")
    case "confirm": t("Confirm it on the computer: the store asks there.", "Bestätige es am Computer: Der Store fragt dort nach.")
    default: s
    }
}

private extension [String: Any] {
    func text(_ k: String) -> String? { (self[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    func number(_ k: String) -> Double { (self[k] as? NSNumber)?.doubleValue ?? 0 }
    func flag(_ k: String) -> Bool { self[k] as? Bool ?? false }
    func app(_ k: String = "app") -> Int? { let n = Int(number(k)); return n > 0 ? n : nil }
    func list(_ k: String) -> [[String: Any]] { self[k] as? [[String: Any]] ?? [] }
}

/// What Medium on the computer told this device. The library stays here, so it shows at once at the next start.
@Observable final class Shelf {
    static let shared = Shelf()
    private(set) var games: [Game] = []
    private(set) var friends: [Friend] = []
    private(set) var friendsNote = ""
    private(set) var wishes: [Int] = []
    private(set) var trophies: [Int: [Trophy]] = [:]
    private(set) var loading: [Loading] = []
    private(set) var running: Running?
    var note: String?
    private static let file = URL.applicationSupportDirectory.appending(path: "library.json")

    func load() {
        if let d = try? Data(contentsOf: Self.file), let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { games = Self.games(m) }
        wishes = Keep.wishes
    }
    func clear() {
        games = []; friends = []; friendsNote = ""; wishes = []; trophies = [:]; loading = []; running = nil
        try? FileManager.default.removeItem(at: Self.file); Keep.wishes = []
    }
    /// Without the computer nobody knows what runs or loads there.
    func away() { if !loading.isEmpty { loading = [] }; if running != nil { running = nil } }

    /// Last played first, then by playing time, then by name.
    static func games(_ m: [String: Any]) -> [Game] {
        m.list("games").compactMap { g in
            guard let id = g.text("id"), let name = g.text("name") else { return nil }
            return Game(id: id, app: g.app(), name: name, min: Int(g.number("min")), installed: g.flag("inst"), favorite: g.flag("fav"), locked: g.flag("lock"), last: g.number("last"))
        }.sorted { a, b in
            a.last != b.last ? a.last > b.last : a.min != b.min ? a.min > b.min : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    func take(_ m: [String: Any]) {
        switch m["t"] as? String {
        case "library":
            let g = Self.games(m)
            if g != games { games = g }
            if let d = try? JSONSerialization.data(withJSONObject: m) {
                try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
                try? d.write(to: Self.file, options: .atomic)
            }
        case "wishes":
            let w = (m["apps"] as? [Int] ?? []).filter { $0 > 0 }
            if w != wishes { wishes = w; Keep.wishes = w }
        case "friends":
            let f = m.list("list").compactMap { f -> Friend? in
                guard let id = f.text("id"), let name = f.text("name") else { return nil }
                return Friend(id: id, name: name, state: Int((f["state"] as? NSNumber)?.doubleValue ?? 3), avatar: f.text("avatar"), game: f.text("game"), app: f.app(), seen: f.number("seen"))
            }.sorted { a, b in a.state != b.state ? a.state < b.state : a.seen != b.seen ? a.seen > b.seen : a.name.localizedStandardCompare(b.name) == .orderedAscending }
            if f != friends { friends = f }
            friendsNote = words(m.text("note") ?? "")
        case "achievements":
            guard let app = m.app() else { return }
            trophies[app] = m.list("list").map { a in
                Trophy(name: a.text("name") ?? "", detail: a.text("detail") ?? "", icon: a.text("icon"), share: a.number("share"), done: a.flag("done"), at: a.number("at"))
            }.sorted { a, b in a.done != b.done ? a.done : a.at != b.at ? a.at > b.at : a.share > b.share }
        case "state":
            let d = m.list("downloads").map { d in
                Loading(app: d.app() ?? 0, name: d.text("name") ?? "", title: d.text("title") ?? "", part: d["part"] == nil ? -1 : d.number("part"), speed: d.number("speed"), paused: d.flag("paused"))
            }
            let r = (m["running"] as? [String: Any]).flatMap { r in r.text("id").map { Running(id: $0, app: r.app(), name: r.text("name") ?? "", paused: r.flag("paused"), starting: r.flag("starting")) } }
            if d != loading { loading = d }
            if r != running { running = r }
        case "rumble": Link.shared.rumble?(Int(m.number("l")), Int(m.number("r")))
        case "note": note = words(m.text("text") ?? "")
        default: break
        }
    }
}

/// Small things that outlive the app. The key to Medium lies in the Keychain and never leaves this device.
enum Keep {
    private static var p: UserDefaults { .standard }
    static var me: String {
        if let s = p.string(forKey: "me") { return s }
        let s = UUID().uuidString; p.set(s, forKey: "me"); return s
    }
    static var deviceName: String { String(UIDevice.current.name.prefix(60)) }

    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.medium.companion", kSecAttrAccount: "home"]
    static func home(_ h: Host?) {
        guard let h, let d = try? JSONEncoder().encode(h) else { SecItemDelete(item as CFDictionary); return }
        if SecItemUpdate(item as CFDictionary, [kSecValueData: d] as CFDictionary) == errSecItemNotFound {
            SecItemAdd(item.merging([kSecValueData: d, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
        }
        p.set(true, forKey: "paired")
    }
    static func home() -> Host? {
        // The Keychain outlives the app: after a new install it starts anew.
        guard p.bool(forKey: "paired") else { home(nil); return nil }
        var o: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &o) == errSecSuccess, let d = o as? Data else { return nil }
        return try? JSONDecoder().decode(Host.self, from: d)
    }
    static var wishes: [Int] { get { p.array(forKey: "wishes") as? [Int] ?? [] } set { p.set(newValue, forKey: "wishes") } }
    static var tellSales: Bool { get { p.bool(forKey: "sales") } set { p.set(newValue, forKey: "sales") } }
    /// Discounts already told, as "app:percent".
    static var told: Set<String> { get { Set(p.stringArray(forKey: "told") ?? []) } set { p.set(Array(newValue), forKey: "told") } }
    static var buzz: Bool { get { p.object(forKey: "buzz") as? Bool ?? true } set { p.set(newValue, forKey: "buzz") } }
}
