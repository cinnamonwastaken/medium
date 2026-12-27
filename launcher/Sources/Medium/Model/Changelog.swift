import Foundation

/// What is new, from changelog.json: the one list both editions, the updates and GitHub use. The build stops when the
/// version being built is not in it, so it cannot fall behind.
struct Changelog: Decodable, Sendable {
    struct Item: Decodable, Sendable, Hashable {
        var icon: String
        private var en: [String], de: [String]
        fileprivate var only: String?
        /// Somebody's report led to it.
        private var reported: Bool?
        var isThanks: Bool { reported == true }
        private var words: [String] { Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true ? de : en }
        var title: String { words.first ?? "" }
        var text: String { words.last ?? "" }
    }
    struct Version: Decodable, Sendable, Identifiable {
        var version: String, date: String
        var items: [Item]
        var id: String { version }
    }
    private(set) var versions: [Version]

    static func read(_ data: Data) -> Changelog? {
        guard var c = try? JSONDecoder().decode(Changelog.self, from: data) else { return nil }
        for i in c.versions.indices { c.versions[i].items.removeAll { $0.only != nil && $0.only != "mac" } }
        c.versions.removeAll { $0.items.isEmpty }
        return c
    }
    static let shared = Bundle.main.url(forResource: "changelog", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap(read) ?? Changelog(versions: [])

    /// What came after the version somebody last read about. Unknown: only the newest. nil: nothing to tell.
    func since(_ seen: String?) -> [Version]? {
        guard let newest = versions.first else { return nil }
        guard let seen else { return [newest] }
        let new = versions.prefix { UpdateSource.isNewer($0.version, than: seen) }
        return new.isEmpty ? nil : Array(new)
    }

    private static let key = "newsSeen"
    static var fresh: [Version]? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MEDIUM_PAGE"] != nil { return nil }
        #endif
        return shared.since(UserDefaults.standard.string(forKey: key))
    }
    static func read() { if let v = shared.versions.first?.version { UserDefaults.standard.set(v, forKey: key) } }
}
