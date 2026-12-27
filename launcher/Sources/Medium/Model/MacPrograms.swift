import AppKit

/// Games that have a Mac program of their own, like Minecraft: Medium lists and starts them, macOS runs them. Nothing of Wine is involved.
extension Game {
    var isMacProgram: Bool { exePath.lowercased().hasSuffix(".app") }
}

@MainActor
enum MacPrograms {
    /// Found by themselves, once each: whoever removes one does not get it back.
    private static let known = [(file: "Minecraft.app", name: "Minecraft")]
    private static let offered = "foundMacPrograms"

    static func found(in folders: [URL], but seen: Set<String>) -> [(url: URL, name: String)] {
        known.filter { !seen.contains($0.file) }.compactMap { k in
            folders.map { $0.appending(path: k.file, directoryHint: .isDirectory) }.first { FileManager.default.fileExists(atPath: $0.path) }.map { ($0, k.name) }
        }
    }

    static func add(to store: LibraryStore) {
        guard let bottle = store.bottles.first?.id else { return }
        let seen = Set(UserDefaults.standard.stringArray(forKey: offered) ?? [])
        let new = found(in: [URL(filePath: "/Applications"), FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")], but: seen)
        guard !new.isEmpty else { return }
        for n in new where !store.games.contains(where: { $0.exePath == n.url.path }) { _ = store.addGame(name: n.name, exe: n.url, bottleID: bottle) }
        UserDefaults.standard.set(seen.union(new.map(\.url.lastPathComponent)).sorted(), forKey: offered)
    }

    /// The program itself, and what Minecraft's launcher starts: the game runs on a Java of its own in the user's Library.
    nonisolated static func belongs(_ path: String, to app: String, home: String) -> Bool {
        if path == app || path.hasPrefix(app + "/") { return true }
        return app.hasSuffix("/Minecraft.app") && path.hasPrefix(home + "/Library/Application Support/minecraft/")
    }

    static func running(_ g: Game) -> [NSRunningApplication] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return NSWorkspace.shared.runningApplications.filter { a in
            !a.isTerminated && [a.bundleURL?.path, a.executableURL?.path].compactMap(\.self).contains { belongs($0, to: g.exePath, home: home) }
        }
    }
}

extension LibraryStore {
    func startOnMac(_ g: Game) {
        let url = URL(filePath: g.exePath)
        guard FileManager.default.fileExists(atPath: g.exePath) else {
            lastError = L("„\(g.name)“ ist nicht mehr da. Vielleicht wurde es verschoben oder gelöscht.")
            return
        }
        launching.insert(g.id)
        Task {
            defer { launching.remove(g.id) }
            do {
                let c = NSWorkspace.OpenConfiguration()
                c.activates = true
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: c)
                modify(g.id) { $0.lastPlayed = .now; $0.lastResult = .ok }
                adopt(g.id, since: .now)
            } catch { lastError = error.localizedDescription }
        }
    }
}
