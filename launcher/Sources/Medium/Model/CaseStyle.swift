import SwiftUI

/// How the games' cases look. All share the same outer shape, so nothing else has to change.
enum CaseStyle: String, CaseIterable, Identifiable, Sendable {
    case plain, console, jewel, box, cartridge, metal, acrylic
    var id: Self { self }

    var title: String {
        switch self {
        case .plain: L("Schlicht")
        case .console: L("Konsolenhülle")
        case .jewel: L("CD-Hülle")
        case .box: L("Pappschachtel")
        case .cartridge: L("Steckmodul")
        case .metal: L("Metallhülle")
        case .acrylic: L("Acryl")
        }
    }

    /// Radius of the corners on a cover 330 points high.
    var corner: CGFloat {
        switch self {
        case .plain: 16
        case .console: 14
        case .jewel: 7
        case .box: 4
        case .cartridge: 16
        case .metal: 10
        case .acrylic: 12
        }
    }

    /// A cartridge holds no disc.
    var hasDisc: Bool { self != .cartridge }
}

/// What lies behind the pages.
enum BackdropStyle: String, CaseIterable, Identifiable, Sendable {
    case picture, blurred, colors, own, black
    var id: Self { self }
    var title: String {
        switch self {
        case .picture: L("Spielbild")
        case .blurred: L("Verschwommen")
        case .colors: L("Farbverlauf")
        case .own: L("Eigenes Bild")
        case .black: L("Schwarz")
        }
    }
}

extension Preferences.Key {
    static let backdropStyle = "backdropStyle"
    static let backdropMoves = "backdropMoves"
    static let backdropLight = "backdropLight"
    /// The file of the user's own picture, in `CoverStore`.
    static let backdropOwn = "backdropOwn"
}

enum BackdropLight: String, CaseIterable, Identifiable, Sendable {
    case dark, normal, bright
    var id: Self { self }
    var title: String { switch self { case .dark: L("Dunkel"); case .normal: L("Normal"); case .bright: L("Hell") } }
}

/// What the discs are made of.
enum DiscStyle: String, CaseIterable, Identifiable, Sendable {
    case printed, vinyl, clear, gold, holo, colored
    var id: Self { self }
    var title: String {
        switch self {
        case .printed: L("Bedruckt")
        case .vinyl: L("Vinyl")
        case .clear: L("Klar")
        case .gold: L("Gold")
        case .holo: L("Hologramm")
        case .colored: L("Einfarbig")
        }
    }
}

/// The colour of buttons, switches and progress. `game` leaves the buttons white and the background to each game.
enum Accent: String, CaseIterable, Identifiable, Sendable {
    case game, blue, purple, pink, red, orange, green
    var id: Self { self }
    var title: String {
        switch self {
        case .game: L("Vom Spiel")
        case .blue: L("Blau")
        case .purple: L("Violett")
        case .pink: L("Rosa")
        case .red: L("Rot")
        case .orange: L("Orange")
        case .green: L("Grün")
        }
    }

    /// nil: whatever the game brings.
    var color: Color? {
        switch self {
        case .game: nil
        case .blue: Color(.sRGB, red: 0.16, green: 0.45, blue: 0.96)
        case .purple: Color(.sRGB, red: 0.52, green: 0.34, blue: 0.93)
        case .pink: Color(.sRGB, red: 0.86, green: 0.25, blue: 0.55)
        case .red: Color(.sRGB, red: 0.85, green: 0.22, blue: 0.24)
        case .orange: Color(.sRGB, red: 1, green: 0.62, blue: 0.2)
        case .green: Color(.sRGB, red: 0.36, green: 0.8, blue: 0.47)
        }
    }

    var fill: Color { color ?? .white }
    /// Readable on `fill`.
    var ink: Color { [.game, .orange, .green].contains(self) ? .black : .white }
}

extension Preferences.Key {
    static let accent = "accent"
}
