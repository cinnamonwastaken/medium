import AppKit
import os
import SwiftUI

/// Settings → Accessibility: on top of what macOS says for all apps.
enum Accessible {
    enum TextSize: String, CaseIterable {
        case normal, large, larger, largest
        var scale: CGFloat { switch self { case .normal: 1; case .large: 1.1; case .larger: 1.2; case .largest: 1.32 } }
        var title: String {
            switch self { case .normal: L("Normal"); case .large: L("Groß"); case .larger: L("Größer"); case .largest: L("Am größten") }
        }
    }

    nonisolated static var textScale: CGFloat { text.withLock { $0.scale } }
    nonisolated static var boldText: Bool { text.withLock { $0.bold } }

    /// Asked for by every single text, so kept here and read again only when a setting changes.
    private struct Text { var scale: CGFloat; var bold: Bool }
    private static let text: OSAllocatedUnfairLock<Text> = {
        let lock = OSAllocatedUnfairLock(initialState: read())
        // Told while the setting is being written: the pages are drawn anew after that.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in let new = read(); lock.withLock { $0 = new } }
        return lock
    }()
    /// In controller mode one sits further away: letters are at least this much larger, on a television more than on the Mac.
    @MainActor static func sofa(_ on: Bool, tv: Bool = false) {
        far.withLock { $0 = on ? tv ? TextSize.largest.scale : 1.15 : 1 }
        let new = read(); text.withLock { $0 = new }
    }
    private nonisolated static let far = OSAllocatedUnfairLock<CGFloat>(initialState: 1)

    private nonisolated static func read() -> Text {
        Text(scale: max((UserDefaults.standard.string(forKey: Preferences.Key.textSize).flatMap(TextSize.init) ?? .normal).scale, far.withLock { $0 }),
             bold: UserDefaults.standard.bool(forKey: Preferences.Key.boldText))
    }
    @MainActor static var lessMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || UserDefaults.standard.bool(forKey: Preferences.Key.lessMotion)
    }
}

extension Preferences.Key {
    static let textSize = "textSize"
    static let boldText = "boldText"
    static let moreContrast = "moreContrast"
    static let lessMotion = "lessMotion"
}

extension EnvironmentValues {
    /// Reduce Motion, from macOS or from Medium's own settings.
    @Entry var lessMotion = false
    @Entry var moreContrast = false
}

/// Around everything in the window.
struct AccessibleRoot<Content: View>: View {
    @AppStorage(Preferences.Key.moreContrast) private var contrast = false
    @AppStorage(Preferences.Key.lessMotion) private var less = false
    @Environment(\.accessibilityReduceMotion) private var systemLess
    @Environment(\.colorSchemeContrast) private var systemContrast
    @ViewBuilder var content: Content

    var body: some View {
        let strong = contrast || systemContrast == .increased
        content
            .environment(\.lessMotion, less || systemLess)
            .environment(\.moreContrast, strong)
    }
}

/// Quiet words. With more contrast they are nearly as bright as the others.
struct QuietStyle: ShapeStyle {
    func resolve(in e: EnvironmentValues) -> AnyShapeStyle {
        e.moreContrast ? AnyShapeStyle(.white.opacity(0.88)) : AnyShapeStyle(HierarchicalShapeStyle.secondary)
    }
}

struct AccessibilitySettings: View {
    @AppStorage(Preferences.Key.textSize) private var size = Accessible.TextSize.normal
    @AppStorage(Preferences.Key.boldText) private var bold = false
    @AppStorage(Preferences.Key.moreContrast) private var contrast = false
    @AppStorage(Preferences.Key.lessMotion) private var less = false

    var body: some View {
        SettingsCard(L("Bedienungshilfen")) {
            SettingsChoice(title: L("Textgröße"), selection: $size, choices: Accessible.TextSize.allCases.map { ($0, $0.title) })
            SettingsToggle(title: L("Fetter Text"), isOn: $bold)
            SettingsToggle(title: L("Mehr Kontrast"), text: L("Hellere Schrift auf dunklerem Hintergrund."), isOn: $contrast)
            SettingsToggle(title: L("Weniger Bewegung"), text: L("Seiten blenden nur über, Discs und Hintergrund stehen still."), isOn: $less)
        }
    }
}
