import Foundation

/// How well a name fits what was typed; the smallest is the best.
enum SearchRank: Int, Comparable {
    case exact, prefix, wordPrefix, initials, contains, fuzzy
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// A name made ready for searching. What the user types is read the same way, so both sides agree on
/// case, accents, punctuation and numbers.
struct SearchName: Sendable {
    struct Word: Sendable {
        var text: String
        /// "ii" and "2" are both "2".
        var number: String?
        var letters: [Unicode.Scalar]

        init(_ text: String) {
            self.text = text
            number = text.allSatisfy(\.isNumber) ? text : SearchName.roman[text]
            letters = Array(text.unicodeScalars)
        }

        func same(_ o: Word) -> Bool { text == o.text || (number != nil && number == o.number) }
        func starts(_ o: Word) -> Bool { same(o) || o.text.hasPrefix(text) }
    }

    struct Spelling: Sendable {
        var words: [Word]
        /// All words without spaces: as written, and with numbers as digits.
        var joined: String
        var counted: String
        var initials: [String] = []
    }

    /// Two for names with ä, ö, ü or &: people type "Gotter" as well as "Goetter", and "and" or nothing.
    private(set) var spellings: [Spelling]

    init(_ name: String) {
        spellings = [Self.spelling(name)]
        let plain = name.precomposedStringWithCanonicalMapping.lowercased()
        let long = [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("&", " and ")].reduce(plain) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        if long != plain { spellings.append(Self.spelling(long)) }
    }

    var isEmpty: Bool { spellings[0].words.isEmpty }

    /// Both texts would find the same.
    func same(_ o: SearchName) -> Bool { spellings[0].words.map(\.text) == o.spellings[0].words.map(\.text) }

    /// How well `name` fits this text, nil when it does not.
    func rank(in name: SearchName) -> SearchRank? {
        guard !isEmpty else { return nil }
        var best: SearchRank?
        for q in spellings {
            for n in name.spellings {
                if let r = Self.rank(q, n), best.map({ r < $0 }) ?? true { best = r }
            }
        }
        return best
    }

    // MARK: Reading names

    fileprivate static let roman: [String: String] = Dictionary(uniqueKeysWithValues:
        ["i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii", "xiii", "xiv", "xv", "xvi", "xvii", "xviii", "xix", "xx"]
            .enumerated().map { ($1, String($0 + 1)) })
    private static let small: Set<String> = ["of", "the", "and", "a", "der", "die", "das", "und"]
    private static let apostrophes: Set<Character> = ["'", "’", "‘", "`", "´"]

    static func fold(_ s: String) -> String {
        var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // Letters of their own to Unicode, not accented ones.
        for (from, to) in [("ß", "ss"), ("ø", "o"), ("æ", "ae"), ("œ", "oe"), ("ł", "l"), ("đ", "d"), ("ı", "i")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        return t
    }

    private static func spelling(_ s: String) -> Spelling {
        var texts: [String] = []
        for chunk in fold(s).split(whereSeparator: \.isWhitespace) {
            let parts = chunk.filter { !apostrophes.contains($0) }.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            // "S.T.A.L.K.E.R." is one word.
            if parts.count > 1, chunk.contains("."), parts.allSatisfy({ $0.count == 1 }) { texts.append(parts.joined()) } else { texts += parts }
        }
        let words = texts.map(Word.init)
        var out = Spelling(words: words, joined: texts.joined(), counted: words.map { $0.number ?? $0.text }.joined())
        func initials(_ w: [Word]) {
            guard w.count > 1 else { return }
            for i in [w.map { $0.number == nil ? String($0.text.prefix(1)) : $0.text }.joined(),
                      w.map { $0.number ?? String($0.text.prefix(1)) }.joined()] where !out.initials.contains(i) { out.initials.append(i) }
        }
        initials(words)
        initials(words.filter { !small.contains($0.text) })
        return out
    }

    // MARK: Comparing

    private static func rank(_ q: Spelling, _ n: Spelling) -> SearchRank? {
        guard let last = q.words.last else { return nil }
        if q.joined == n.joined || q.counted == n.counted { return .exact }

        // The first words in order, the last one perhaps unfinished …
        if q.words.count <= n.words.count, zip(q.words.dropLast(), n.words).allSatisfy({ $0.same($1) }),
           last.starts(n.words[q.words.count - 1]) { return .prefix }
        // … or written together: "left4dead".
        var joined = "", counted = ""
        for w in n.words {
            joined += w.text; counted += w.number ?? w.text
            if joined == q.joined || counted == q.counted { return .prefix }
        }

        if everyWordStarts(q.words, n.words) { return .wordPrefix }
        if startsInitials(q.joined, n) || startsInitials(q.counted, n) { return .initials }

        var worst = SearchRank.wordPrefix
        for w in q.words {
            guard let r = rank(w, n) else {
                return q.joined.count > 2 && n.joined.contains(q.joined) ? .contains : nil
            }
            worst = max(worst, r)
        }
        return worst
    }

    /// Every typed word begins another word of the name, in any order. Longest first, so that a short
    /// one does not take the only word that fits a longer one.
    private static func everyWordStarts(_ typed: [Word], _ name: [Word]) -> Bool {
        var free = name
        for w in typed.sorted(by: { $0.text.count > $1.text.count }) {
            guard let i = free.firstIndex(where: w.same) ?? free.firstIndex(where: w.starts) else { return false }
            free.remove(at: i)
        }
        return true
    }

    private static func startsInitials(_ s: String, _ n: Spelling) -> Bool {
        s.count > 1 && n.initials.contains { $0.hasPrefix(s) || (s.count > 2 && $0.contains(s)) }
    }

    /// One typed word against a whole name.
    private static func rank(_ w: Word, _ n: Spelling) -> SearchRank? {
        if n.words.contains(where: w.starts) { return .wordPrefix }
        if startsInitials(w.text, n) { return .initials }
        // A single Latin letter is in nearly every name; a single Chinese one is a word.
        if w.text.count > 1 || w.text.utf8.count > 1, n.words.contains(where: { $0.text.contains(w.text) }) { return .contains }
        guard w.letters.count > 4, !w.text.contains(where: \.isNumber) else { return nil }
        let allowed = w.letters.count > 7 ? 2 : 1
        if n.words.contains(where: { typos(w.letters, $0.letters, allowed) }) { return .fuzzy }
        return typos(w.letters, Array(n.joined.unicodeScalars), allowed) ? .fuzzy : nil
    }

    /// `typed` is `name`, or its beginning, but for a few wrong, missing, extra or swapped letters.
    static func typos(_ typed: [Unicode.Scalar], _ name: [Unicode.Scalar], _ allowed: Int) -> Bool {
        guard name.count >= typed.count - allowed else { return false }
        let n = name.prefix(typed.count + allowed)   // letters further on cannot matter
        var before: [Int] = [], row = Array(0...n.count)
        for i in 1...typed.count {
            var next = [i]
            for j in stride(from: 1, through: n.count, by: 1) {
                var d = min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (typed[i - 1] == n[j - 1] ? 0 : 1))
                if i > 1, j > 1, typed[i - 1] == n[j - 2], typed[i - 2] == n[j - 1] { d = min(d, before[j - 2] + 1) }
                next.append(d)
            }
            if next.allSatisfy({ $0 > allowed }) { return false }
            before = row; row = next
        }
        return row.contains { $0 <= allowed }
    }
}

/// A list with its names made ready once; searching it is cheap enough for every key.
struct SearchIndex<Item: Sendable>: Sendable {
    struct Entry: Sendable {
        var item: Item
        var title: String
        /// Other words it is found by. They count less than the title.
        var also: [String] = []
        var installed = false
        var lastPlayed: Date?
    }

    private struct Ready: Sendable { var entry: Entry; var name: SearchName; var also: [SearchName] }
    private var list: [Ready] = []

    init(_ entries: [Entry] = []) {
        list = entries.map { Ready(entry: $0, name: SearchName($0.title), also: $0.also.map(SearchName.init)) }
    }

    /// Best first. Gives up with an empty list when its task is cancelled.
    func find(_ typed: SearchName, limit: Int = .max) -> [Item] {
        var hits: [(rank: SearchRank, entry: Entry)] = []
        for r in list {
            if Task.isCancelled { return [] }
            if let rank = typed.rank(in: r.name) { hits.append((rank, r.entry)) }
            else if r.also.contains(where: { typed.rank(in: $0).map { $0 <= .wordPrefix } == true }) { hits.append((.wordPrefix, r.entry)) }
        }
        // Guesses at typing mistakes only help while nothing really fits.
        if hits.contains(where: { $0.rank <= .wordPrefix }) { hits.removeAll { $0.rank == .fuzzy } }
        hits.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.entry.installed != b.entry.installed { return a.entry.installed }
            let (x, y) = (a.entry.lastPlayed ?? .distantPast, b.entry.lastPlayed ?? .distantPast)
            return x == y ? a.entry.title.localizedStandardCompare(b.entry.title) == .orderedAscending : x > y
        }
        return hits.prefix(limit).map(\.entry.item)
    }
}

/// The last searches, newest first.
enum SearchHistory {
    static let limit = 6

    static func adding(_ text: String, to list: [String]) -> [String] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), name = SearchName(text)
        guard text.count > 1, !name.isEmpty else { return list }
        return Array(([text] + list.filter { !SearchName($0).same(name) }).prefix(limit))
    }
}
