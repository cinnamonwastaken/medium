import Foundation

/// A game's files for a phone that plays it by itself. Only what lies inside the game's own folder.
struct PhoneFiles: Sendable {
    struct Entry: Sendable { var path: String; var size: Int64; var date: Int64 = 0 }
    var root: URL
    var list: [Entry]
    var exe: String

    static let most = 1 << 20

    /// The folder of a game that did not come from Steam. nil where it would hand out more than a game: Downloads, a whole drive, Windows itself.
    static func root(of exe: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        var dir = exe.deletingLastPathComponent().standardizedFileURL
        // Unreal: Game/Binaries/Win64/Game-Win64-Shipping.exe belongs to the folder above Game.
        if ["win64", "win32"].contains(dir.lastPathComponent.lowercased()), dir.deletingLastPathComponent().lastPathComponent.lowercased() == "binaries" {
            let game = dir.deletingLastPathComponent().deletingLastPathComponent()
            dir = FileManager.default.fileExists(atPath: game.deletingLastPathComponent().appending(path: "Engine").path) ? game.deletingLastPathComponent() : game
        }
        let parts = dir.pathComponents, name = dir.lastPathComponent.lowercased()
        let home = home.standardizedFileURL.pathComponents
        // Not the home folder, nothing above it and nothing directly in it.
        guard parts.count > 2, !home.starts(with: parts), Array(parts.dropLast()) != home,
              !(parts.count == 3 && parts[1] == "Volumes"),
              !["drive_c", "windows", "system32", "syswow64", "program files", "program files (x86)", "desktop", "downloads", "documents", "applications", "movies", "music", "pictures", "public", "library", "onedrive", "dropbox", "icloud drive", "games", "spiele", "bottles", "common", "steamapps"].contains(name) else { return nil }
        return dir
    }

    /// Reads the folder: off the main thread, a big game has tens of thousands of files.
    static func read(_ root: URL, exe: URL?) -> PhoneFiles? {
        let root = root.standardizedFileURL, base = root.path + "/"
        guard let e = FileManager.default.enumerator(atPath: root.path) else { return nil }
        var list: [Entry] = []
        for case let path as String in e {
            guard let v = e.fileAttributes, v[.type] as? FileAttributeType == .typeRegular, !path.hasSuffix(".DS_Store") else { continue }
            list.append(Entry(path: path, size: (v[.size] as? NSNumber)?.int64Value ?? 0, date: Int64((v[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)))
        }
        let at = exe?.standardizedFileURL.path ?? ""
        return list.isEmpty ? nil : PhoneFiles(root: root, list: list, exe: at.hasPrefix(base) ? String(at.dropFirst(base.count)) : "")
    }

    /// One piece of a file; links are not followed out of the folder.
    func piece(_ n: Int, at: Int64, size: Int) -> Data? {
        guard list.indices.contains(n), at >= 0, (1...Self.most).contains(size) else { return nil }
        let fd = open(root.appending(path: list[n].path).path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var d = Data(count: size)
        let got = d.withUnsafeMutableBytes { pread(fd, $0.baseAddress!, size, at) }
        return got == size ? d : nil   // the file has changed: a short piece would shift everything after it
    }
}
