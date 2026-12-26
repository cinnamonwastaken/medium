import Foundation

/// Steam shows a window of its own ("Launching…") when a game is started from outside. While Medium shows the start,
/// that window stays out of sight: Medium leaves its title in a file, and Medium's stand-in for Steam's helper
/// (rosetta/steamwebhelper) hides exactly that window. Everything Steam asks has other titles and stays.
enum SteamHush {
    private static let key = "\"GameAction_LaunchingDialog_Title\":"
    private static let queue = DispatchQueue(label: "app.medium.steamhush", qos: .userInitiated)
    nonisolated(unsafe) private static var known: [URL: [String]] = [:]   // only on the queue

    static func file(_ prefix: URL) -> URL { prefix.appending(path: "drive_c/medium/hush.txt") }

    /// The window's title in every language Steam brings along.
    static func titles(steam root: URL) -> [String] {
        let dir = root.appending(path: "steamui/localization", directoryHint: .isDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        var found: Set<String> = []
        for f in files where f.lastPathComponent.hasPrefix("steamui_") && f.pathExtension == "js" {
            guard let d = try? Data(contentsOf: f, options: .mappedIfSafe), let t = title(in: d) else { continue }
            found.insert(t)
        }
        return found.sorted()
    }

    static func title(in d: Data) -> String? {
        guard let at = d.range(of: Data(key.utf8)), at.upperBound < d.endIndex, d[at.upperBound] == UInt8(ascii: "\"") else { return nil }
        var end = at.upperBound + 1
        while end < d.endIndex, d[end] != UInt8(ascii: "\"") { end += d[end] == UInt8(ascii: "\\") ? 2 : 1 }
        guard end < d.endIndex, let t = try? JSONDecoder().decode(String.self, from: d[at.upperBound...end]) else { return nil }
        return t.isEmpty || t.contains("\n") ? nil : t
    }

    static func set(_ on: Bool, prefix: URL, steam root: URL) {
        queue.async {
            let file = file(prefix), fm = FileManager.default
            guard on else { try? fm.removeItem(at: file); return }
            let titles = known[root] ?? titles(steam: root)
            guard !titles.isEmpty else { return }
            known[root] = titles
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(titles.joined(separator: "\n").utf8).write(to: file, options: .atomic)
        }
    }
}
