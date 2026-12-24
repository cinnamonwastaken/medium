import Foundation

/// What a game is good for, guessed from the words players give it on Steam and from its name.
enum JuniorTopic: String, CaseIterable, Identifiable, Sendable {
    // Subjects first, then styles.
    case numbers, maths, physics, building, logic, programming, science, space, history, nature, language, creative, economy
    case jigsaw, finding, vehicles, calm, puzzles, together, adventure, racing
    var id: String { rawValue }

    static let subjects: [JuniorTopic] = [.numbers, .maths, .physics, .building, .logic, .programming, .science, .space, .history, .nature, .language, .creative, .economy]
    var isSubject: Bool { Self.subjects.contains(self) }

    /// The categories for an age, the most fitting first.
    static func list(for g: AgeGroup) -> [JuniorTopic] {
        switch g {
        case .small: [.jigsaw, .finding, .numbers, .nature, .creative, .vehicles, .together]
        case .early: [.numbers, .maths, .jigsaw, .language, .nature, .building, .creative, .finding, .together]
        case .middle: [.maths, .numbers, .puzzles, .building, .science, .language, .space, .creative, .adventure, .together]
        case .teen: [.maths, .logic, .physics, .programming, .building, .space, .history, .puzzles, .adventure, .together]
        case .young, .adult: [.logic, .physics, .programming, .economy, .history, .building, .space, .language, .adventure, .together]
        }
    }

    var title: String {
        switch self {
        case .numbers: L("Zahlen"); case .maths: L("Mathe"); case .jigsaw: L("Puzzeln"); case .finding: L("Suchen und Finden"); case .vehicles: L("Autos und Züge")
        case .physics: L("Physik"); case .building: L("Bauen und Planen"); case .logic: L("Logik"); case .programming: L("Programmieren")
        case .science: L("Forschen"); case .space: L("Weltraum"); case .history: L("Geschichte"); case .nature: L("Natur und Tiere")
        case .language: L("Sprache"); case .creative: L("Kunst und Musik"); case .economy: L("Wirtschaft")
        case .calm: L("Ruhig und gemütlich"); case .puzzles: L("Knobeln"); case .together: L("Zusammen spielen")
        case .adventure: L("Abenteuer"); case .racing: L("Rennen und Sport")
        }
    }

    var symbol: String {
        switch self {
        case .numbers: "list.bullet"; case .maths: "plus"; case .jigsaw: "puzzlepiece"; case .finding: "magnifyingglass"; case .vehicles: "steeringwheel"
        case .physics: "scope"; case .building: "hammer"; case .logic: "square.grid.2x2"; case .programming: "cpu"; case .science: "thermometer.high"
        case .space: "moon"; case .history: "book"; case .nature: "leaf"; case .language: "doc.text"; case .creative: "hand.draw"; case .economy: "storefront"
        case .calm: "cup.and.saucer"; case .puzzles: "puzzlepiece"; case .together: "person.2"; case .adventure: "map"; case .racing: "flag"
        }
    }

    /// Steam's numbers for the words.
    var tags: [Int] {
        switch self {
        case .numbers, .maths, .jigsaw: []   // Steam has no word for them: found by name
        case .finding: [1738]; case .vehicles: [1616, 10383]
        case .physics: [3968]; case .building: [1643, 4328, 7332, 255534]; case .logic: [6129, 4184]; case .programming: [5432, 5502, 13906]
        case .science: [5794, 1036]; case .space: [1755]; case .history: [3987]; case .nature: [30358, 9626, 87918]
        case .language: [21635, 71389, 24003, 1674, 10437]; case .creative: [84, 8122, 1621, 1752]; case .economy: [4695, 12472]
        case .calm: [1654, 97376]; case .puzzles: [1664]; case .together: [3841, 1685, 7368]; case .adventure: [21, 3834]; case .racing: [699, 701, 1644]
        }
    }

    /// Beginnings of words in a game's name.
    private var words: [String] {
        switch self {
        case .numbers: ["number", "zahl", "sudoku", "2048", "count", "nonogram", "picross", "kakuro"]
        case .maths: ["math", "algebra", "arithmet", "geometr", "calculat", "rechnen"]
        case .jigsaw: ["jigsaw", "puzzling places"]
        default: []
        }
    }
    func fits(name: String) -> Bool {
        let n = " " + name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
        return words.contains { n.contains(" " + $0) }
    }

    /// What to ask Steam for when looking for new games: a word in the name or a tag, and always one that says it is for children.
    var searches: [(term: String?, tag: Int)] {
        switch self {
        case .numbers: [("sudoku", 5350), ("number", 1036)]
        case .maths: [("math", 1036)]
        case .jigsaw: [("jigsaw", 5350)]
        case .science: [(nil, 1036)]
        default: [(nil, tags[0])]
        }
    }

    /// Topics in a game's name, then among its ten most given words, the strongest first.
    static func of(_ f: GameFacts) -> [JuniorTopic] {
        let place = Dictionary(f.tags.prefix(10).enumerated().map { ($1.id, $0) }, uniquingKeysWith: min)
        return allCases.compactMap { t in (t.fits(name: f.name) ? -1 : t.tags.compactMap { place[$0] }.min()).map { (t, $0) } }.sorted { $0.1 < $1.1 }.map(\.0)
    }
}

extension LibraryStore {
    func topics(_ appID: Int?) -> [JuniorTopic] {
        guard let id = appID, let f = ownFacts[id] ?? shop.items[id]?.facts else { return [] }
        return JuniorTopic.of(f)
    }

    /// The categories on the start page: those of the child's age that have something in them.
    var juniorTopics: [JuniorTopic] { JuniorTopic.list(for: AgeGroup(family.rules.age)).filter { juniorGames[$0]?.isEmpty == false } }

    /// Medium Mini's own order for the start page: what a game teaches, how it plays, then what needs a parent.
    /// Worked out when something changed, not on every look.
    func refreshJunior() {
        guard family.isOn else { if !juniorShelves.isEmpty { juniorShelves = []; juniorGames = [:]; juniorTopic = nil }; return }
        var seen: Set<String> = []
        let all = (games.map { entry($0) } + steamEntries).filter { seen.insert($0.playKey).inserted }
        family.need(all.compactMap(\.appID))
        var open: [(CatalogEntry, [JuniorTopic])] = [], locked: [CatalogEntry] = []
        for e in all { if lock(e) == nil { open.append((e, topics(e.appID))) } else { locked.append(e) } }
        var list: [HomeShelf] = [], byTopic: [JuniorTopic: [CatalogEntry]] = [:]
        for t in JuniorTopic.list(for: AgeGroup(family.rules.age)) {
            // A game stands in its two strongest rows at most, so rows differ.
            let fit = open.filter { $0.1.prefix(2).contains(t) }.sorted { ($0.1.first == t ? 0 : 1) < ($1.1.first == t ? 0 : 1) }.map(\.0)
            byTopic[t] = fit
            if fit.count >= 2 { list.append(HomeShelf(id: .junior(t.rawValue), title: t.title, entries: Array(fit.prefix(HomeLayout.covers)))) }
        }
        let told = Set(list.flatMap { $0.entries.map(\.playKey) }), rest = open.map(\.0).filter { !told.contains($0.playKey) }
        if !rest.isEmpty { list.append(HomeShelf(id: .junior("more"), title: list.isEmpty ? L("Deine Spiele") : L("Mehr Spiele"), entries: Array(rest.prefix(HomeLayout.covers)))) }
        for (t, found) in juniorFinds {
            let fit = found.filter { lock($0) == nil && !seen.contains($0.playKey) }
            byTopic[t, default: []] += fit
            if fit.count >= 4 { list.append(HomeShelf(id: .junior("find " + t.rawValue), title: L("Entdecken: \(t.title)"), entries: Array(fit.prefix(HomeLayout.covers)))) }
        }
        if !locked.isEmpty { list.append(HomeShelf(id: .junior("locked"), title: L("Erst die Eltern fragen"), entries: Array(locked.prefix(HomeLayout.covers)), place: .allGames)) }
        juniorShelves = list
        juniorGames = byTopic.mapValues { Array($0.prefix(HomeLayout.covers)) }
        if let t = juniorTopic, juniorGames[t]?.isEmpty != false { juniorTopic = nil }
    }

    /// Facts of the own games and suitable games to discover, once per launch and age.
    func loadJunior() async {
        guard family.isOn else { return }
        refreshJunior()
        _ = await pickFacts()
        refreshJunior()
        let group = AgeGroup(family.rules.age)
        guard juniorFindsFor != group else { return }
        juniorFindsFor = group; juniorFinds = []
        for t in JuniorTopic.list(for: group) {
            var items: [ShopItem] = []
            for s in t.searches {
                if let term = s.term { items += await SteamShop.search(term, tag: s.tag).filter { t.fits(name: $0.name) } }
                // 5350: players call it fit for the whole family.
                else { items += await SteamShop.games(tags: s.tag == 5350 ? [5350] : [s.tag, 5350]) ?? [] }
            }
            guard juniorFindsFor == group, family.isOn else { return }   // the age changed meanwhile
            var once: Set<Int> = []
            items = items.filter { once.insert($0.appID).inserted }
            guard !items.isEmpty else { continue }
            for i in items { shop.items[i.appID] = shop.items[i.appID] ?? i }
            family.need(items.map(\.appID))
            juniorFinds.append((t, items.filter(\.isShown).map { $0.shopEntry(self) }))
            refreshJunior()
        }
    }
}
