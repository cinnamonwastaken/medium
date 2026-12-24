import SwiftUI

/// The user's answers from the welcome screen: what they like to play. Stays on this Mac (preferences).
struct Taste: Codable, Equatable {
    enum Genre: String, Codable, CaseIterable, Identifiable {
        case action, adventure, rpg, strategy, simulation, puzzle, platformer, shooter, horror, racing, sports, rhythm, roguelike, sandbox, story, cozy
        var id: String { rawValue }
    }
    enum Company: String, Codable, CaseIterable, Identifiable { case alone, friends, both; var id: String { rawValue } }
    enum Pace: String, Codable, CaseIterable, Identifiable { case short, long, any; var id: String { rawValue } }
    enum Mood: String, Codable, CaseIterable, Identifiable { case relaxed, story, challenge, any; var id: String { rawValue } }
    enum Input: String, Codable, CaseIterable, Identifiable { case trackpad, mouse, controller; var id: String { rawValue } }

    var genres: Set<Genre> = []
    var company: Company = .both
    var pace: Pace = .any
    var mood: Mood = .any
    var input: Input?
    /// What the user wants to be called; empty = no name.
    var name = ""
    /// Finer answers: Steam's tags (TasteTags.swift).
    var tags: Set<Int> = []
    /// Games liked in an earlier version of the welcome screen; still counted, no longer asked for.
    var liked: Set<Int> = []

    /// Suggestions the user sent away.
    var unwanted: Set<Int> = []

    var isEmpty: Bool { genres.isEmpty && tags.isEmpty && liked.isEmpty }
}

// MARK: - Texts

extension Taste.Genre {
    var title: String {
        switch self {
        case .action: L("Action")
        case .adventure: L("Abenteuer")
        case .rpg: L("Rollenspiele")
        case .strategy: L("Strategie")
        case .simulation: L("Simulationen")
        case .puzzle: L("Rätsel")
        case .platformer: L("Jump ’n’ Runs")
        case .shooter: L("Shooter")
        case .horror: L("Horror")
        case .racing: L("Rennspiele")
        case .sports: L("Sportspiele")
        case .rhythm: L("Musikspiele")
        case .roguelike: L("Roguelikes")
        case .sandbox: L("Bauen und Überleben")
        case .story: L("Geschichten")
        case .cozy: L("Gemütliches")
        }
    }

    var detail: String {
        switch self {
        case .action: L("Kämpfen, ausweichen, schnell sein")
        case .adventure: L("Erkunden und entdecken")
        case .rpg: L("Figuren entwickeln, Welten erleben")
        case .strategy: L("Planen, aufbauen, erobern")
        case .simulation: L("Städte, Züge, Bauernhöfe")
        case .puzzle: L("Knobeln in Ruhe")
        case .platformer: L("Laufen, springen, klettern")
        case .shooter: L("Zielen und treffen")
        case .horror: L("Gruseln und fürchten")
        case .racing: L("Gas geben")
        case .sports: L("Fußball, Tennis, Golf")
        case .rhythm: L("Im Takt bleiben")
        case .roguelike: L("Jeder Versuch ist anders")
        case .sandbox: L("Sammeln, bauen, durchhalten")
        case .story: L("Erzählungen, die hängen bleiben")
        case .cozy: L("Freundlich und ohne Eile")
        }
    }

    var symbol: String {
        switch self {
        case .action: "bolt"
        case .adventure: "map"
        case .rpg: "wand.and.stars"
        case .strategy: "flag"
        case .simulation: "gearshape.2"
        case .puzzle: "puzzlepiece"
        case .platformer: "figure.run"
        case .shooter: "scope"
        case .horror: "moon"
        case .racing: "steeringwheel"
        case .sports: "soccerball"
        case .rhythm: "music.note"
        case .roguelike: "dice"
        case .sandbox: "hammer"
        case .story: "book"
        case .cozy: "cup.and.saucer"
        }
    }

    /// Why a game is suggested. Whole sentences, so that every language can phrase them.
    var reason: String {
        switch self {
        case .action: L("Weil du Action magst")
        case .adventure: L("Weil du Abenteuer magst")
        case .rpg: L("Weil du Rollenspiele magst")
        case .strategy: L("Weil du Strategie magst")
        case .simulation: L("Weil du Simulationen magst")
        case .puzzle: L("Weil du gern rätselst")
        case .platformer: L("Weil du Jump ’n’ Runs magst")
        case .shooter: L("Weil du Shooter magst")
        case .horror: L("Weil du dich gern gruselst")
        case .racing: L("Weil du Rennspiele magst")
        case .sports: L("Weil du Sportspiele magst")
        case .rhythm: L("Weil du Musikspiele magst")
        case .roguelike: L("Weil du Roguelikes magst")
        case .sandbox: L("Weil du gern baust und erkundest")
        case .story: L("Weil du gute Geschichten magst")
        case .cozy: L("Weil du es gemütlich magst")
        }
    }
}

extension Taste.Company {
    var title: String {
        switch self { case .alone: L("Allein"); case .friends: L("Mit Freunden"); case .both: L("Mal so, mal so") }
    }
    var symbol: String {
        switch self { case .alone: "person"; case .friends: "person.2"; case .both: "arrow.left.arrow.right" }
    }
}

extension Taste.Pace {
    var title: String {
        switch self { case .short: L("Kurze Runden"); case .long: L("Lange Abende"); case .any: L("Ganz verschieden") }
    }
    var detail: String {
        switch self {
        case .short: L("Mal eben eine halbe Stunde")
        case .long: L("Spiele, in denen man versinkt")
        case .any: L("Je nach Tag")
        }
    }
    var symbol: String {
        switch self { case .short: "timer"; case .long: "hourglass"; case .any: "shuffle" }
    }
}

extension Taste.Mood {
    var title: String {
        switch self {
        case .relaxed: L("Entspannen")
        case .story: L("Eine gute Geschichte")
        case .challenge: L("Eine Herausforderung")
        case .any: L("Von allem etwas")
        }
    }
    var symbol: String {
        switch self { case .relaxed: "leaf"; case .story: "book"; case .challenge: "flame"; case .any: "shuffle" }
    }
}

extension Taste.Input {
    var title: String {
        switch self { case .trackpad: L("Trackpad"); case .mouse: L("Maus und Tastatur"); case .controller: L("Gamepad") }
    }
    var detail: String {
        switch self {
        case .trackpad: L("Medium schlägt eher ruhige Spiele vor")
        case .mouse: L("Passt zu fast allem")
        case .controller: L("Medium achtet auf Spiele mit Controller-Unterstützung")
        }
    }
    var symbol: String {
        switch self { case .trackpad: "hand.draw"; case .mouse: "computermouse"; case .controller: "gamecontroller" }
    }
}

// MARK: - Saving

extension Taste {
    static let defaultsKey = "taste"

    /// A field that is missing or that this version does not know falls back to its default; the rest stays.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        genres = Set(c.value(.genres, or: [String]()).compactMap(Genre.init))
        company = c.value(.company, or: company)
        pace = c.value(.pace, or: pace)
        mood = c.value(.mood, or: mood)
        input = c.value(.input, or: input)
        name = c.value(.name, or: name)
        liked = c.value(.liked, or: liked)
        tags = c.value(.tags, or: tags)
        unwanted = c.value(.unwanted, or: unwanted)
    }

    /// The saved answers, or none.
    static func load(from defaults: UserDefaults = .standard) -> Taste {
        defaults.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(Taste.self, from: $0) } ?? Taste()
    }

    func save(to defaults: UserDefaults = .standard) {
        guard self != Taste() else { return defaults.removeObject(forKey: Self.defaultsKey) }
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Self.defaultsKey) }
    }
}

// MARK: - Suggestions

extension LibraryStore {
    /// Works out `picks` from the answers, the playtimes and Steam's public lists (Services/Steam/SteamPicks.swift).
    /// Shows the last result at once and asks Steam at most once a day, or when the answers or the games
    /// changed. Cheap to call again.
    func refreshPicks() async { await SteamPicks.shared.refresh(self) }

    /// "Not interested": gone at once, and another game takes the place.
    func dislike(_ appID: Int) {
        Haptics.tick()
        taste.unwanted.insert(appID)
        withAnimation(.smooth(duration: 0.3)) {
            picks.removeAll { $0.appID == appID && !$0.owned }
            for i in pickRows.indices { pickRows[i].entries.removeAll { $0.appID == appID && !$0.owned } }
        }
        Task { await refreshPicks() }
    }
}
