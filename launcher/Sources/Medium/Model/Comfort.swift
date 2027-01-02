import Foundation

/// "Fits my life" and "Speaks my language": what the developer told Steam, and only what is true.
enum Comfort {
    /// Steam's feature numbers, in the order they are shown; the first three can be filtered by.
    enum Feature: Int, CaseIterable, Sendable {
        case saveAnytime = 79, noTiming = 74, camera = 67
        case difficulty = 78, textSize = 64, subtitles = 65, colors = 66, narration = 71, keyboardOnly = 75, mouseOnly = 76

        var title: String {
            switch self {
            case .saveAnytime: L("Jederzeit speichern")
            case .noTiming: L("Keine schnellen Reaktionen nötig")
            case .camera: L("Kamerawackeln abschaltbar")
            case .difficulty: L("Schwierigkeit einstellbar")
            case .textSize: L("Textgröße einstellbar")
            case .subtitles: L("Untertitel einstellbar")
            case .colors: L("Andere Farben wählbar")
            case .narration: L("Vorgelesene Menüs")
            case .keyboardOnly: L("Nur mit der Tastatur spielbar")
            case .mouseOnly: L("Nur mit der Maus spielbar")
            }
        }
    }
    static let main: [Feature] = [.saveAnytime, .noTiming, .camera]

    static func features(_ ids: [Int]?) -> [Feature] { Feature.allCases.filter { ids?.contains($0.rawValue) == true } }

    // MARK: Language

    /// Steam's numbers for languages (`elanguage`), each with the code macOS names it by.
    static let languages: [Int: String] = [0: "en", 1: "de", 2: "fr", 3: "it", 4: "ko", 5: "es", 6: "zh-Hans", 7: "zh-Hant", 8: "ru", 9: "th", 10: "ja",
        11: "pt-PT", 12: "pl", 13: "da", 14: "nl", 15: "fi", 16: "nb", 17: "sv", 18: "hu", 19: "cs", 20: "ro", 21: "tr", 22: "pt-BR", 23: "bg", 24: "el",
        25: "ar", 26: "uk", 27: "es-419", 28: "vi"]

    /// "de-CH" → 1. Unknown ones are English.
    static func number(for code: String) -> Int {
        let parts = code.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
        let base = parts.first?.lowercased() ?? "en", rest = parts.dropFirst()
        switch base {
        case "zh": return rest.contains("Hant") || (!rest.contains("Hans") && rest.contains { ["TW", "HK", "MO"].contains($0) }) ? 7 : 6
        case "pt": return rest.contains("PT") ? 11 : 22
        case "es": return rest.isEmpty || rest.contains("ES") ? 5 : 27
        case "no", "nn": return 16
        default: return languages.first { $0.value == base }?.key ?? 0
        }
    }

    static let languageKey = "gameLanguage"
    /// The one chosen in Settings, else Medium's language, or the system's where Medium only speaks English.
    static func own(chosen: String?, medium: Preferences.Language, system: [String]) -> Int {
        if let n = chosen.flatMap(Int.init), languages[n] != nil { return n }
        if medium != .system { return number(for: medium.rawValue) }
        return number(for: system.first ?? "en")
    }
    static var ownLanguage: Int {
        own(chosen: UserDefaults.standard.string(forKey: languageKey), medium: Preferences.language, system: Locale.preferredLanguages)
    }

    static func name(_ language: Int) -> String {
        let code = languages[language] ?? "en"
        return Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").localizedString(forIdentifier: code) ?? code
    }

    struct Speech: Equatable, Sendable {
        var voices = false, subtitles = false, menus = false
        var any: Bool { voices || subtitles || menus }
    }
    /// nil when Steam gave no list.
    static func speech(_ f: GameFacts, language: Int) -> Speech? {
        guard let listed = f.menus else { return nil }
        return Speech(voices: f.voiced?.contains(language) == true, subtitles: f.subbed?.contains(language) == true, menus: listed.contains(language))
    }
    /// Every language Steam lists for the game, by name.
    static func listed(_ f: GameFacts) -> [Int] {
        Set((f.menus ?? []) + (f.subbed ?? []) + (f.voiced ?? [])).filter { languages[$0] != nil }.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }

    /// "Deutsch: Sprachausgabe, Untertitel, Menüs"
    static func line(_ s: Speech, language: Int) -> String {
        let n = name(language)
        guard s.any else { return L("Nicht auf \(n)") }
        return "\(n): \(words(s))"
    }
    static func words(_ s: Speech) -> String {
        if !s.voices, !s.subtitles { return L("nur Menüs") }
        let parts = [s.voices ? L("Sprachausgabe") : nil, s.subtitles ? L("Untertitel") : nil, s.menus ? L("Menüs") : nil].compactMap { $0 }
        return parts.formatted(.list(type: .and))
    }

    /// For the shop and the library: every chosen feature must hold, and the language.
    struct Filter: Equatable, Sendable {
        enum Tongue: Sendable { case off, any, voices }
        var features: Set<Feature> = []
        var tongue = Tongue.off
        var isOn: Bool { !features.isEmpty || tongue != .off }

        /// A game Steam says nothing about is left out as soon as something is asked for.
        func lets(_ f: GameFacts?, language: Int? = nil) -> Bool {
            guard isOn else { return true }
            guard let f, features.allSatisfy({ f.features?.contains($0.rawValue) == true }) else { return false }
            if tongue == .off { return true }
            guard let s = Comfort.speech(f, language: language ?? Comfort.ownLanguage) else { return false }
            return tongue == .voices ? s.voices : s.any
        }
    }
}
