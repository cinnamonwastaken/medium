import Foundation

/// Finer answers than the genres: Steam's own tags, picked and grouped so that they read as questions.
struct TasteTag: Identifiable, Hashable, Sendable {
    /// Steam's number.
    var id: Int
    var title: String

    struct Group: Identifiable, Sendable {
        var id: String
        var title: String
        var tags: [TasteTag]
    }

    /// Made once: pages ask for single titles while they are drawn.
    static let groups: [Group] = [
            Group(id: "world", title: L("Welten"), tags: [
                .init(id: 1684, title: "Fantasy"), .init(id: 3942, title: "Sci-Fi"), .init(id: 1755, title: L("Weltraum")),
                .init(id: 4115, title: "Cyberpunk"), .init(id: 4172, title: L("Mittelalter")), .init(id: 3835, title: L("Postapokalypse")),
                .init(id: 3987, title: L("Geschichte")), .init(id: 1659, title: "Zombies"), .init(id: 1681, title: L("Piraten")),
                .init(id: 16094, title: L("Mythologie")), .init(id: 1777, title: "Steampunk"), .init(id: 1647, title: L("Wilder Westen")),
                .init(id: 9157, title: L("Unterwasser")), .init(id: 30358, title: L("Natur")), .init(id: 9626, title: L("Tiere")),
                .init(id: 10617, title: L("Samurai")), .init(id: 11634, title: L("Wikinger")), .init(id: 7432, title: "Lovecraft"),
            ]),
            Group(id: "play", title: L("Spielweise"), tags: [
                .init(id: 1695, title: L("Offene Welt")), .init(id: 1677, title: L("Rundenbasiert")), .init(id: 7332, title: L("Basisbau")),
                .init(id: 32322, title: L("Deckbau")), .init(id: 1628, title: "Metroidvania"), .init(id: 29482, title: "Soulslike"),
                .init(id: 1687, title: L("Schleichen")), .init(id: 255534, title: L("Automatisieren")), .init(id: 1662, title: L("Überleben")),
                .init(id: 1702, title: L("Herstellen")), .init(id: 3834, title: L("Erkunden")), .init(id: 4236, title: L("Beute sammeln")),
                .init(id: 1645, title: "Tower Defense"), .init(id: 1720, title: L("Verliese")), .init(id: 916648, title: L("Kreaturen sammeln")),
                .init(id: 5613, title: L("Ermitteln")), .init(id: 1743, title: L("Zweikampf")), .init(id: 4885, title: "Bullet Hell"),
                .init(id: 15564, title: L("Angeln")), .init(id: 3920, title: L("Kochen")), .init(id: 889937, title: L("Einrichten")),
                .init(id: 3968, title: L("Physik")), .init(id: 4821, title: "Mechs"), .init(id: 379975, title: "Clicker"),
            ]),
            Group(id: "look", title: L("Look"), tags: [
                .init(id: 3964, title: L("Pixelgrafik")), .init(id: 4085, title: "Anime"), .init(id: 6815, title: L("Handgezeichnet")),
                .init(id: 4175, title: L("Realistisch")), .init(id: 4004, title: "Retro"), .init(id: 4726, title: L("Niedlich")),
                .init(id: 4094, title: L("Schlicht")), .init(id: 1732, title: "Voxel"), .init(id: 4195, title: "Cartoon"),
                .init(id: 4342, title: L("Düster")), .init(id: 1710, title: L("Surreal")), .init(id: 5851, title: L("Isometrisch")),
            ]),
            Group(id: "feel", title: L("Gefühl"), tags: [
                .init(id: 4166, title: L("Atmosphärisch")), .init(id: 4136, title: L("Witzig")), .init(id: 5608, title: L("Berührend")),
                .init(id: 5716, title: L("Rätselhaft")), .init(id: 1734, title: L("Schnell")), .init(id: 4026, title: L("Knackig schwer")),
                .init(id: 6426, title: L("Eigene Entscheidungen")), .init(id: 1756, title: L("Tolle Musik")), .init(id: 4947, title: L("Romantisch")),
                .init(id: 5923, title: L("Schwarzer Humor")), .init(id: 1721, title: L("Psychologisch")), .init(id: 14720, title: L("Nostalgisch")),
            ]),
    ]

    private static let titles = Dictionary(groups.flatMap(\.tags).map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
    static func title(_ id: Int) -> String? { titles[id] }
}
