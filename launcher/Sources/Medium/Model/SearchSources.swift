import Foundation

/// One of the user's games, as the search shows it.
struct SearchGame: Identifiable, Hashable, Sendable {
    var entry: CatalogEntry
    var lastPlayed: Date?
    var id: String { entry.id }

    /// "Steam · Installiert". A game the user added from a file belongs to no store.
    var detail: String {
        let from = entry.appID == nil ? L("Eigenes Spiel") : "Steam"
        let state = entry.installed ? lastPlayed.map(playedText) ?? L("Installiert") : L("Nicht installiert")
        return "\(from) · \(state)"
    }
}

/// A page or an action of Medium itself.
struct SearchPlace: Identifiable, Hashable, Sendable {
    enum Target: Hashable, Sendable { case page(Place), settings(SettingsPage?), setting(SettingEntry), bigPicture, addGame }
    var target: Target
    var title: String
    var detail: String
    var symbol: String
    /// Other words for it, in both languages.
    var also: [String] = []
    /// With the title: the stores to connect all lead to one page.
    var id: String { "\(target) \(title)" }
}

extension LibraryStore {
    /// Everything the user has, with the day it was last played (Medium's own or Steam's).
    var searchGames: [SearchGame] {
        let steam = Dictionary(steamOwned.compactMap { a in a.lastPlayed.map { (a.appID, $0) } }, uniquingKeysWith: max)
        let own = Dictionary(games.compactMap { g in g.lastPlayed.map { (g.id, $0) } }, uniquingKeysWith: max)
        return allEntries.map { e in
            SearchGame(entry: e, lastPlayed: [e.gameID.flatMap { own[$0] }, e.appID.flatMap { steam[$0] }].compactMap { $0 }.max())
        }
    }

    var searchPlaces: [SearchPlace] {
        var out = [
            SearchPlace(target: .page(.home), title: L("Übersicht"), detail: L("Zur ersten Seite"), symbol: "house", also: ["Home", "Start"]),
            SearchPlace(target: .page(.allGames), title: L("Mediathek"), detail: L("Alle deine Spiele"), symbol: "square.grid.2x2",
                        also: ["Bibliothek", "Library", "Alle Spiele", "All games"]),
            SearchPlace(target: .page(.steam), title: "Steam", detail: L("Deine Spiele von Steam"), symbol: "cloud"),
            SearchPlace(target: .page(.downloads), title: L("Downloads"), detail: L("Was gerade geladen wird"), symbol: "arrow.down.circle",
                        also: ["Laden", "Updates", "Installieren", "Install"]),
            SearchPlace(target: .bigPicture, title: "Big Picture", detail: L("Deine Spiele auf dem ganzen Bildschirm"), symbol: "gamecontroller",
                        also: ["Vollbild", "Full screen", "Fernseher", "TV"]),
            SearchPlace(target: .addGame, title: L("Spiel hinzufügen"), detail: L("Eine .exe von deinem Mac"), symbol: "plus",
                        also: ["Neues Spiel", "New game", "exe", "Add"]),
            SearchPlace(target: .settings(nil), title: L("Einstellungen"), detail: L("Alle Einstellungen auf einen Blick"), symbol: "gearshape",
                        also: ["Settings", "Preferences", "Optionen"]),
        ]
        for c in collections {
            out.append(SearchPlace(target: .page(.collection(c.id)), title: c.name, detail: L("Sammlung"), symbol: c.symbol, also: ["Sammlungen", "Collections"]))
        }
        for p in SettingsPage.allCases where p.topic == p || p != .windows {
            out.append(SearchPlace(target: .settings(p), title: p.title, detail: L("Einstellungen"), symbol: "gearshape", also: Self.settingsWords[p.rawValue] ?? []))
        }
        // Every single setting, too. A page's own name leads to the page.
        for s in SettingsSearch.all(self) where s.row != nil {
            out.append(SearchPlace(target: .setting(s), title: s.title, detail: "\(L("Einstellungen")) · \(s.place)", symbol: "gearshape", also: s.also))
        }
        return out
    }

    static let settingsWords: [String: [String]] = [
        "performance": ["Pause", "Break", "Erinnerung", "Reminder", "FPS", "Bildrate", "Frame rate", "MetalFX", "Retina", "HUD", "Akku", "Battery", "Energie", "Grafik", "Graphics"],
        "controllers": ["Gamepad", "Joystick", "Tasten", "Buttons"],
        "steam": ["Anmelden", "Abmelden", "Sign in", "Sign out", "Konto", "Account", "API Key"],
        "stores": ["Shops"],
        "look": ["Hüllen", "Cases", "Disc", "Vinyl", "Farbe", "Color", "Hintergrund", "Background", "Startseite", "Home", "Themes", "Ton", "Sound", "Haptik", "Haptics"],
        "taste": ["Vorschläge", "Suggestions", "Genres", "Name"],
        "bottles": ["Windows", "Wine", "Prefix"],
        "runtime": ["Rosetta", "Wine", "DXMT", "VM"],
        "storage": ["Festplatte", "Disk", "Cache", "Platz", "Space"],
        "stats": ["Spielzeit", "Playtime"],
        "help": ["Hilfe", "Help", "Kaufen", "Buying", "Erstattung", "Refund", "PayPal", "Checkout", "FAQ"],
        "general": ["Sprache", "Language", "Deutsch", "English", "Willkommen", "Welcome"],
        "check": ["macOS", "Chip", "Probleme", "Problems"],
        "trackpad": ["Gesten", "Gestures", "Maus", "Mouse"],
    ]
}

/// Steam's public shop search: only the typed text goes out, with language and country for the names.
enum SteamStoreSearch {
    struct Hit: Identifiable, Hashable, Sendable {
        var entry: CatalogEntry
        /// The small picture that came with the answer, so the list needs no further lookups.
        var thumbnail: URL?
        var id: String { entry.id }
    }

    /// No cookies, and nothing typed is kept on disk.
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        return URLSession(configuration: c)
    }()

    static func url(_ text: String, language: String = Preferences.steamLanguage, region: String? = PriceRegion.country) -> URL? {
        var c = URLComponents(string: "https://store.steampowered.com/api/storesearch/")
        // Regions like "150" (Europe) are no countries.
        let country = region.flatMap { $0.count == 2 ? $0 : nil } ?? "US"
        c?.queryItems = [.init(name: "term", value: text), .init(name: "l", value: language), .init(name: "cc", value: country)]
        // URLComponents leaves "+" alone, and servers read it as a space.
        let query = c?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        c?.percentEncodedQuery = query
        return c?.url
    }

    /// Empty when offline or when Steam does not answer.
    static func find(_ text: String) async -> [Hit] {
        guard let url = url(text), let (data, resp) = try? await session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return parse(data)
    }

    /// Leaves out what is no Windows game: soundtracks come as "app" too. Adult-only games are left out where
    /// the answer marks them (descriptor 3, as in Steam's other lists; so far this list carries no such mark).
    static func parse(_ data: Data) -> [Hit] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let items = root["items"] as? [[String: Any]] else { return [] }
        var seen: Set<Int> = []
        return items.compactMap { i in
            guard let id = i["id"] as? Int, let name = i["name"] as? String, !name.isEmpty, i["type"] as? String ?? "app" == "app",
                  (i["platforms"] as? [String: Any])?["windows"] as? Bool != false,
                  !name.localizedCaseInsensitiveContains("soundtrack"),
                  (i["content_descriptorids"] as? [Int])?.contains(3) != true, seen.insert(id).inserted else { return nil }
            var e = CatalogEntry(SteamApp(appID: id, name: name), detail: "Steam", installed: false)
            e.owned = false
            let picture = (i["tiny_image"] as? String).flatMap(URL.init(string:))
            return Hit(entry: e, thumbnail: picture?.scheme == "https" ? picture : nil)
        }
    }
}
