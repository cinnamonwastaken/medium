import CoreGraphics
import CryptoKit
import Foundation
import Observation

/// Rosetta fallback (owner's decision 2026-12-20, see CLAUDE.md): x86-64 Wine for macOS (Gcenx's
/// wine-staging build) with DXMT for D3D10/11, run by Rosetta 2. No VM, so no Venus forwarding, and
/// Rosetta gives x86 code the hardware memory ordering FEX has to emulate. Installed per Mac into
/// ~/Library/Application Support/Medium/Rosetta from the upstream releases, checked by SHA-256.
@MainActor @Observable
final class RosettaRuntime {
    enum Phase: Equatable {
        case idle
        case installing(String)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    /// 0…1 while something is downloading.
    private(set) var progress: Double?
    @ObservationIgnored private var task: Task<Void, Never>?
    private(set) var isInstalled = RosettaRuntime.wineInstalled
    /// Games run with Rosetta when it is installed, unless the user picks the Linux VM.
    var preferred: Bool = UserDefaults.standard.object(forKey: "useRosetta") as? Bool ?? true {
        didSet { UserDefaults.standard.set(preferred, forKey: "useRosetta") }
    }

    /// Apple's Rosetta 2 is on this Mac.
    private(set) var hasRosetta2 = RosettaRuntime.rosettaAvailable

    var isReady: Bool { isInstalled && hasRosetta2 }

    // MARK: Layout

    nonisolated static let root = Paths.support.appending(path: "Rosetta", directoryHint: .isDirectory)
    nonisolated static var wine: URL { root.appending(path: "wine/bin/wine") }
    nonisolated static var wineserver: URL { root.appending(path: "wine/bin/wineserver") }
    nonisolated static var versionFile: URL { root.appending(path: "VERSION") }
    nonisolated static var wineInstalled: Bool { FileManager.default.isExecutableFile(atPath: wine.path) }
    nonisolated static var installedVersion: String? {
        (try? String(contentsOf: versionFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Rosetta 2 itself (Apple installs it on demand; `softwareupdate --install-rosetta`).
    /// A file check, not a test run: SwiftUI reads this while drawing, and waiting for a process
    /// there let the run loop re-enter the getter during its one-time initialisation (crash at launch).
    nonisolated static var rosettaAvailable: Bool {
        FileManager.default.fileExists(atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime")
    }

    struct Package: Sendable {
        let url: URL
        let sha256: String
        let size: Int
    }

    nonisolated static let version = "wine-staging 11.23 (Gcenx) + DXMT v0.81"
    static let winePackage = Package(
        url: URL(string: "https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.23/wine-staging-11.23-macos-x64.tar.xz")!,
        sha256: "a0ed1eb91bdb90e255c62c4ad60521ac4b7b88bbb8759775c61d8921ef5eed63", size: 228_346_412)
    static let dxmtPackage = Package(
        url: URL(string: "https://github.com/3Shain/dxmt/releases/download/v0.81/dxmt-v0.81.tar.gz")!,
        sha256: "476e59eccd974c3dc74510ea8a9d8d923684414ff1a67c3c76d919cc05eccbe3", size: 35_092_578)

    // MARK: Install

    func refresh() { wineVersion = Self.installedVersion; isInstalled = Self.wineInstalled; hasRosetta2 = Self.rosettaAvailable }
    /// As of the last `refresh()`: views ask for it often.
    private(set) var wineVersion = RosettaRuntime.installedVersion

    /// Installs Rosetta 2 with Apple's own tool. The switch accepts Apple's licence, so callers must
    /// have asked the user first (RosettaInstallButton).
    private func installRosetta2() async throws {
        phase = .installing(L("Rosetta 2 wird installiert"))
        let p = Process()
        p.executableURL = URL(filePath: "/usr/sbin/softwareupdate")
        p.arguments = ["--install-rosetta", "--agree-to-license"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            p.terminationHandler = { _ in c.resume() }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
        refresh()
        guard hasRosetta2 else { throw RosettaError.rosetta2 }
    }

    /// Starts the install in the background; `cancel` stops it.
    func startInstall() {
        guard !isBusy else { return }
        task = Task { await install() }
    }
    func cancel() { task?.cancel() }

    /// Set by the library: gets its bottles ready with the Wine that was just installed.
    @ObservationIgnored var afterInstall: (() async throws -> Void)?

    /// A newer Medium brings a newer Wine. Medium's display driver only fits the Wine it was built for.
    var needsUpdate: Bool { isInstalled && wineVersion != Self.version }

    /// Installs what is missing: Rosetta 2 first, then Wine and DXMT. Downloads both, checks them,
    /// and puts DXMT's D3D10/11 into Wine's builtin DLLs.
    private func install() async {
        guard !isBusy else { return }
        // Minutes of loading: the Mac must not fall asleep over it.
        let awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .suddenTerminationDisabled], reason: "Installing Wine")
        defer { ProcessInfo.processInfo.endActivity(awake) }
        do {
            if !hasRosetta2 { try await installRosetta2() }
            try Task.checkCancellation()
            if isInstalled && !needsUpdate { phase = .idle; return }
            Trail.step(.installs)
            let fm = FileManager.default
            // Downloads that passed their check stay until the install is done: another try goes on from there.
            let downloads = Self.root.appending(path: ".download", directoryHint: .isDirectory)
            let work = Self.root.appending(path: ".install", directoryHint: .isDirectory)
            try? fm.removeItem(at: work)
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: work) }
            let free = try? Self.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
            if let free, free < Self.neededSpace { throw RosettaError.space }

            let wineArchive = try await fetch(Self.winePackage, into: downloads, before: 0)
            let dxmtArchive = try await fetch(Self.dxmtPackage, into: downloads, before: Self.winePackage.size)

            progress = nil
            phase = .installing(L("Wird entpackt"))
            do {
                try await Self.untar(wineArchive, in: work)
                try await Self.untar(dxmtArchive, in: work)
            } catch let error as RosettaError {
                // A full disk looks like a broken archive.
                let left = try? URL(filePath: Self.root.path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
                if let left, left < 1_000_000_000 { throw RosettaError.space }
                throw error
            }
            try Task.checkCancellation()
            let wineDir = work.appending(path: "Wine Staging.app/Contents/Resources/wine")
            let dxmt = work.appending(path: "v0.81")
            guard fm.fileExists(atPath: wineDir.appending(path: "bin/wine").path),
                  fm.fileExists(atPath: dxmt.appending(path: "x86_64-unix/winemetal.so").path)
            else { throw RosettaError.layout }

            let lib = wineDir.appending(path: "lib/wine")
            for arch in ["x86_64", "i386"] {
                let dest = lib.appending(path: "\(arch)-windows")
                for dll in ["d3d11", "dxgi", "d3d10core"] {
                    try fm.moveItem(at: dest.appending(path: "\(dll).dll"), to: dest.appending(path: "\(dll).dll.wine"))
                }
                var dlls = ["d3d11", "dxgi", "d3d10core", "winemetal"]
                if arch == "x86_64" { dlls += ["nvapi64", "nvngx"] }
                for dll in dlls {
                    try fm.copyItem(at: dxmt.appending(path: "\(arch)-windows/\(dll).dll"), to: dest.appending(path: "\(dll).dll"))
                }
            }
            try fm.copyItem(at: dxmt.appending(path: "x86_64-unix/winemetal.so"),
                            to: lib.appending(path: "x86_64-unix/winemetal.so"))

            // Never under a running game or Steam.
            guard await Task.detached(operation: { Self.endWaiting() }).value else { throw RosettaError.inUse }
            let target = Self.root.appending(path: "wine", directoryHint: .isDirectory)
            // The Wine that works stays until the new one stands.
            let old = Self.root.appending(path: "wine.old", directoryHint: .isDirectory)
            if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: old); try fm.moveItem(at: target, to: old) }
            do {
                try fm.moveItem(at: wineDir, to: target)
                guard Self.installDriver(fresh: true) || Self.patchedDriver == nil else { throw RosettaError.driver }
            } catch {
                try? fm.removeItem(at: target); try? fm.moveItem(at: old, to: target)
                throw error
            }
            Self.installModeSwitch(fresh: true)
            Self.bundleLoader()
            Self.installControllerLayer()
            try Self.version.write(to: Self.versionFile, atomically: true, encoding: .utf8)   // last: only now it is installed
            try? fm.removeItem(at: old)
            try? fm.removeItem(at: downloads)
            // The first run translates Wine for this Mac (6 s against 0.8 s, one measurement) and sets
            // Windows up: better here than at the first "Spielen".
            phase = .installing(L("Windows wird vorbereitet"))
            try await afterInstall?()
            phase = .idle
        } catch is CancellationError {
            phase = .idle
        } catch {
            Reports.problem(.windows, error)
            phase = .failed(L("Windows-Unterstützung konnte nicht installiert werden: \(error.localizedDescription)"))
        }
        progress = nil
        refresh()
    }

    var isBusy: Bool { if case .installing = phase { true } else { false } }

    /// Both archives plus the unpacked Wine (909 MB on the development Mac) with room to spare.
    private static let neededSpace: Int64 = 2_500_000_000

    private func fetch(_ pkg: Package, into dir: URL, before: Int) async throws -> URL {
        let dest = dir.appending(path: pkg.url.lastPathComponent)
        let total = Double(Self.winePackage.size + Self.dxmtPackage.size)
        try Task.checkCancellation()
        phase = .installing(L("Wine und DXMT werden geladen (\(Int(total) / 1_000_000) MB)"))
        progress = Double(before) / total
        if await Self.hasChecksum(pkg.sha256, dest) { return dest }
        try Task.checkCancellation()
        let tmp = try await RuntimeDownload { done, _ in
            Task { @MainActor [weak self] in
                guard let self, self.isBusy, self.progress != nil else { return }
                let p = (Double(before) + Double(done)) / total
                if abs(p - (self.progress ?? 0)) >= 0.002 { self.progress = p }
            }
        }.run(pkg.url)
        guard await Self.hasChecksum(pkg.sha256, tmp) else {
            try? FileManager.default.removeItem(at: tmp)
            throw RosettaError.checksum(pkg.url.lastPathComponent)
        }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }

    private nonisolated static func hasChecksum(_ sum: String, _ file: URL) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
            defer { try? handle.close() }
            var hash = SHA256()
            while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty { hash.update(data: chunk) }
            return hash.finalize().map { String(format: "%02x", $0) }.joined() == sum
        }.value
    }

    private nonisolated static func untar(_ archive: URL, in dir: URL) async throws {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/tar")
        p.arguments = ["-xf", archive.path, "-C", dir.path]
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            p.terminationHandler = { $0.terminationStatus == 0 ? c.resume() : c.resume(throwing: RosettaError.untar) }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
    }

    // MARK: Running Wine

    /// D3D10/11 from DXMT (Wine's builtins after install; a bottle shared with the VM has DXVK in
    /// system32), D3D8/9 from wined3d, Steam's overlay off (it hooks D3D and breaks DXMT's swap chain).
    nonisolated static func environment(_ bottle: Bottle) -> [String: String] {
        ["WINEPREFIX": bottle.prefixURL.path,
         // Quiet except for DLLs a program needs and Wine cannot find (LogDoctor reads them).
         "WINEDEBUG": "-all,err+module",
         "WINEDLLOVERRIDES": "d3d11,dxgi,d3d10core,d3d9,d3d8=b;gameoverlayrenderer,gameoverlayrenderer64=d",
         "MVK_CONFIG_LOG_LEVEL": "0"]
            .merging(ProfileEnvironment.steamClient) { $1 }
    }

    nonisolated static func process(_ args: [String], bottle: Bottle, cwd: URL? = nil, output: FileHandle? = nil) -> Process {
        let p = Process()
        p.executableURL = wine
        p.arguments = args
        p.environment = ProcessInfo.processInfo.environment.merging(environment(bottle)) { $1 }
        if let cwd { p.currentDirectoryURL = cwd }
        let out = output ?? bottleLog(bottle) ?? FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = out
        return p
    }

    /// Wine's output for a bottle: Steam, the games it starts, installers. Started over once it passes 20 MB.
    nonisolated static func bottleLogURL(_ bottle: Bottle) -> URL { Paths.logs.appending(path: "Rosetta-\(bottle.id.uuidString).log") }

    nonisolated static func bottleLog(_ bottle: Bottle) -> FileHandle? {
        let url = bottleLogURL(bottle)
        return openLog(url, fresh: ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 20_000_000)
    }

    /// Every writer appends: programs that share a log no longer overwrite each other's lines, and
    /// emptying the file works while one still writes.
    nonisolated static func openLog(_ url: URL, fresh: Bool) -> FileHandle? {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return nil }
        if fresh { ftruncate(fd, 0) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    /// Runs one Wine command and waits for it (installers, Steam URLs).
    nonisolated static func run(_ args: [String], in bottle: Bottle, cwd: URL? = nil) async throws -> Int32 {
        try await prepareBottle(bottle)
        return try await runUnprepared(args, in: bottle, cwd: cwd)
    }

    private nonisolated static func runUnprepared(_ args: [String], in bottle: Bottle, cwd: URL? = nil) async throws -> Int32 {
        guard wineInstalled else { throw RosettaError.notInstalled }
        try FileManager.default.createDirectory(at: bottle.prefixURL, withIntermediateDirectories: true)
        let p = process(args, bottle: bottle, cwd: cwd)
        return try await withCheckedThrowingContinuation { c in
            p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
    }

    /// Bumped when `prepareBottle` gains a setting.
    nonisolated static let bottleSetupVersion = "2"

    /// One-time settings for a bottle, recorded in <prefix>/.medium-rosetta:
    /// Wine's crash dialog off. With it on, a crashing process waits in winedbg for a click on a
    /// dialog that may never show, and every process it shares locks with stops too (Steam's main
    /// loop "stalled > 15 seconds" while one of its processes sat in the debugger). Off, winedbg
    /// writes the backtrace to the log and ends only the crashed process; Steam restarts its
    /// helpers itself. Tested with a crashing program: ended after 1 s instead of hanging.
    nonisolated static func prepareBottle(_ bottle: Bottle) async throws {
        // Also after Medium updates its driver. Without one no Windows program can open a window.
        if !installDriver(), patchedDriver != nil, installedVersion == version { throw RosettaError.driver }
        installModeSwitch()
        bundleLoader()
        installControllerLayer()
        WindowsProcess.endOrphans(in: bottle)
        let stamp = bottle.prefixURL.appending(path: ".medium-rosetta")
        let done = try? String(contentsOf: stamp, encoding: .utf8)
        if done == bottleSetupVersion { return }
        // A new bottle gets the Windows version chosen for it; one that was used before 2 keeps what it has.
        if done == nil { _ = try await runUnprepared(["winecfg", "/v", bottle.windowsVersion.rawValue], in: bottle) }
        let status = try await runUnprepared(["reg", "add", #"HKCU\Software\Wine\WineDbg"#, "/v", "ShowCrashDialog",
                                              "/t", "REG_DWORD", "/d", "0", "/f"], in: bottle)
        if status == 0 { try? bottleSetupVersion.write(to: stamp, atomically: true, encoding: .utf8) }
    }

    /// Retina rendering is a registry value of the bottle; written only when it changes (off is Wine's default).
    nonisolated static func applyRetina(_ on: Bool, bottle: Bottle) async throws {
        let key = "retina-\(bottle.id.uuidString)"
        guard UserDefaults.standard.bool(forKey: key) != on else { return }
        let status = try await runUnprepared(["reg", "add", #"HKCU\Software\Wine\Mac Driver"#, "/v", "RetinaMode",
                                              "/d", on ? "y" : "n", "/f"], in: bottle)
        if status == 0 { UserDefaults.standard.set(on, forKey: key) }
    }

    /// A DLL beside this program goes before Wine's own of the same name, or no longer.
    nonisolated static func preferOwn(_ dll: String, exe: String, _ on: Bool, bottle: Bottle) async throws {
        let key = #"HKCU\Software\Wine\AppDefaults\"# + exe + #"\DllOverrides"#
        _ = try await runUnprepared(["reg"] + (on ? ["add", key, "/v", dll, "/d", "native,builtin", "/f"] : ["delete", key, "/v", dll, "/f"]), in: bottle)
    }

    /// Starts a bottle's Windows once and lets it end again.
    nonisolated static func warmUp(_ bottle: Bottle) async throws {
        try await prepareBottle(bottle)
        _ = try? await runUnprepared(["cmd", "/c", "exit"], in: bottle)
    }

    /// Starts a bottle's Windows and keeps it awake for ten minutes: a program then starts in 0.26 s instead of 0.86 s
    /// (M5, `cmd /c exit`, six runs each). The server ends by itself.
    nonisolated static func wake(_ bottle: Bottle) async {
        guard (try? await prepareBottle(bottle)) != nil else { return }
        let p = Process()
        p.executableURL = wineserver
        p.arguments = ["-p600"]
        p.environment = ProcessInfo.processInfo.environment.merging(environment(bottle)) { $1 }
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        p.waitUntilExit()   // it goes to the background at once
        _ = try? await runUnprepared(["cmd", "/c", "exit"], in: bottle)
    }

    /// Whether a program of the bottle has a window on the screen.
    nonisolated static func showsWindow(in bottle: Bottle) -> Bool {
        let pids = Set(WindowsProcess.all(in: bottle).map(\.pid))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.contains { ($0[kCGWindowOwnerPID] as? pid_t).map(pids.contains) == true && ($0[kCGWindowLayer] as? Int) == 0 }
    }

    /// Ends every Windows program of a bottle and waits until they are gone (15 s at most).
    nonisolated static func stopAllAndWait(in bottle: Bottle) async -> Bool {
        stopAll(in: bottle)
        for _ in 0..<60 {
            if WindowsProcess.all(in: bottle).isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    /// Ends every Windows program of a bottle.
    nonisolated static func stopAll(in bottle: Bottle) {
        let p = Process()
        p.executableURL = wineserver
        p.arguments = ["-k"]
        p.environment = ProcessInfo.processInfo.environment.merging(environment(bottle)) { $1 }
        try? p.run()
    }

    // MARK: Display driver

    /// Wine's x86-64 macOS driver with Medium's DXMT export (rosetta/winemac/build.sh): Gcenx's own
    /// winemac.so does not export macdrv_functions, so DXMT finds no Metal view and D3D10/11 games
    /// crash. Looked up like the Steam stand-in: in the app's resources or the developer build folder.
    nonisolated static var patchedDriver: URL? {
        [Bundle.main.url(forResource: "winemac", withExtension: "so", subdirectory: "rosetta"),
         VMLayout.devRoot?.appending(path: "build/rosetta/winemac.so")]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    nonisolated static var installedDriver: URL { root.appending(path: "wine/lib/wine/x86_64-unix/winemac.so") }

    /// Whether the driver in use holds a frame limit that can change while a game runs (patch 0005).
    nonisolated static let hasLiveLimit = (patchedDriver.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) })?.range(of: Data("/medium/limit/".utf8)) != nil
    /// Whether it can keep frames in step with the display (patch 0007).
    nonisolated static let hasStep = (patchedDriver.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) })?.range(of: Data("/medium/sync/".utf8)) != nil

    /// Puts the patched driver into the installed Wine (Gcenx's stays as winemac.so.orig). Returns
    /// false when no patched driver is available (D3D10/11 games then crash, see above).
    @discardableResult
    /// `fresh`: the right Wine was put there this moment, its version is noted only once everything stands.
    nonisolated static func installDriver(fresh: Bool = false) -> Bool {
        guard let ours = patchedDriver, wineInstalled, fresh || installedVersion == version else { return false }
        return swapIn(ours, for: installedDriver)
    }

    /// Wine's wow64cpu.dll, which checks each switch between 32-bit and 64-bit code (rosetta/winemac, patch 0006).
    /// Rosetta misses one now and then; with Wine's own file 32-bit games then crash, mostly while Direct3D 9 starts.
    nonisolated static var modeSwitch: URL? {
        [Bundle.main.url(forResource: "wow64cpu", withExtension: "dll", subdirectory: "rosetta"),
         VMLayout.devRoot?.appending(path: "build/rosetta/wow64cpu.dll")]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Wine's own stays as wow64cpu.dll.orig. Without ours everything runs as before.
    @discardableResult
    nonisolated static func installModeSwitch(fresh: Bool = false) -> Bool {
        guard let ours = modeSwitch, wineInstalled, fresh || installedVersion == version else { return false }
        return swapIn(ours, for: root.appending(path: "wine/lib/wine/x86_64-windows/wow64cpu.dll"))
    }

    /// Puts a file of ours in the place of one of Wine's and keeps the original beside it as .orig.
    nonisolated static func swapIn(_ ours: URL, for target: URL) -> Bool {
        guard let data = try? Data(contentsOf: ours) else { return false }
        let fm = FileManager.default
        let orig = target.appendingPathExtension("orig")
        if (try? Data(contentsOf: target)) == data { return true }
        if !fm.fileExists(atPath: orig.path) { try? fm.copyItem(at: target, to: orig) }
        do {
            // Complete before it takes the old one's place: a full disk must not leave Wine without a driver.
            let part = target.appendingPathExtension("part")
            try data.write(to: part)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: part.path)
            _ = try fm.replaceItemAt(target, withItemAt: part)
            return true
        } catch { return false }
    }

    // MARK: Steam

    /// Switches for the Steam client: the helper below replaces a Steam file, so Steam must not
    /// "repair" it on start.
    nonisolated static let steamArguments = ["-noverifyfiles"]

    /// Medium's steamwebhelper.exe stand-in (rosetta/steamwebhelper): Chromium's GPU process draws
    /// into another process's window, which Wine's macOS driver leaves black; the stand-in starts
    /// Steam's helper with the drawing kept in its own process.
    nonisolated static var helperWrapper: URL? {
        [Bundle.main.url(forResource: "steamwebhelper", withExtension: "exe", subdirectory: "rosetta"),
         VMLayout.devRoot?.appending(path: "build/rosetta/steamwebhelper.exe")]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Puts the stand-in in place before Steam starts; after a Steam update (Steam wrote its own
    /// helper back), the new original becomes steamwebhelper_real.exe.
    ///
    /// Which file is which goes by size, not by comparing bytes with this build's stand-in: every
    /// build of the stand-in differs, and taking an older stand-in for Steam's helper once moved it
    /// over the original (each copy then started the next). Returns false when the original is
    /// gone; Steam must then start without -noverifyfiles once to fetch it again.
    @discardableResult
    nonisolated static func prepareSteam(in bottle: Bottle) throws -> Bool {
        guard let wrapper = helperWrapper, let ours = try? Data(contentsOf: wrapper) else { throw RosettaError.noHelper }
        return try placeStandIn(ours, in: SteamLocal.steamRoot(in: bottle).appending(path: "bin/cef/cef.win64", directoryHint: .isDirectory))
    }

    /// The file work of `prepareSteam` in Steam's cef.win64 folder.
    nonisolated static func placeStandIn(_ ours: Data, in dir: URL) throws -> Bool {
        let fm = FileManager.default
        let helper = dir.appending(path: "steamwebhelper.exe"), real = dir.appending(path: "steamwebhelper_real.exe")
        guard let helperSize = fileSize(helper) else {
            // Steam has not fetched its files yet, or an earlier swap was cut off half way.
            if (fileSize(real) ?? 0) >= standInLimit { try ours.write(to: helper, options: .atomic) }
            return true
        }
        if helperSize >= standInLimit {
            // Steam's own helper (first start or after a Steam update) becomes the original.
            if fm.fileExists(atPath: real.path) { try fm.removeItem(at: real) }
            try fm.moveItem(at: helper, to: real)
        } else {
            guard (fileSize(real) ?? 0) >= standInLimit else {
                // Only stand-ins left: remove them so Steam restores its helper on the next start.
                try? fm.removeItem(at: real)
                try fm.removeItem(at: helper)
                return false
            }
            if (try? Data(contentsOf: helper)) == ours { return true }
        }
        try ours.write(to: helper, options: .atomic)   // also over an older stand-in
        return true
    }

    /// The stand-in is ~60 KB, Chromium's helper ~10 MB.
    nonisolated static let standInLimit = 2_000_000

    private nonisolated static func fileSize(_ url: URL) -> Int? {
        try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
    }

    /// Steam's switches for this start: without -noverifyfiles when its helper has to be restored, or while the
    /// client is not all there.
    nonisolated static func steamArguments(preparing bottle: Bottle) throws -> [String] {
        guard clientComplete(in: SteamLocal.steamRoot(in: bottle)) else { return [] }
        return try prepareSteam(in: bottle) ? steamArguments : []
    }

    /// Steam's installer brings only a small starter, which fetches the client itself: first a 32-bit one, then the
    /// 64-bit one. It does so because its check of the files fails. With -noverifyfiles there is no check, no
    /// download, and it stops with "Failed to load steamui.dll" (reproduced in a fresh bottle, 2026-12-24).
    nonisolated static func clientComplete(in root: URL) -> Bool {
        let there = { (path: String) in FileManager.default.fileExists(atPath: root.appending(path: path).path) }
        return there("steamui.dll") && there("package/steam_client_win64.installed")
            && (there("bin/cef/cef.win64/steamwebhelper.exe") || there("bin/cef/cef.win64/steamwebhelper_real.exe"))
    }

    /// Lets Steam fetch its client and leave again, before it ever opens a window: its own window helper stays black
    /// under Wine, so Medium's has to be in place first. Steam needs two rounds, the 32-bit client and the 64-bit one.
    nonisolated static func fetchClient(in bottle: Bottle) async throws {
        let root = SteamLocal.steamRoot(in: bottle)
        if clientComplete(in: root) {
            if updateWaits(in: root), steamStart(in: bottle) == nil { try await settleClient(["-noverifyfiles"], in: bottle) }
            return
        }
        for _ in 0..<4 where !clientComplete(in: root) {
            await endSteam(in: bottle, patience: 2)   // one that stopped with an error does nothing any more
            try await settleClient(["-forcesteamupdate"], in: bottle)
        }
        guard clientComplete(in: root) else { throw RosettaError.steamFiles }
    }

    /// An update Steam loaded in the background and puts in at its next start. It brings Steam's own helper back.
    nonisolated static func updateWaits(in root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.appending(path: "package/steam_client_win64").path)
    }

    /// One start of Steam that only sees to its own files.
    private nonisolated static func settleClient(_ switches: [String], in bottle: Bottle) async throws {
        let root = SteamLocal.steamRoot(in: bottle), log = root.appending(path: "logs/bootstrap_log.txt"), began = Date.now
        let p = process([SteamLocal.steamExe(in: bottle).path] + switches + ["-exitsteam", "-silent"], bottle: bottle, cwd: root)
        try p.run()
        repeat {
            try await Task.sleep(for: .seconds(1))
            // Steam writes its progress there all the time; silent for minutes, it hangs or waits for an answer.
            let sign = (try? FileManager.default.attributesOfItem(atPath: log.path))?[.modificationDate] as? Date ?? began
            if max(sign, began).timeIntervalSinceNow < -300 { await endSteam(in: bottle, patience: 2); throw RosettaError.steamFiles }
        } while p.isRunning || steamStart(in: bottle) != nil
    }
}

enum RosettaError: LocalizedError {
    case http(Int), checksum(String), untar, layout, notInstalled, noHelper, rosetta2, space, inUse, driver, noSteam, steamFiles

    var errorDescription: String? {
        switch self {
        case .http(let code): L("Der Server antwortete mit Status \(code).")
        case .checksum(let f): L("„\(f)“ ist beschädigt (Prüfsumme stimmt nicht). Bitte erneut versuchen.")
        case .untar: L("Das Archiv ließ sich nicht entpacken.")
        case .layout: L("Das Archiv hat einen unerwarteten Aufbau.")
        case .rosetta2: L("Rosetta 2 ließ sich nicht installieren. Prüfe die Internetverbindung und versuch es noch einmal.")
        case .notInstalled: L("Zum Spielen fehlt noch die Windows-Unterstützung. Du installierst sie in den Einstellungen unter „Windows“.")
        case .space: L("Auf deinem Mac ist zu wenig Platz frei. Die Windows-Unterstützung braucht etwa 2,5 GB.")
        case .inUse: L("Es läuft noch ein Windows-Programm. Beende es und versuch es noch einmal.")
        case .driver: L("Medium konnte seinen Bildschirmtreiber nicht in Wine einsetzen. Prüfe, ob auf deinem Mac noch Platz frei ist.")
        case .noSteam: L("Ohne Steam für Windows startet dieses Spiel nicht.")
        case .steamFiles: L("Steam konnte seine Dateien nicht laden. Prüfe die Internetverbindung und versuch es noch einmal.")
        case .noHelper: L("Medium fehlt seine Steam-Hilfsdatei (steamwebhelper.exe). Bitte Medium neu installieren.")
        }
    }
}
