import Darwin
import Foundation

/// A Windows program running in Medium's x86-64 Wine, with the bottle it belongs to.
struct WindowsProcess: Hashable, Sendable {
    var pid: pid_t
    /// As started: "C:\Program Files (x86)\Steam\steam.exe" or a Mac path.
    var program: String
    var prefix: String
    var started: Date

    /// Lowercased with forward slashes, for comparing.
    var path: String { program.lowercased().replacingOccurrences(of: "\\", with: "/") }
    var exeName: String { path.split(separator: "/").last.map(String.init) ?? path }

    /// Reads the process table (about 10 ms with 860 processes on an M5), so off the main thread.
    static func all() -> [WindowsProcess] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let marker = RosettaRuntime.root.lastPathComponent + "/wine/"
        return pids.prefix(max(0, Int(n))).compactMap { pid in
            guard pid > 0 else { return nil }
            var buf = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0, String(cString: buf).contains(marker),
                  !String(cString: buf).hasSuffix("/wineserver"),   // no Windows program
                  let (program, prefix) = arguments(pid) else { return nil }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            return WindowsProcess(pid: pid, program: program, prefix: prefix,
                                  started: Date(timeIntervalSince1970: Double(info.pbi_start_tvsec)))
        }
    }

    static func all(in bottle: Bottle) -> [WindowsProcess] {
        let prefix = bottle.prefixURL.standardizedFileURL.path
        return all().filter { URL(filePath: $0.prefix).standardizedFileURL.path == prefix }
    }

    /// Wine's own services. They stay while a bottle is kept awake (`RosettaRuntime.wake`), and nobody is using them.
    var isService: Bool { ["services.exe", "winedevice.exe", "plugplay.exe", "svchost.exe", "rpcss.exe", "lsass.exe", "explorer.exe", "conhost.exe"].contains(exeName) }

    /// Wine's services whose server has ended (a crash, a hard stop): nobody can reach them any more, yet they go on using the
    /// processor (measured: 1.8 % of a core for hours). Only what began before the bottle's server of today, and only Wine's own services.
    static func orphans(_ list: [WindowsProcess], servers: [Date]) -> [WindowsProcess] {
        let first = servers.min()
        return list.filter { p in p.isService && first.map { p.started < $0.addingTimeInterval(-5) } ?? (p.started.timeIntervalSinceNow < -60) }
    }

    /// Ends them. Without a server nothing of Wine's can work, so there is nothing to lose.
    static func endOrphans(in bottle: Bottle) {
        let prefix = bottle.prefixURL.standardizedFileURL.path
        guard let servers = servers(of: prefix) else { return }
        for p in orphans(all(in: bottle), servers: servers) { kill(p.pid, SIGKILL) }
    }

    /// When the bottle's servers began; nil = one of them cannot be told apart, then nothing gets ended.
    private static func servers(of prefix: String) -> [Date]? {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var out: [Date] = []
        for pid in pids.prefix(max(0, Int(n))) where pid > 0 {
            var buf = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0, String(cString: buf).hasSuffix("/wineserver") else { continue }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard let its = arguments(pid)?.prefix, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            if URL(filePath: its).standardizedFileURL.path == prefix { out.append(Date(timeIntervalSince1970: Double(info.pbi_start_tvsec))) }
        }
        return out
    }

    private static func arguments(_ pid: pid_t) -> (program: String, prefix: String)? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &data, &size, nil, 0) == 0, size > 4 else { return nil }
        return parse(data[4..<size])
    }

    /// The Mac program's path, then the Windows program with its arguments, then the environment, separated by zeros.
    static func parse(_ bytes: ArraySlice<UInt8>) -> (program: String, prefix: String)? {
        let parts = bytes.split(separator: 0)
        guard parts.count > 2, let p = parts.first(where: { $0.starts(with: "WINEPREFIX=".utf8) }) else { return nil }
        return (String(decoding: parts[parts.startIndex + 1], as: UTF8.self), String(decoding: p.dropFirst(11), as: UTF8.self))
    }

    private static func place(_ folder: URL) -> String {
        let p = folder.standardizedFileURL.path.lowercased()
        return p.range(of: "/drive_c").map { String(p[$0.upperBound...]) } ?? p
    }

    /// Programs of a game: anything started from its folder, but nothing of another game (`others`) that lies in there too.
    static func belonging(to folder: URL, exe: String, others: [URL] = [], in list: [WindowsProcess]) -> [WindowsProcess] {
        let place = place(folder)
        let inner = others.map { (folder: Self.place($0.deletingLastPathComponent()), exe: $0.lastPathComponent.lowercased()) }.filter { $0.folder.hasPrefix(place) }
        let list = list.filter { p in !inner.contains { $0.folder == place ? p.exeName == $0.exe && $0.exe != exe.lowercased() : $0.folder.hasPrefix(place + "/") && p.path.contains($0.folder + "/") } }
        // A game right on the drive's root shares that folder with everything else.
        guard place.count > 1 else { return list.filter { $0.exeName == exe.lowercased() } }
        return list.filter { $0.path.contains(place + "/") }
    }
}

extension RosettaRuntime {
    /// Ends what only waits for the next program; false = something is in use (then nothing was ended).
    nonisolated static func endWaiting(in bottle: Bottle? = nil) -> Bool {
        let list = { bottle.map { WindowsProcess.all(in: $0) } ?? WindowsProcess.all() }
        let now = list()
        guard now.allSatisfy(\.isService) else { return false }
        for prefix in Set(now.map(\.prefix)) {
            let p = Process()
            p.executableURL = wineserver
            p.arguments = ["-k"]
            p.environment = ProcessInfo.processInfo.environment.merging(["WINEPREFIX": prefix]) { $1 }
            p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil { p.waitUntilExit() }
        }
        for _ in 0..<20 where !list().isEmpty { usleep(100_000) }
        return list().isEmpty
    }

    /// When the bottle's Steam client started; nil = it does not run.
    nonisolated static func steamStart(in bottle: Bottle) -> Date? {
        guard wineInstalled else { return nil }
        return WindowsProcess.all(in: bottle).filter { $0.exeName == "steam.exe" }.map(\.started).min()
    }

    /// Ends one game and leaves the rest of the bottle alone.
    nonisolated static func stop(_ game: Game, folder: URL?, others: [URL] = [], in bottle: Bottle) async {
        let dir = folder ?? URL(filePath: game.exePath).deletingLastPathComponent()
        let find = { WindowsProcess.belonging(to: dir, exe: game.exeName, others: others, in: WindowsProcess.all(in: bottle)) }
        let first = find()
        first.forEach { kill($0.pid, SIGTERM) }
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(500))
            if find().isEmpty { return }
        }
        // Only what was there before: the user may have started the game again.
        find().filter(first.contains).forEach { kill($0.pid, SIGKILL) }
    }

    /// Asks the bottle's Steam client to quit and waits until it is gone.
    nonisolated static func quitSteam(in bottle: Bottle) async -> Bool {
        guard steamStart(in: bottle) != nil else { return true }
        try? process([SteamLocal.steamExe(in: bottle).path, "-shutdown"], bottle: bottle, cwd: SteamLocal.steamRoot(in: bottle)).run()
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(500))
            if steamStart(in: bottle) == nil { return true }
        }
        return false
    }

    enum SteamHelper { case fine, settingUp, original }

    /// Steam's window helper in a running client. Steam fetches its own on the first start and with
    /// every update, then starts itself again; that one draws a black window (see `placeStandIn`).
    nonisolated static func steamHelper(in bottle: Bottle) -> SteamHelper {
        let helper = SteamLocal.steamRoot(in: bottle).appending(path: "bin/cef/cef.win64/steamwebhelper.exe")
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let v = try? helper.resourceValues(forKeys: keys), let size = v.fileSize else { return .settingUp }
        guard size >= standInLimit else { return .fine }
        // In use only once Steam's window runs; before that the update may still be writing files.
        return WindowsProcess.all(in: bottle).contains { $0.exeName == "steamwebhelper.exe" } ? .original : .settingUp
    }
}
