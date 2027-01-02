import Foundation

/// One setting, as the search finds it. `SettingsSearchTests` compares the list with the pages, so a new row cannot be forgotten.
struct SettingEntry: Identifiable, Hashable, Sendable {
    var page: SettingsPage
    /// The row's own title; nil for a page as a whole.
    var row: String?
    var title: String
    var also: [String] = []
    /// Stands under "More options", which opens for it.
    var isRare = false
    var id: String { "\(page.rawValue) \(title)" }
    /// Where it stands: "Leistung".
    var place: String { row == nil ? L("Einstellungen") : page.topic.title }
}

@MainActor enum SettingsSearch {
    static func all(_ store: LibraryStore?) -> [SettingEntry] {
        func r(_ p: SettingsPage, _ title: String, _ also: String..., rare: Bool = false) -> SettingEntry { SettingEntry(page: p, row: title, title: title, also: also, isRare: rare) }
        let rosetta = store?.usesRosetta ?? true, trackpad = store == nil || TrackpadHardware.isPresent, junior = store?.family.isOn ?? false
        var out = SettingsPage.allCases.map { SettingEntry(page: $0, title: $0.title, also: LibraryStore.settingsWords[$0.rawValue] ?? []) }
        out += [
            r(.performance, L("Bildrate begrenzen"), "FPS", "Frame rate", "Framerate", "Limit"),
            r(.performance, L("Am Akku sparsamer spielen"), "Batterie", "Battery", "Energie", "Energy", "Strom", "Power"),
            r(.performance, L("An Pausen erinnern"), "Timer", "Break", "Reminder", "Erinnerung"),
            r(.performance, L("Vor leerem Akku warnen"), "Batterie", "Battery", "Warnung"),
            r(.performance, L("Bild hochrechnen"), "MetalFX", "Upscaling", "Schärfe", "Sharpness", rare: true),
            r(.performance, L("Leistungsanzeige"), "HUD", "FPS", "Overlay", rare: true),
            r(.performance, L("Auch für vorhandene Spiele"), rare: true),
            r(.look, "Themes", "Look", "Design", "Hüllen", "Cases"),
            r(.look, L("Hüllen und Discs"), "Cover", "Covers", "Sticker", "Stickers", "Design", "Vinyl"),
            r(.look, L("Spiegelung"), "Regal", "Shelf", "Glanz"), r(.look, L("Abstand"), "Regal", "Shelf"), r(.look, L("Neigung"), "Regal", "Shelf"),
            r(.look, L("Disc schaut heraus"), "CD"), r(.look, L("Disc dreht sich"), "CD", "Tempo", "Speed"),
            r(.look, L("Farbe"), "Akzent", "Accent", "Colour"), r(.look, L("Hintergrund"), "Wallpaper", "Bild", "Picture"),
            r(.look, L("Helligkeit"), "Dunkel", "Dark"), r(.look, L("Hintergrund bewegt sich"), "Animation"),
            r(.look, L("Startseite"), "Home", "Reihen", "Rows", "Anordnen", "Arrange"), r(.look, L("Beim Öffnen"), "Start", "Intro", "Animation"),
            r(.look, L("Ton beim Öffnen"), "Sound", "Lautstärke", "Volume", "Stumm", "Mute"),
            r(.accessibility, L("Textgröße"), "Schrift", "Font", "Groß", "Large"), r(.accessibility, L("Fetter Text"), "Schrift", "Font"),
            r(.accessibility, L("Mehr Kontrast"), "Lesbarkeit", "Readability"), r(.accessibility, L("Weniger Bewegung"), "Animationen", "Animations", "Reduce Motion"),
            r(.steam, L("Steam-Familie"), "Family Sharing", "Geliehen", "Lent"), r(.steam, L("Mit Schlüssel anmelden"), "API Key", rare: true),
            r(.steam, L("Steam im Voraus starten"), "Schneller", "Autostart"), r(.steam, L("Steam mit Medium schließen"), "Beenden", "Quit"),
            r(.controllers, L("Controller verbinden"), "Bluetooth", "Gamepad", "Xbox", "PlayStation"), r(.controllers, L("Handy verbinden"), "Android", "Phone", "App", "QR"),
            r(.controllers, L("Vor leerem Controller warnen"), "Akku", "Batterie", "Battery"),
            r(.controllers, L("Couch-Modus startet von selbst"), "Big Picture", "Fernseher", "TV"),
            r(.runtime, L("Installierte Version"), "Wine", "Rosetta", "DXMT"), r(.bottles, L("Neue Flasche"), "Bottle", "Prefix", "Wine"),
            r(.privacy, L("Wie Medium entsteht"), "KI", "AI", "Claude"), r(.privacy, L("Berichte an den Entwickler"), "Sentry", "Absturz", "Crash", "Telemetrie", "Daten", "Data"),
            r(.privacy, L("Fragen, wenn etwas schiefgeht"), "Absturz", "Crash"), r(.privacy, L("Feedback und Probleme"), "Fehler melden", "Report a bug"),
            r(.privacy, L("Alles im Einzelnen"), "Privacy Policy", "Datenschutzerklärung"),
            r(.general, L("Sprache"), "Language", "Deutsch", "English"), r(.general, L("Sprache in Spielen"), "Language", "Voices", "Subtitles", "Sprachausgabe", "Untertitel"), r(.general, L("Preise"), "Land", "Country", "Währung", "Currency", "Euro", "Dollar"),
            r(.general, L("Medium in der Menüleiste"), "Menu bar", "Icon"),
            r(.general, L("Nach Updates suchen"), "Version", "Aktualisieren"), r(.general, L("Neuigkeiten"), "Changelog", "What's New", "Version"),
            r(.general, L("Willkommensbildschirm"), "Einführung", "Introduction", "Tour"), r(.general, L("Mitwirkende und Lizenzen"), "Credits", "Open Source"),
            r(.general, L("Medium-Ordner"), "Finder", "Logs", "Folder"),
        ]
        if rosetta {
            out += [
                r(.performance, L("Spiele selbst abstimmen"), "Automatisch", "Automatic", "Tuning"),
                r(.performance, L("Messen, wie flüssig Spiele laufen"), "FPS", "Ruckeln", "Stutter", rare: true),
                r(.performance, L("Bei Hitze bremsen"), "Heiß", "Hot", "Temperatur", "Lüfter", "Fan"),
                r(.performance, L("Bild abstimmen"), "MetalFX", "Schärfe", "Sharpness"),
                r(.performance, L("Downloads beim Spielen anhalten"), "Pause"),
                r(.performance, L("Abstürze beim Start beheben"), "Crash", "Reparieren", "Repair"),
                r(.performance, L("Einstellungen je Bildschirm merken"), "Monitor", "Display"),
                r(.performance, L("Nach Updates neu abstimmen"), "Tuning"),
                r(.performance, L("Fehlende Maus ausgleichen"), "Trackpad", "Mouse"),
                r(.performance, L("Schnellmenü im Spiel"), "Overlay", "Quick menu", "Pause"),
                r(.performance, L("Nach dem Spielen zusammenfassen"), "Recap", "Zusammenfassung", "Summary"),
                r(.trackpad, L("Trackpad an Spiele anpassen"), "Gesten", "Gestures"),
                r(.trackpad, L("Für alle Spiele übernehmen"), rare: true),
            ]
        }
        if trackpad { out.append(r(.look, L("Tippen im Trackpad spüren"), "Haptik", "Haptics", "Vibration")) }
        if !junior { out += [r(.look, L("Von einem Freund"), "Teilen", "Share", "Geschenk", "Gift"), r(.general, L("Feedback an den Entwickler"), "Idee", "Idea", "Kontakt", "Contact"), r(.general, L("Medium auf Discord"), "Server", "Community", "Hilfe", "Help")] }
        if !Discord.app.isEmpty, !junior { out.append(r(.general, L("Auf Discord zeigen, was du spielst"), "Status")) }
        return out
    }

    /// Rows that come and go with the state of things: found by their page.
    static let passing: Set<String> = ["Eigenes Bild", "Eigene Laufzeit", "Schlüssel", "Steam-ID", "Deine Anmeldung ist abgelaufen", "Steam für Windows ist offen",
                                       "Spiele laufen mit", "Linux-VM", "x86-Speicherordnung", "Zufällige Nummer", "Sticks neu einmessen", "Home-Taste", "Tasten belegen",
                                       // Pages of their own, which are found by their names.
                                       "Controller und Handy", "Trackpad", "Statistik", "Medium Mini", "Hilfe", "Speicher"]

    static func index(_ store: LibraryStore) -> SearchIndex<SettingEntry> { SearchIndex(all(store).map { .init(item: $0, title: $0.title, also: $0.also) }) }
}
