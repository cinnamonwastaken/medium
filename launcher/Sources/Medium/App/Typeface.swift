import AppKit
import os
import SwiftUI

/// Medium's typeface: Bricolage Grotesque (SIL Open Font License), shipped in Resources/Fonts.
/// Without the file (tests, a bare build) everything falls back to the system font.
enum Typeface {
    private static let available: Bool = {
        guard let url = Bundle.main.resourceURL?.appending(path: "Fonts/BricolageGrotesque.ttf") else { return false }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    private static func bolder(_ w: Font.Weight) -> Font.Weight {
        switch w { case .light: .medium; case .medium: .bold; case .semibold: .heavy; case .bold, .heavy, .black: .heavy; default: .semibold }
    }

    /// Every text on a page asks for its font each time it is drawn, and looking one up is slow: each is made once.
    private struct Key: Hashable { var size: CGFloat; var weight: Font.Weight; var bold: Bool }
    private struct Made: @unchecked Sendable { var fonts: [Key: (ns: NSFont, ui: Font)] = [:] }
    private static let made = OSAllocatedUnfairLock(initialState: Made())

    static func font(_ size: CGFloat, _ weight: Font.Weight) -> NSFont { both(size, weight).ns }

    fileprivate static func both(_ size: CGFloat, _ weight: Font.Weight, scale: CGFloat = Accessible.textScale) -> (ns: NSFont, ui: Font) {
        let key = Key(size: size * scale, weight: weight, bold: Accessible.boldText)
        if let hit = made.withLockUnchecked({ $0.fonts[key] }) { return hit }
        let ns = make(key.size, key.bold ? bolder(weight) : weight), new = (ns: ns, ui: Font(ns as CTFont))
        made.withLockUnchecked { m in if m.fonts.count > 600 { m.fonts = [:] }; m.fonts[key] = new }
        return new
    }

    /// The variable font at this size and weight, with the letter shapes meant for the size.
    private static func make(_ size: CGFloat, _ weight: Font.Weight) -> NSFont {
        let (value, system): (Int, NSFont.Weight) = switch weight {
        case .light: (300, .light)
        case .medium: (500, .medium)
        case .semibold: (600, .semibold)
        case .bold: (700, .bold)
        case .heavy, .black: (800, .heavy)
        default: (400, .regular)
        }
        guard available else { return .systemFont(ofSize: size, weight: system) }
        let axes: [NSNumber: NSNumber] = [0x6F70_737A: NSNumber(value: min(max(Double(size), 12), 96)),   // opsz
                                          0x7767_6874: NSNumber(value: value)]                              // wght
        let d = NSFontDescriptor(fontAttributes: [.family: "Bricolage Grotesque", .variation: axes])
        return NSFont(descriptor: d, size: size) ?? .systemFont(ofSize: size, weight: system)
    }
}

extension Font {
    /// `fixed`: part of a picture, so the text size setting leaves it alone.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular, fixed: Bool = false) -> Font {
        Typeface.both(size, weight, scale: fixed ? 1 : Accessible.textScale).ui
    }

    /// macOS's text styles in Medium's typeface.
    static func ui(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font {
        let (size, normal): (CGFloat, Font.Weight) = switch style {
        case .largeTitle: (28, .regular)
        case .title: (23, .regular)
        case .title2: (18, .regular)
        case .title3: (15.5, .regular)
        case .headline: (13.5, .semibold)
        case .callout: (12.5, .regular)
        case .subheadline: (11.5, .regular)
        case .footnote, .caption: (11, .regular)
        case .caption2: (10.5, .regular)
        default: (13.5, .regular)
        }
        return ui(size, weight ?? normal)
    }
}
