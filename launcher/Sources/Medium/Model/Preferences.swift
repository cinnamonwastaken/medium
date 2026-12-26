import AppKit

/// App settings (Settings window). One place for the keys, so views (@AppStorage) and services agree.
enum Preferences {
    enum Key {
        static let language = "AppleLanguages"
        static let defaultTSO = "defaultTSO"
        static let showHUD = "showHUDByDefault"
        static let fpsLimit = "defaultFPSLimit"
        static let metalFX = "defaultMetalFX"
        static let saveEnergy = "saveEnergyOnBattery"
        static let measure = "measureSmoothness"
        static let steamReady = "keepSteamReady"
        static let steamHead = "steamHeadStart"
        static let recentSearches = "recentSearches"
        static let crashReports = "crashReports"
    }

    /// Whole fractions of the display's rate: any other limit makes frames stay for uneven times
    /// (DXMT's documentation: 40 on a 60 Hz display ends up at 30). `saved` stays in the list.
    /// `screen`: for one display only, else for the fastest one.
    @MainActor static func fpsChoices(saved: Int = 0, on screen: NSScreen? = nil) -> [Int] {
        let hz = screen?.maximumFramesPerSecond ?? NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60
        return fpsChoices(hz: hz, saved: saved)
    }

    static func fpsChoices(hz: Int, saved: Int = 0) -> [Int] {
        Array(Set((1...4).map { hz / $0 }.filter { $0 >= 30 } + (saved > 0 ? [saved] : []))).sorted()
    }

    /// When Steam for Windows starts ahead of a game. With Steam running a game starts in about a second instead of 8 to 18.
    enum SteamHead: String { case never, page, always }
    static var steamHead: SteamHead {
        // Before there were three choices "always" was a switch of its own.
        UserDefaults.standard.string(forKey: Key.steamHead).flatMap(SteamHead.init) ?? (UserDefaults.standard.bool(forKey: Key.steamReady) ? .always : .page)
    }
    static var saveEnergyOnBattery: Bool { UserDefaults.standard.object(forKey: Key.saveEnergy) as? Bool ?? true }

    /// Frame times are recorded while playing (Rosetta path), for the results on a game's page.
    static var measuresSmoothness: Bool { UserDefaults.standard.object(forKey: Key.measure) as? Bool ?? true }

    /// What the user prefers for every new game, on top of the recommended profile.
    static func applyDefaults(to p: inout GameProfile) {
        let d = UserDefaults.standard
        p.metalHUD = d.bool(forKey: Key.showHUD)
        p.metalFXUpscaling = d.bool(forKey: Key.metalFX)
        p.fpsLimit = d.integer(forKey: Key.fpsLimit)
    }

    // MARK: Language

    enum Language: String, CaseIterable, Identifiable {
        case system, en, de
        var id: String { rawValue }
        /// Each language names itself, so it can be found from the wrong one.
        var title: String {
            switch self { case .system: L("Wie macOS"); case .en: "English"; case .de: "Deutsch" }
        }
    }

    /// Medium's own language override: the app's AppleLanguages entry, the same one System Settings →
    /// Language & Region → Applications writes. macOS reads it when an app starts.
    static var language: Language {
        get {
            let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[Key.language] as? [String]
            return own?.first.flatMap { Language(rawValue: String($0.prefix(2))) } ?? .system
        }
        set {
            if newValue == .system { UserDefaults.standard.removeObject(forKey: Key.language) }
            else { UserDefaults.standard.set([newValue.rawValue], forKey: Key.language) }
        }
    }

    /// The language Medium shows right now, as Steam's store spells it.
    static var steamLanguage: String { Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true ? "german" : "english" }
}

/// Text for places that need a String (errors, menu items, view parameters). German is the source
/// language; English lives in Resources/en.lproj. ci/check-strings.py finds missing translations.
func L(_ key: String.LocalizationValue) -> String { String(localized: key) }
