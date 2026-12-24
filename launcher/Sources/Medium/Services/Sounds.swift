import AppKit
import AVFoundation

/// Medium's one sound, for its opening: a recording in the public domain (CREDITS.md). Off with one switch.
@MainActor enum Sounds {
    enum Effect: String, CaseIterable {
        case opening
        var volume: Float { 0.6 }
        var url: URL? { Bundle.main.url(forResource: rawValue, withExtension: "m4a", subdirectory: "Sounds") }
    }

    static var isOn: Bool { UserDefaults.standard.object(forKey: Preferences.Key.sounds) as? Bool ?? true }
    private static var players: [Effect: AVAudioPlayer] = [:]

    static func play(_ e: Effect) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MEDIUM_QUIET"] != nil { return }
        #endif
        guard isOn, NSApp.isActive else { return }
        if let p = players[e] { p.currentTime = 0; p.play(); return }
        Task { await prepare(e); players[e]?.play() }
    }

    /// Read ahead, so that picture and sound start together.
    static func prepare(_ e: Effect) async {
        guard players[e] == nil, let url = e.url else { return }
        guard let data = await Task.detached(priority: .userInitiated, operation: { try? Data(contentsOf: url) }).value,
              let p = try? AVAudioPlayer(data: data) else { return }
        p.volume = e.volume
        p.prepareToPlay()
        players[e] = p
    }
}

extension Preferences.Key {
    static let sounds = "sounds"
}
