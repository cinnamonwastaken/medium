import AppKit

/// Games that have a Mac program of their own, like Minecraft: Medium lists and starts them, macOS runs them. Nothing of Wine is involved.
extension Game {
    var isMacProgram: Bool { exePath.lowercased().hasSuffix(".app") }
}

@MainActor
enum MacPrograms {
    /// Found by themselves, once each: whoever removes one does not get it back.
    /// Paths below Applications as the makers' installers set them up; written from public descriptions, not each one tried.
    private nonisolated static let known = [
        (file: "Minecraft.app", name: "Minecraft"), (file: "League of Legends.app", name: "League of Legends"), (file: "Roblox.app", name: "Roblox"), (file: "osu!.app", name: "osu!"),
        (file: "World of Warcraft/World of Warcraft Launcher.app", name: "World of Warcraft"), (file: "Hearthstone/Hearthstone.app", name: "Hearthstone"),
        (file: "StarCraft II/StarCraft II.app", name: "StarCraft II"), (file: "StarCraft/StarCraft.app", name: "StarCraft"), (file: "Diablo III/Diablo III.app", name: "Diablo III"),
        (file: "Heroes of the Storm/Heroes of the Storm.app", name: "Heroes of the Storm"), (file: "Warcraft III/Warcraft III.app", name: "Warcraft III: Reforged"),
        (file: "EVE Online.app", name: "EVE Online"), (file: "RuneLite.app", name: "RuneLite"), (file: "Battle.net.app", name: "Battle.net")
    ]
    private static let offered = "foundMacPrograms"

    static func found(in folders: [URL], but seen: Set<String>) -> [(file: String, url: URL, name: String)] {
        known.filter { !seen.contains($0.file) }.compactMap { k in
            folders.map { $0.appending(path: k.file, directoryHint: .isDirectory) }.first { FileManager.default.fileExists(atPath: $0.path) }.map { (k.file, $0, k.name) }
        }
    }

    static func add(to store: LibraryStore) {
        guard let bottle = store.bottles.first?.id else { return }
        let seen = Set(UserDefaults.standard.stringArray(forKey: offered) ?? [])
        let new = found(in: [URL(filePath: "/Applications"), FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")], but: seen)
        guard !new.isEmpty else { return }
        for n in new where !store.games.contains(where: { $0.exePath == n.url.path }) { _ = store.addGame(name: n.name, exe: n.url, bottleID: bottle) }
        UserDefaults.standard.set(seen.union(new.map(\.file)).sorted(), forKey: offered)
    }

    /// The program itself, and what Minecraft's launcher starts: the game runs on a Java of its own in the user's Library.
    nonisolated static func belongs(_ path: String, to app: String, home: String) -> Bool {
        if path == app || path.hasPrefix(app + "/") { return true }
        // Blizzard's games lie in a folder of their own: the launcher there starts the game beside it.
        if let own = known.first(where: { $0.file.contains("/") && app.hasSuffix("/Applications/" + $0.file) })?.file {
            return path.hasPrefix(String(app.dropLast(own.count)) + own.prefix { $0 != "/" } + "/")
        }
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
