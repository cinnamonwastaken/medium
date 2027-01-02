import Foundation

/// Which games belong together, and in which order. The same rules in every edition.
enum Series {
    /// Words too common to name a series by themselves.
    private static let common: Set<String> = ["the", "dark", "world", "super", "war", "star", "city", "dead", "last", "space", "life", "game", "little", "simulator"]
    private static let romans: Set<String> = ["ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii", "xiii", "xiv", "xv", "xvi", "xvii", "xviii", "xix", "xx"]

    private static func unmarked(_ s: String) -> String { s.filter { !"™®©".contains($0) }.trimmingCharacters(in: .whitespaces) }

    /// "The Witcher Franchise" and "the witcher" are one.
    static func franchise(_ name: String?) -> String? {
        guard let name else { return nil }
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !["franchise", "series", "collection"].contains($0) }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// The part of a name that a series shares, as written; nil when it is too little to go by.
    static func stem(_ name: String) -> String? {
        var s = unmarked(name)
        for cut in [":", " - ", " – "] { if let r = s.range(of: cut) { s = String(s[..<r.lowerBound]) } }
        var before = ""
        while s != before {
            before = s
            s = PickEngine.shortName(s)
            var words = s.split(separator: " ").map(String.init)
            if let last = words.last, last.allSatisfy(\.isNumber) || romans.contains(last.lowercased()) { words.removeLast() }
            s = words.joined(separator: " ")
        }
        guard s.filter({ $0.isLetter || $0.isNumber }).count >= 4, !common.contains(s.lowercased()) else { return nil }
        return s
    }

    static func belongs(_ f: GameFacts, to base: GameFacts) -> Bool {
        if f.appID == base.appID { return true }
        if let a = franchise(base.franchise), a == franchise(f.franchise) { return true }
        guard let stem = stem(base.name)?.lowercased() else { return false }
        let name = unmarked(f.name).lowercased()
        guard self.stem(f.name)?.lowercased() == stem || name == stem || name.hasPrefix(stem + " ") || name.hasPrefix(stem + ":") else { return false }
        return !Set(base.makers ?? []).isDisjoint(with: f.makers ?? [])
    }

    /// `items`: what a search found. Games only, released ones by their first release, announced ones at the end. Of two
    /// editions of one game the one that is owned stays, else the newest.
    static func members(of base: ShopItem, in items: [ShopItem], owned: Set<Int>) -> [ShopItem] {
        var seen: Set<Int> = [], games: [String: ShopItem] = [:]
        for i in [base] + items where seen.insert(i.appID).inserted {
            guard i.appID == base.appID || ((i.facts.type ?? 0) == 0 && i.facts.isGame && !i.facts.isAdultOnly && belongs(i.facts, to: base.facts)) else { continue }
            let key = PickEngine.matchName(i.name).isEmpty ? String(i.appID) : PickEngine.matchName(i.name)
            if let old = games[key], !prefers(i, over: old, owned: owned, current: base.appID) { continue }
            games[key] = i
        }
        func rank(_ i: ShopItem) -> (Int, Date, Int) { (i.comingSoon ? 1 : 0, first(i) ?? .distantFuture, i.appID) }
        return games.values.sorted { rank($0) < rank($1) }
    }
    static func first(_ i: ShopItem) -> Date? { i.facts.firstReleased ?? i.released }
    private static func prefers(_ a: ShopItem, over b: ShopItem, owned: Set<Int>, current: Int) -> Bool {
        if (a.appID == current) != (b.appID == current) { return a.appID == current }
        if owned.contains(a.appID) != owned.contains(b.appID) { return owned.contains(a.appID) }
        return (a.released ?? .distantPast) > (b.released ?? .distantPast)
    }

    /// The first game after the last played one that is not played.
    static func next(_ list: [Int], played: Set<Int>) -> Int? {
        guard let last = list.lastIndex(where: played.contains) else { return nil }
        return list[(last + 1)...].first { !played.contains($0) }
    }
}
