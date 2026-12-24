import AppKit
import Foundation

/// A group of games: hand-picked, or filled by a rule.
struct GameCollection: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// nil = hand-picked.
    var rule: CollectionRule?
    var gameIDs: Set<Game.ID> = []
    /// Games that were never installed (Marks.swift).
    var keys: Set<String> = []
    var count: Int { gameIDs.count + keys.count }

    var symbol: String { rule?.symbol ?? "folder" }
}

extension GameCollection {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name))
        rule = (try? c.decodeIfPresent(CollectionRule.self, forKey: .rule)) ?? nil
        gameIDs = c.value(.gameIDs, or: [])
        keys = c.value(.keys, or: [])
    }
}

/// Rules use only what Medium knows: Steam's playtime, its own launch dates and measured sessions.
enum CollectionRule: String, Codable, CaseIterable, Identifiable {
    case unplayed, barelyPlayed, rediscover, mostPlayed, smooth
    var id: String { rawValue }

    var title: String {
        switch self {
        case .unplayed: L("Ungespielt")
        case .barelyPlayed: L("Kurz angespielt")
        case .rediscover: L("Lange nicht gespielt")
        case .mostPlayed: L("Meistgespielt")
        case .smooth: L("Läuft flüssig")
        }
    }

    var explanation: String {
        switch self {
        case .unplayed: L("Spiele, die du noch nie gestartet hast")
        case .barelyPlayed: L("Weniger als zwei Stunden gespielt")
        case .rediscover: L("Seit über einem Monat nicht gestartet")
        case .mostPlayed: L("Mehr als zehn Stunden gespielt")
        case .smooth: L("Beim letzten Mal ohne Ruckler gelaufen")
        }
    }

    var symbol: String {
        switch self {
        case .unplayed: "sparkles"
        case .barelyPlayed: "hourglass.bottomhalf.filled"
        case .rediscover: "arrow.counterclockwise"
        case .mostPlayed: "flame"
        case .smooth: "waveform.path"
        }
    }

    /// minutes: Steam's playtime or what Medium counted; nil when nobody knows.
    func matches(lastPlayed: Date?, minutes: Int?, lastSession: PlaySession?, now: Date = .now) -> Bool {
        let started = lastPlayed != nil || (minutes ?? 0) > 0
        switch self {
        case .unplayed: return !started
        case .barelyPlayed: return started && minutes.map { $0 < 120 } == true
        case .rediscover: return lastPlayed.map { now.timeIntervalSince($0) > 30 * 86_400 } == true
        case .mostPlayed: return (minutes ?? 0) >= 600
        case .smooth: return lastSession?.rating == .smooth
        }
    }
}

/// The user's own cover pictures, copied into Medium's folder at a sensible size.
enum CoverStore {
    static let dir = Paths.support.appending(path: "Covers", directoryHint: .isDirectory)
    static func url(_ name: String) -> URL { dir.appending(path: name) }

    /// Returns the new file's name; a new name each time, so no cache shows the old picture.
    static func add(_ picture: URL) throws -> String {
        let scoped = picture.startAccessingSecurityScopedResource()
        defer { if scoped { picture.stopAccessingSecurityScopedResource() } }
        guard let src = CGImageSourceCreateWithURL(picture as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 2600] as CFDictionary),
              let data = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.88])
        else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString).jpg"
        try data.write(to: url(name), options: .atomic)
        return name
    }

    static func remove(_ name: String?) {
        guard let name, !name.isEmpty, !name.contains("/") else { return }
        try? FileManager.default.removeItem(at: url(name))
    }
}
