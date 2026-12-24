import AppKit

/// Small taps in the trackpad. The system itself stays quiet when no finger rests on it or the user has
/// turned feedback off in macOS; Medium has a switch of its own.
@MainActor enum Haptics {
    static var isOn: Bool { UserDefaults.standard.object(forKey: Preferences.Key.haptics) as? Bool ?? true }
    private static var last = 0.0

    /// Something snaps into place: a cover in the middle, a disc in its case.
    static func snap() { tap(.alignment, apart: 0.03) }
    /// A choice or a switch.
    static func tick() { tap(.levelChange, apart: 0.05) }
    /// The one big thing on a page: play, install.
    static func thump() { tap(.generic, apart: 0.1) }

    private static func tap(_ p: NSHapticFeedbackManager.FeedbackPattern, apart: Double) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MEDIUM_QUIET"] != nil { return }
        #endif
        let now = CACurrentMediaTime()
        // Covers racing past would blur into a buzz.
        guard isOn, now - last > apart else { return }
        last = now
        NSHapticFeedbackManager.defaultPerformer.perform(p, performanceTime: .now)
    }
}

extension Preferences.Key {
    static let haptics = "haptics"
}
