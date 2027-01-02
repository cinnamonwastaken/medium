import Foundation

/// The kinds of rows below the covers on the start page, in the order the user wants them.
enum HomeSection: String, CaseIterable, Identifiable, Codable, Sendable {
    case playing, secondChance, picks, favorites, later, almost, collections, library, morePicks, mostPlayed, steam
    var id: Self { self }

    var title: String {
        switch self {
        case .playing: L("Spiele ich gerade")
        case .secondChance: L("Zweite Chance")
        case .later: L("Für später")
        case .almost: L("Fast geschafft")
        case .picks: L("Für dich")
        case .favorites: L("Favoriten")
        case .collections: L("Sammlungen")
        case .library: L("Mediathek")
        case .morePicks: L("Mehr Vorschläge")
        case .mostPlayed: L("Meistgespielt auf Steam")
        case .steam: "Steam"
        }
    }
}

/// Order and what is left out. Saved as one line, e.g. "picks library -steam".
struct HomeOrder: Equatable {
    struct Entry: Equatable, Identifiable { var section: HomeSection; var shown = true; var id: HomeSection { section } }
    var entries = HomeSection.allCases.map { Entry(section: $0) }

    init() {}
    /// Rows this version does not know are dropped, new ones go to the end. Those that came with "Playing" go where
    /// they stand by default, beside a row the saved line has.
    init(_ text: String) {
        var list: [Entry] = []
        for word in text.split(separator: " ") {
            let hidden = word.hasPrefix("-")
            guard let s = HomeSection(rawValue: String(hidden ? word.dropFirst() : word)), !list.contains(where: { $0.section == s }) else { continue }
            list.append(Entry(section: s, shown: !hidden))
        }
        func missing(_ s: HomeSection) -> Bool { !list.contains { $0.section == s } }
        if let i = list.firstIndex(where: { $0.section == .picks }) {
            list.insert(contentsOf: [HomeSection.playing, .secondChance].filter(missing).map { Entry(section: $0) }, at: i)
        }
        if let i = list.firstIndex(where: { $0.section == .favorites }) {
            list.insert(contentsOf: [HomeSection.later, .almost].filter(missing).map { Entry(section: $0) }, at: i + 1)
        }
        entries = list + HomeSection.allCases.filter(missing).map { Entry(section: $0) }
    }

    var text: String { entries.map { ($0.shown ? "" : "-") + $0.section.rawValue }.joined(separator: " ") }
    var shown: [HomeSection] { entries.filter(\.shown).map(\.section) }

    static var saved: HomeOrder { HomeOrder(UserDefaults.standard.string(forKey: key) ?? "") }
    func save() { UserDefaults.standard.set(text, forKey: Self.key) }
    private static let key = "homeOrder"
}
