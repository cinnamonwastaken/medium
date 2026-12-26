import AppKit
import CryptoKit
import Foundation
import Observation

enum VMError: LocalizedError {
    case toolsMissing([String])
    case download(String)
    case checksum
    case command(String, Int32, String)
    case noSSH
    case notSetUp
    case pathOutsideBottles(String)
    case translated(String)
    case setupFailed(String)

    var errorDescription: String? {
        switch self {
        case .toolsMissing(let t): L("Für die Linux-VM fehlt noch: \(t.joined(separator: ", ")).")
        case .download(let m): L("Linux konnte nicht geladen werden: \(m)")
        case .checksum: L("Die geladene Linux-Datei ist beschädigt (Prüfsumme stimmt nicht). Bitte erneut versuchen.")
        case .command(let what, let status, let out):
            L("\(what) ist fehlgeschlagen (Status \(status)).") + (out.isEmpty ? "" : "\n\(out.suffix(400))")
        case .noSSH: L("Die Linux-VM antwortet nicht. Details stehen in ~/Library/Application Support/Medium/VM/console.log.")
        case .notSetUp: L("Die Linux-VM ist noch nicht eingerichtet. Du findest sie in den Einstellungen unter „Windows“.")
        case .pathOutsideBottles(let p): L("„\(p)“ liegt außerhalb der Flaschen. In der Linux-VM sind nur Dateien in Flaschen sichtbar.")
        case .translated(let p): L("\(p) lief unter Rosetta und wurde beendet.")
        case .setupFailed(let m): m
        }
    }
}

/// The Linux VM that runs Windows games on Path B (libkrun + FEX + Wine, see CLAUDE.md):
/// one-time setup, start with a window on demand, Wine commands over SSH, stop on quit.
@MainActor @Observable
final class VMManager {
    enum Phase: Equatable {
        case notSetUp
        case settingUp(step: String, fraction: Double?)
        case stopped
        case starting
        case running
        case stopping
        case failed(String)

        var isBusy: Bool {
            switch self { case .settingUp, .starting, .stopping: true; default: false }
        }
    }

    private(set) var phase: Phase
    let layout = VMLayout()
    private var vmProcess: Process?
    private var gvproxyProcess: Process?
    private var setupTask: Task<Void, Never>?
    private var startTask: Task<Void, Error>?

    init() {
        phase = VMLayout().isSetUp ? .stopped : .notSetUp
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.terminateNow() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning else { return }
                Task { await self.syncClock() }
            }
        }
    }

    var isSetUp: Bool { layout.isSetUp }
    var isRunning: Bool { phase == .running }
    /// The bar on top asks each time it is drawn, and every answer looks for a dozen files.
    var missingTools: [String] {
        if let m = missing, m.at.timeIntervalSinceNow > -3 { return m.list }
        let list = layout.missingTools(chip: SystemInfo.chip)
        missing = (.now, list)
        return list
    }
    @ObservationIgnored private var missing: (at: Date, list: [String])?
    var tools: [VMTool] { layout.tools(chip: SystemInfo.chip) }

    // MARK: Setup

    func setUp() {
        guard setupTask == nil, !phase.isBusy else { return }
        setupTask = Task {
            defer { setupTask = nil }
            do {
                try await runSetup()
                phase = .stopped
            } catch is CancellationError {
                await shutDown()
                phase = layout.isSetUp ? .stopped : .notSetUp
            } catch {
                await shutDown()
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func cancelSetUp() { setupTask?.cancel() }

    /// Sets the VM up if it is not yet (starting the setup or joining a running one) and waits.
    func ensureSetUp() async throws {
        if layout.isSetUp { return }
        if setupTask == nil { setUp() }
        await setupTask?.value
        if case .failed(let msg) = phase { throw VMError.setupFailed(msg) }
        guard layout.isSetUp else { throw CancellationError() }
    }

    private func runSetup() async throws {
        let missing = missingTools
        guard missing.isEmpty else { throw VMError.toolsMissing(missing) }
        let fm = FileManager.default
        try fm.createDirectory(at: layout.dir, withIntermediateDirectories: true)
        try? fm.removeItem(at: layout.setupDone)

        // 1. Fedora Cloud image (a copy from this repo's build/vm when there is one)
        let base = layout.dir.appending(path: VMLayout.imageName)
        if !fm.fileExists(atPath: base.path) {
            if let dev = VMLayout.devRoot?.appending(path: "build/vm/\(VMLayout.imageName)"), fm.fileExists(atPath: dev.path) {
                phase = .settingUp(step: L("Linux wird kopiert"), fraction: nil)
                try fm.copyItem(at: dev, to: base)
            } else {
                phase = .settingUp(step: L("Linux wird geladen"), fraction: 0)
                let download = RuntimeDownload { [weak self] received, total in
                    let t = total > 0 ? total : VMLayout.imageSize
                    Task { @MainActor in
                        guard let self, case .settingUp = self.phase else { return }
                        let text = L("Linux wird geladen · \(received.formatted(.byteCount(style: .file))) von \(t.formatted(.byteCount(style: .file)))")
                        self.phase = .settingUp(step: text, fraction: Double(received) / Double(t))
                    }
                }
                let file: URL
                do { file = try await download.run(VMLayout.imageURL) }
                catch is CancellationError { throw CancellationError() }
                catch { throw VMError.download(error.localizedDescription) }
                try fm.moveItem(at: file, to: base)
            }
        }
        phase = .settingUp(step: L("Linux wird geprüft"), fraction: nil)
        let ok = try await Task.detached(priority: .userInitiated) { try Self.sha256(base) == VMLayout.imageSHA256 }.value
        guard ok else { try? fm.removeItem(at: base); throw VMError.checksum }
        try Task.checkCancellation()

        // 2. Disk (grows on demand up to 40 GB), SSH key, cloud-init seed
        phase = .settingUp(step: L("Virtuelle Festplatte wird angelegt"), fraction: nil)
        try? fm.removeItem(at: layout.disk)
        try fm.copyItem(at: base, to: layout.disk)
        try await Self.run(layout.qemuImg!, ["resize", "-q", layout.disk.path, "40G"], what: L("Festplatte vergrößern"))
        if !fm.fileExists(atPath: layout.key.path) {
            try await Self.run(URL(filePath: "/usr/bin/ssh-keygen"),
                               ["-q", "-t", "ed25519", "-N", "", "-C", "medium-vm", "-f", layout.key.path], what: L("SSH-Schlüssel"))
        }
        try await makeSeed()

        // 3. First boot without a window, then the guest setup over SSH
        phase = .settingUp(step: L("Linux startet zum ersten Mal"), fraction: nil)
        try await boot(window: false)
        phase = .settingUp(step: L("Linux richtet sich ein"), fraction: nil)
        _ = try await ssh("sudo cloud-init status --wait >/dev/null 2>&1; true", what: "cloud-init")
        try await runGuestSetup()
        try Task.checkCancellation()
        phase = .settingUp(step: L("Linux wird beendet"), fraction: 1)
        await shutDown()
        try VMLayout.setupVersion.write(to: layout.setupDone, atomically: true, encoding: .utf8)
    }

    /// Runs vm/guest/setup.sh in the guest (safe to repeat; already installed parts are skipped).
    /// Shows its "@@STEP n/total text" lines as setup progress.
    private func runGuestSetup() async throws {
        let script = try layout.guestSetupInput()
        _ = try await ssh("MEDIUM_KEYMAP=\(Self.xkbLayout()) bash -s", input: script, what: L("Einrichtung der Linux-VM")) { [weak self] line in
            guard line.hasPrefix("@@STEP ") else { return }
            let parts = line.dropFirst(7).split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { return }
            let nums = parts[0].split(separator: "/").compactMap { Double($0) }
            let fraction = nums.count == 2 && nums[1] > 0 ? (nums[0] - 1) / nums[1] : nil
            Task { @MainActor in self?.phase = .settingUp(step: Self.translatedStep(String(parts[1])), fraction: fraction) }
        }
    }

    /// setup.sh names its steps in German; the translations sit in the same table as the app's texts.
    private nonisolated static func translatedStep(_ text: String) -> String {
        Bundle.main.localizedString(forKey: text, value: text, table: nil)
    }

    private func makeSeed() async throws {
        let fm = FileManager.default
        let dir = layout.dir.appending(path: "seed", directoryHint: .isDirectory)
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let pub = try String(contentsOf: layout.key.appendingPathExtension("pub"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        try "instance-id: medium-\(UUID().uuidString.prefix(8))\nlocal-hostname: medium\n"
            .write(to: dir.appending(path: "meta-data"), atomically: true, encoding: .utf8)
        try """
        #cloud-config
        users:
          - name: medium
            sudo: ALL=(ALL) NOPASSWD:ALL
            shell: /bin/bash
            ssh_authorized_keys: ["\(pub)"]
        growpart: { mode: auto, devices: ["/"] }
        """.write(to: dir.appending(path: "user-data"), atomically: true, encoding: .utf8)
        try? fm.removeItem(at: layout.seed)
        try await Self.run(URL(filePath: "/usr/bin/hdiutil"),
                           ["makehybrid", "-quiet", "-iso", "-joliet", "-default-volume-name", "cidata", "-o", layout.seed.path, dir.path],
                           what: L("Startdaten für Linux"))
    }

    // MARK: Start and stop

    /// Starts the VM with its window if it is not running, and waits until it accepts commands.
    func ensureRunning() async throws {
        if phase == .running, vmProcess?.isRunning == true { return await syncClock() }
        try await ensureSetUp()
        if let startTask { return try await startTask.value }
        let task = Task { () throws -> Void in
            phase = .starting
            do {
                try await boot(window: true)
                // A VM set up by an older Medium gets the current guest scripts (fixes ship this way).
                if !layout.isCurrent {
                    phase = .settingUp(step: L("Linux wird aktualisiert"), fraction: nil)
                    try await runGuestSetup()
                    try VMLayout.setupVersion.write(to: layout.setupDone, atomically: true, encoding: .utf8)
                }
                phase = .running
                await syncClock()
            } catch {
                await shutDown()
                phase = .failed(error.localizedDescription)
                throw error
            }
        }
        startTask = task
        defer { startTask = nil }
        try await task.value
    }

    /// Starts gvproxy (network + SSH port) and waits for its socket. A gvproxy from a VM that is still
    /// shutting down can hold the port for a moment, so it tries a few times and logs to gvproxy.log.
    private func startNetwork() async throws {
        let fm = FileManager.default
        let log = layout.dir.appending(path: "gvproxy.log")
        for attempt in 1...5 {
            try? fm.removeItem(at: layout.socket)
            fm.createFile(atPath: log.path, contents: nil)
            let gv = Process()
            gv.executableURL = layout.gvproxy
            gv.arguments = ["-listen-vfkit", "unixgram://" + layout.socket.path, "-ssh-port", String(layout.sshPort)]
            gv.standardOutput = FileHandle.nullDevice
            gv.standardError = try? FileHandle(forWritingTo: log)
            try gv.run()
            gvproxyProcess = gv
            try assertNative(gv, "gvproxy")
            for _ in 0..<50 where gv.isRunning && !fm.fileExists(atPath: layout.socket.path) {
                try await Task.sleep(for: .milliseconds(100))
            }
            if gv.isRunning, fm.fileExists(atPath: layout.socket.path) { return }
            gv.terminate()
            if attempt < 5 { try await Task.sleep(for: .seconds(2)) }
        }
        let why = (try? String(contentsOf: log, encoding: .utf8))?.split(separator: "\n").last.map(String.init) ?? ""
        throw VMError.setupFailed(L("Das Netzwerk der Linux-VM (gvproxy) startet nicht. \(why)"))
    }

    private func boot(window: Bool) async throws {
        let missing = missingTools
        guard missing.isEmpty else { throw VMError.toolsMissing(missing) }
        let fm = FileManager.default
        try fm.createDirectory(at: Paths.bottles, withIntermediateDirectories: true)
        await stopLeftovers()
        try await startNetwork()

        let mem = ProcessInfo.processInfo.physicalMemory / 1_048_576
        let cpus = max(2, min(8, ProcessInfo.processInfo.activeProcessorCount - 2))
        var args = ["--firmware", layout.firmware!.path, "--disk", layout.disk.path, "--disk", layout.seed.path,
                    "--net", layout.socket.path, "--console", layout.console.path,
                    "--cpus", String(cpus), "--memory", String(mem >= 16_384 ? 8192 : 4096)]
        if window {
            args += ["--share", "bottles=" + Paths.bottles.path, "--title", "Medium", "--width", "1600", "--height", "900"]
        } else {
            args += ["--headless", "yes"]
        }
        let vm = Process()
        vm.executableURL = layout.vmBinary
        vm.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["DYLD_LIBRARY_PATH"] = layout.vulkanLoaderDir!.path
        env["VK_DRIVER_FILES"] = layout.vulkanICD(chip: SystemInfo.chip)!.path
        vm.environment = env
        fm.createFile(atPath: layout.log.path, contents: nil)
        let log = try FileHandle(forWritingTo: layout.log)
        vm.standardOutput = log
        vm.standardError = log
        vm.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.vmEnded() }
        }
        try vm.run()
        vmProcess = vm
        try assertNative(vm, "medium-vm")

        // Wait for SSH (a cold boot takes 10-20 s; the first boot with cloud-init longer)
        for _ in 0..<90 {
            try Task.checkCancellation()
            guard vm.isRunning else { throw VMError.noSSH }
            if (try? await ssh("true", what: "SSH", timeout: 5)) != nil { return }
            try await Task.sleep(for: .seconds(2))
        }
        throw VMError.noSSH
    }

    /// Hard rule 1: every process we spawn must be native.
    private func assertNative(_ p: Process, _ name: String) throws {
        if SystemInfo.isTranslated(pid: p.processIdentifier) == true {
            p.terminate()
            throw VMError.translated(name)
        }
    }

    private func vmEnded() {
        vmProcess = nil
        gvproxyProcess?.terminate()
        gvproxyProcess = nil
        if phase == .running || phase == .stopping { phase = .stopped }
    }

    /// Powers the guest off (SIGTERM makes medium-vm do that) and waits up to 30 s.
    func shutDown() async {
        guard let vm = vmProcess, vm.isRunning else { vmEnded(); return }
        if phase == .running { phase = .stopping }
        vm.terminate()
        for _ in 0..<60 where vm.isRunning { try? await Task.sleep(for: .milliseconds(500)) }
        vmEnded()
    }

    func stop() { Task { await shutDown() } }

    /// On quit: ask the guest to power off; medium-vm exits by itself once it has.
    private func terminateNow() {
        vmProcess?.terminate()
        gvproxyProcess?.terminate()   // else it outlives Medium and blocks the SSH port next time
    }

    /// Stops leftovers of an earlier Medium run (crash, force quit) that still use our files:
    /// a second medium-vm on the same disk would corrupt it, a gvproxy holds the SSH port.
    private func stopLeftovers() async {
        for pattern in [layout.disk.path, "unixgram://" + layout.socket.path] {
            let pg = Process()
            pg.executableURL = URL(filePath: "/usr/bin/pgrep")
            pg.arguments = ["-f", pattern]
            let out = (try? await Self.capture(pg, input: nil, what: "pgrep", timeout: 5, onLine: nil)) ?? ""
            let pids = out.split(whereSeparator: \.isNewline).compactMap { pid_t($0) }
                .filter { $0 != vmProcess?.processIdentifier && $0 != gvproxyProcess?.processIdentifier }
            for pid in pids { kill(pid, SIGTERM) }
            for _ in 0..<60 where pids.contains(where: { kill($0, 0) == 0 }) {
                try? await Task.sleep(for: .milliseconds(500))
            }
            for pid in pids where kill(pid, 0) == 0 { kill(pid, SIGKILL) }
        }
    }

    // MARK: Commands in the guest

    private var sshBase: [String] {
        ["-i", layout.key.path, "-p", String(layout.sshPort), "-o", "StrictHostKeyChecking=no",
         "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=5",
         "-o", "ServerAliveInterval=10", "medium@127.0.0.1"]
    }

    /// Runs a shell command in the guest and returns its output; throws on a non-zero status.
    @discardableResult
    func ssh(_ command: String, input: Data? = nil, what: String, timeout: Double? = nil,
             onLine: (@Sendable (String) -> Void)? = nil) async throws -> String {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/ssh")
        p.arguments = sshBase + [command]
        return try await Self.capture(p, input: input, what: what, timeout: timeout, onLine: onLine)
    }

    /// Starts a long-running command in the guest (a game). The returned process ends with it.
    func spawn(_ command: String, log: URL) throws -> Process {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/ssh")
        p.arguments = sshBase + [command]
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let h = try FileHandle(forWritingTo: log)
        p.standardOutput = h
        p.standardError = h
        p.standardInput = FileHandle.nullDevice
        try p.run()
        return p
    }

    /// Sets the guest clock from the Mac's. It falls behind while the Mac sleeps (seen: 8 h), and with a
    /// wrong clock Steam rejects every certificate ("Something went wrong", no downloads, no store).
    func syncClock() async {
        _ = try? await ssh("medium-clock \(Int(Date().timeIntervalSince1970))", what: L("Uhrzeit abgleichen"), timeout: 10)
    }

    // MARK: Wine in the guest

    /// A shell command line that runs `args` with Wine in a bottle (paths in the bottles folder are
    /// translated to the guest's /mnt/bottles).
    /// `tool` is the guest command: medium-wine, or medium-steam for the Windows Steam client (restarts it
    /// when its UI does not come up).
    nonisolated static func wineCommand(_ args: [String], bottle: Bottle, cwd: URL? = nil, env: [String: String] = [:],
                                        tool: String = "medium-wine") throws -> String {
        var parts = env.sorted { $0.key < $1.key }.map { "\($0.key)=\(shellQuote($0.value))" }
        if let cwd {
            guard let g = VMLayout.guestPath(cwd) else { throw VMError.pathOutsideBottles(cwd.path) }
            parts.append("MEDIUM_CWD=\(shellQuote(g))")
        }
        parts += [tool, shellQuote(VMLayout.guestPrefix(bottle))]
        for a in args {
            // A Mac path has at least two components; "/S" or "/silent" are Windows switches.
            if a.hasPrefix("/"), a.dropFirst().contains("/") {
                guard let g = VMLayout.guestPath(URL(filePath: a)) else { throw VMError.pathOutsideBottles(a) }
                parts.append(shellQuote(g))
            } else {
                parts.append(shellQuote(a))
            }
        }
        return parts.joined(separator: " ")
    }

    /// Creates the bottle's Wine prefix in the guest when it has none yet.
    func prepare(_ bottle: Bottle) async throws {
        // Also repairs bottles whose 32-bit system folder stayed empty (older medium-wineboot).
        let p = bottle.prefixURL
        guard !FileManager.default.fileExists(atPath: p.appending(path: "system.reg").path)
                || !FileManager.default.fileExists(atPath: p.appending(path: "drive_c/windows/syswow64/kernel32.dll").path)
        else { return }
        try FileManager.default.createDirectory(at: bottle.prefixURL, withIntermediateDirectories: true)
        try await ssh("medium-wineboot \(Self.shellQuote(VMLayout.guestPrefix(bottle))) \(bottle.windowsVersion.rawValue)",
                      what: L("Flasche einrichten"))
    }

    /// Runs one Wine command in a bottle and waits for it (installers, setup).
    func runWine(_ args: [String], in bottle: Bottle, tool: String = "medium-wine") async throws -> Int32 {
        try await ensureRunning()
        try await prepare(bottle)
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/ssh")
        p.arguments = sshBase + [try Self.wineCommand(args, bottle: bottle, tool: tool)]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        return try await withCheckedThrowingContinuation { c in
            p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
    }

    /// Ends every Windows program of a bottle.
    func stopPrograms(in bottle: Bottle) {
        Task { try? await ssh("medium-stop \(Self.shellQuote(VMLayout.guestPrefix(bottle)))", what: L("Beenden"), timeout: 15) }
    }

    // MARK: Helpers

    nonisolated static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The Mac's keyboard layout as an xkb layout name for the guest desktop.
    static func xkbLayout() -> String {
        let id = (UserDefaults(suiteName: "com.apple.HIToolbox")?
            .array(forKey: "AppleSelectedInputSources") as? [[String: Any]])?
            .compactMap { $0["KeyboardLayout Name"] as? String }.first?.lowercased() ?? ""
        let map = ["german": "de", "swiss german": "ch", "austrian": "at", "french": "fr", "british": "gb",
                   "spanish": "es", "italian": "it", "dutch": "nl", "swedish": "se", "norwegian": "no",
                   "danish": "dk", "finnish": "fi", "polish": "pl", "portuguese": "pt"]
        return map.first { id.hasPrefix($0.key) }?.value ?? "us"
    }

    nonisolated static func sha256(_ url: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var hasher = SHA256()
        while let chunk = try h.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    static func run(_ exe: URL, _ args: [String], what: String) async throws -> String {
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        return try await capture(p, input: nil, what: what, timeout: nil, onLine: nil)
    }

    /// Runs a process, collects stdout+stderr, feeds `input` on stdin, throws on a non-zero status.
    /// Cancelling the task terminates the process.
    static func capture(_ p: Process, input: Data?, what: String, timeout: Double?,
                        onLine: (@Sendable (String) -> Void)?) async throws -> String {
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        let inPipe = Pipe()
        p.standardInput = input == nil ? FileHandle.nullDevice : inPipe
        let collected = OutputCollector(onLine: onLine)
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if !d.isEmpty { collected.append(d) }
        }
        try Task.checkCancellation()
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
                do { try p.run() } catch { c.resume(throwing: error); return }
                if let input {
                    DispatchQueue.global().async {
                        // When the other end is gone this is an error to pass over, not the end of Medium.
                        _ = fcntl(inPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                        try? inPipe.fileHandleForWriting.write(contentsOf: input)
                        try? inPipe.fileHandleForWriting.close()
                    }
                }
                if let timeout {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
                }
            }
        } onCancel: {
            if p.isRunning { p.terminate() }   // ending one that never started raises an exception
        }
        out.fileHandleForReading.readabilityHandler = nil
        if let rest = try? out.fileHandleForReading.readToEnd() { collected.append(rest) }
        try Task.checkCancellation()
        let text = collected.text
        guard status == 0 else { throw VMError.command(what, status, text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return text
    }
}

/// Thread-safe output buffer that also reports whole lines.
private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var pending = ""
    private let onLine: (@Sendable (String) -> Void)?
    init(onLine: (@Sendable (String) -> Void)?) { self.onLine = onLine }

    func append(_ d: Data) {
        let lines: [String] = lock.withLock {
            data.append(d)
            guard onLine != nil else { return [] }
            pending += String(decoding: d, as: UTF8.self)
            var parts = pending.components(separatedBy: "\n")
            pending = parts.removeLast()
            return parts
        }
        lines.forEach { onLine?($0) }
    }

    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
}
