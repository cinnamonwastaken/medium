import AppKit

/// Games that Steam for Mac runs right now. Steam starts them itself, so Medium sees them only as programs from Steam's folder.
@MainActor @Observable
final class MacGames {
    static let shared = MacGames()
    private(set) var running: [Int: pid_t] = [:]
    @ObservationIgnored private var ids: [String: Int] = [:]

    private init() {
        let c = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            c.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { MacGames.shared.look() } }
        }
        look()
    }

    func bringForward(_ id: Int) { running[id].flatMap { NSRunningApplication(processIdentifier: $0) }?.activate() }

    private func look() {
        var now: [Int: pid_t] = [:]
        for a in NSWorkspace.shared.runningApplications where !a.isTerminated {
            guard let path = (a.bundleURL ?? a.executableURL)?.path, let id = number(of: path) else { continue }
            if now[id] == nil || a.activationPolicy == .regular { now[id] = a.processIdentifier }
        }
        if now != running { running = now }
    }
    private func number(of path: String) -> Int? {
        guard let p = Self.place(path) else { return nil }
        if let known = ids["\(p.library)/\(p.folder)"] { return known }
        for f in (try? FileManager.default.contentsOfDirectory(atPath: p.library)) ?? [] where f.hasPrefix("appmanifest_") && f.hasSuffix(".acf") {
            guard let text = try? String(contentsOfFile: "\(p.library)/\(f)", encoding: .utf8), let s = VDF.parse(text)["AppState"],
                  let id = s["appid"]?.string.flatMap({ Int($0) }), let dir = s["installdir"]?.string else { continue }
            ids["\(p.library)/\(dir)"] = id
        }
        return ids["\(p.library)/\(p.folder)"]
    }
    /// Steam's library and the game's folder in it. Programs in a bottle are Windows games: Medium knows those from Steam's log.
    nonisolated static func place(_ path: String) -> (library: String, folder: String)? {
        guard !path.contains("/drive_c/"), let r = path.range(of: "/steamapps/common/") else { return nil }
        let folder = path[r.upperBound...].prefix { $0 != "/" }
        return folder.isEmpty ? nil : (path[..<r.lowerBound] + "/steamapps", String(folder))
    }
}

extension CatalogEntry {
    /// Steam for Mac runs it, not Medium.
    @MainActor var runsOnMac: Bool { appID.map { MacGames.shared.running[$0] != nil } ?? false }
}
