import AppKit
import CryptoKit
import Foundation

/// What the newest release says about itself (`medium-update.json`), the Mac's part of it.
struct UpdateRelease: Codable, Equatable, Sendable {
    var version: String
    var size: Int64
    var sha256: String
    var minimum: String?
    /// Language code to text.
    var notes: [String: String]
    /// The same as a list; older releases only have the text.
    var news: [Point] = []

    struct Point: Codable, Equatable, Sendable, Hashable {
        var icon: String, title: String, text: String
    }

    var text: String {
        let code = Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true ? "de" : "en"
        return String((notes[code] ?? notes["en"] ?? "").prefix(4000))
    }
    var runsHere: Bool { minimum.map(RuntimeInstaller.systemIsAtLeast) ?? true }
}

/// Where updates come from. Nothing about the person or the Mac goes along.
enum UpdateSource {
    static let base = URL(string: "https://github.com/cinnamonwastaken/medium/releases/latest/download/")!
    static let manifest = base.appending(path: "medium-update.json")
    static let file = "Medium.dmg"
    static var package: URL { base.appending(path: file) }
    static let manifestLimit = 64 * 1024
    static let packageLimit: Int64 = 1 << 30

    /// https on GitHub only, also after a redirect.
    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.port == nil || url.port == 443,
              let host = url.host()?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".githubusercontent.com")
    }

    static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        r.setValue("Medium", forHTTPHeaderField: "User-Agent")
        r.setValue("*", forHTTPHeaderField: "Accept-Language")   // else the system's languages go along
        r.httpShouldHandleCookies = false
        return r
    }

    static var configuration: URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCredentialStorage = nil
        return c
    }

    /// nil: damaged, too large, another format, another file name or nothing for the Mac.
    static func decode(_ data: Data) -> UpdateRelease? {
        struct Manifest: Decodable {
            struct Item: Decodable { var icon: String; var en: [String]; var de: [String]; var `in`: [String]? }
            struct Mac: Decodable { var version: String; var file: String; var size: Int64; var sha256: String; var minimum: String? }
            var format: Int
            var notes: [String: String]?
            var news: [Item]?
            var mac: Mac
        }
        guard data.count <= manifestLimit, let m = try? JSONDecoder().decode(Manifest.self, from: data), m.format == 1,
              m.mac.file == file, m.mac.size > 0, m.mac.size <= packageLimit,
              m.mac.sha256.count == 64, m.mac.sha256.allSatisfy(\.isHexDigit),
              numbers(m.mac.version) != nil, m.mac.minimum.map({ numbers($0) != nil }) ?? true else { return nil }
        return UpdateRelease(version: m.mac.version, size: m.mac.size, sha256: m.mac.sha256.lowercased(), minimum: m.mac.minimum, notes: m.notes ?? [:],
                             news: (m.news ?? []).filter { $0.in?.contains("mac") ?? true }.prefix(8).compactMap { i in
                                 let words = german ? i.de : i.en
                                 guard words.count == 2, !words[0].isEmpty else { return nil }
                                 // It becomes a file's name: letters and dots only.
                                 let plain = i.icon.count <= 60 && i.icon.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }
                                 return .init(icon: plain ? i.icon : "sparkles", title: String(words[0].prefix(80)), text: String(words[1].prefix(300)))
                             })
    }

    private static var german: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true }

    static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        let n = parts.compactMap { p in p.allSatisfy { $0.isASCII && $0.isNumber } ? Int(p) : nil }
        return n.count == parts.count ? n : nil
    }

    /// Compared as numbers: 1.0.10 is newer than 1.0.9, 1.1 is 1.1.0.
    static func isNewer(_ version: String, than current: String) -> Bool {
        guard var a = numbers(version), var b = numbers(current) else { return false }
        while a.count < b.count { a.append(0) }
        while b.count < a.count { b.append(0) }
        return b.lexicographicallyPrecedes(a)
    }

    /// Once a day. A time in the future (the clock was changed) does not block it.
    static func isDue(_ last: Date?, every: TimeInterval = 86_400, now: Date = .now) -> Bool {
        guard let last else { return true }
        let since = now.timeIntervalSince(last)
        return since >= every || since < -3600
    }
}

enum UpdateError: LocalizedError, Equatable {
    case unreachable, damaged, wrongApp, swap, stranded(String)

    var errorDescription: String? {
        switch self {
        case .unreachable: L("Das Update ließ sich nicht laden. Medium bleibt, wie es ist.")
        case .damaged: L("Die geladene Datei ist beschädigt oder wurde verändert. Nichts wurde installiert.")
        case .wrongApp: L("Das Paket enthält nicht das versprochene Medium. Nichts wurde installiert.")
        case .swap: L("Medium ließ sich nicht ersetzen. Die bisherige Version bleibt.")
        case .stranded(let p): L("Medium ließ sich nicht ersetzen. Die bisherige Version liegt jetzt hier: \(p)")
        }
    }
}

/// Loads from GitHub: redirects stay there, and no more arrives than announced.
final class UpdateLoader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int64
    private let progress: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var task: URLSessionDataTask?
    private var data = Data()
    private var file: FileHandle?
    private var received: Int64 = 0

    private init(limit: Int64, file: FileHandle?, progress: @escaping @Sendable (Int64) -> Void) {
        self.limit = limit; self.file = file; self.progress = progress
    }

    /// The answer itself, at most `limit` bytes.
    static func data(from url: URL, limit: Int, configuration: URLSessionConfiguration = UpdateSource.configuration) async throws -> Data {
        let l = UpdateLoader(limit: Int64(limit), file: nil) { _ in }
        try await l.run(url, configuration)
        return l.data
    }

    /// Into `target`, at most `limit` bytes.
    static func load(_ url: URL, to target: URL, limit: Int64, configuration: URLSessionConfiguration = UpdateSource.configuration,
                     progress: @escaping @Sendable (Int64) -> Void) async throws {
        guard FileManager.default.createFile(atPath: target.path, contents: nil) else { throw UpdateError.unreachable }
        let handle = try FileHandle(forWritingTo: target)
        defer { try? handle.close() }
        try await UpdateLoader(limit: limit, file: handle, progress: progress).run(url, configuration)
    }

    private func run(_ url: URL, _ configuration: URLSessionConfiguration) async throws {
        guard UpdateSource.allows(url) else { throw UpdateError.unreachable }
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                let t = session.dataTask(with: UpdateSource.request(url))
                lock.withLock { continuation = c; task = t }
                t.resume()
                if Task.isCancelled { t.cancel() }
            }
        } onCancel: {
            lock.withLock { task }?.cancel()
        }
    }

    private func finish(_ error: Error?) {
        let c = lock.withLock { () -> CheckedContinuation<Void, Error>? in defer { continuation = nil }; return continuation }
        if let error { c?.resume(throwing: error) } else { c?.resume() }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url, UpdateSource.allows(url) { return completionHandler(UpdateSource.request(url)) }
        finish(UpdateError.unreachable)
        completionHandler(nil)
        task.cancel()
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.expectedContentLength <= limit else {
            finish(UpdateError.unreachable)
            return completionHandler(.cancel)
        }
        completionHandler(.allow)
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        received += Int64(chunk.count)
        guard received <= limit else { finish(UpdateError.unreachable); return dataTask.cancel() }
        if let file {
            do { try file.write(contentsOf: chunk) } catch { finish(error); return dataTask.cancel() }
            progress(received)
        } else {
            data.append(chunk)
        }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return finish(nil) }
        finish((error as? URLError)?.code == .cancelled ? CancellationError() : error)
    }
}

/// Checking the package and putting it in place.
enum UpdateInstall {
    static let identifier = "app.medium.launcher"
    /// The one file that may hold Intel code (hard rule 1, the owner's exception).
    static let intelAllowed = "Contents/Resources/rosetta/winemac.so"

    nonisolated static func verify(_ file: URL, size: Int64, sha256: String) throws {
        guard (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) == size,
              let handle = try? FileHandle(forReadingFrom: file) else { throw UpdateError.damaged }
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == sha256.lowercased() else { throw UpdateError.damaged }
    }

    nonisolated static func isArm64(_ app: URL) -> Bool {
        guard let files = FileManager.default.enumerator(atPath: app.path) else { return false }
        while let path = files.nextObject() as? String {
            guard files.fileAttributes?[.type] as? FileAttributeType == .typeRegular, path != intelAllowed else { continue }
            guard let h = try? FileHandle(forReadingFrom: app.appending(path: path)) else { return false }
            let head = (try? h.read(upToCount: 4096)) ?? Data()
            try? h.close()
            if MachO.isArm64Only(head) == false { return false }
        }
        return true
    }

    /// Medium, the promised version, whole and signed, arm64, and made for this Mac.
    nonisolated static func check(_ app: URL, version: String) throws {
        guard (try? FileManager.default.attributesOfItem(atPath: app.path)[.type] as? FileAttributeType) == .typeDirectory,
              let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == identifier,
              info["CFBundleShortVersionString"] as? String == version,
              (info["LSMinimumSystemVersion"] as? String).map(RuntimeInstaller.systemIsAtLeast) ?? true,
              run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]).ok,
              isArm64(app) else { throw UpdateError.wrongApp }
    }

    /// Attaches the image in a folder of its own, hands its Medium.app on, and detaches it in every case.
    nonisolated static func withImage<T>(_ image: URL, mountIn folder: URL, _ use: (URL) throws -> T) throws -> T {
        let point = folder.appending(path: "image", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: point, withIntermediateDirectories: true)
        defer {
            if !run("/usr/bin/hdiutil", ["detach", point.path]).ok { _ = run("/usr/bin/hdiutil", ["detach", point.path, "-force"]) }
            rmdir(point.path)   // only when empty: never deletes into an image that stayed
        }
        guard run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", point.path, image.path]).ok
        else { throw UpdateError.damaged }
        return try use(point.appending(path: "Medium.app", directoryHint: .isDirectory))
    }

    /// Copies the checked app from the image beside the running one, under a name of its own.
    nonisolated static func stage(_ image: URL, mountIn folder: URL, beside app: URL, version: String) throws -> URL {
        let copy = app.deletingLastPathComponent().appending(path: ".Medium-new-\(UUID().uuidString).app", directoryHint: .isDirectory)
        do {
            try withImage(image, mountIn: folder) { found in
                try check(found, version: version)
                guard run("/usr/bin/ditto", [found.path, copy.path]).ok else { throw UpdateError.swap }
            }
            try check(copy, version: version)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        return copy
    }

    /// The old app steps aside, the new one takes its place; if that fails the old one comes back.
    /// Returns where the old one lies now.
    nonisolated static func swap(_ app: URL, with new: URL,
                                 move: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }) throws -> URL {
        let old = app.deletingLastPathComponent().appending(path: "\(oldPrefix)\(UUID().uuidString.prefix(8)).app", directoryHint: .isDirectory)
        do { try move(app, old) } catch { throw UpdateError.swap }
        do { try move(new, app) } catch {
            do { try move(old, app) } catch { throw UpdateError.stranded(old.path) }
            throw UpdateError.swap
        }
        return old
    }

    static let oldPrefix = "Medium-previous-"

    /// Takes away what a swap left behind: only an app of that name, never the running one.
    nonisolated static func removeOld(_ old: URL, running: URL) {
        guard old.lastPathComponent.hasPrefix(oldPrefix), old.pathExtension == "app",
              old.standardizedFileURL.path != running.standardizedFileURL.path,
              old.deletingLastPathComponent().standardizedFileURL.path == running.deletingLastPathComponent().standardizedFileURL.path else { return }
        try? FileManager.default.removeItem(at: old)
    }

    /// The mount points of all attached disk images, from `hdiutil info -plist`.
    nonisolated static func imageMounts(_ plist: Data) -> [String] {
        let info = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
        return (info?["images"] as? [[String: Any]] ?? []).flatMap { $0["system-entities"] as? [[String: Any]] ?? [] }
            .compactMap { $0["mount-point"] as? String }
    }

    /// false: run from a disk image or a translocated copy, or the folder cannot be written.
    nonisolated static func canReplace(_ app: URL, mounts: [String]? = nil) -> Bool {
        let path = app.standardizedFileURL.path
        guard app.pathExtension == "app", !path.contains("/AppTranslocation/"),
              (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly != true,
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else { return false }
        let images = mounts ?? imageMounts(run("/usr/bin/hdiutil", ["info", "-plist"]).output)
        return !images.contains { path.hasPrefix($0 + "/") }
    }

    /// A small shell that outlives Medium: waits for it to end, then opens the app.
    nonisolated static func relauncher(after pid: Int32, open app: URL, with opener: String = "/usr/bin/open") -> Process {
        let p = Process()
        p.executableURL = URL(filePath: "/bin/sh")
        // Paths come in as arguments, never as part of the script.
        p.arguments = ["-c", #"n=0; while /bin/kill -0 "$1" 2>/dev/null; do n=$((n+1)); [ $n -gt 600 ] && exit 0; /bin/sleep 0.2; done; exec "$2" "$3""#,
                       "sh", String(pid), opener, app.path]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        return p
    }

    @discardableResult
    nonisolated static func run(_ tool: String, _ arguments: [String]) -> (ok: Bool, output: Data) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(filePath: tool)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (false, Data()) }
        let data = (try? out.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit()
        return (p.terminationStatus == 0, data)
    }
}

extension Preferences.Key {
    static let lookForUpdates = "lookForUpdates"
    static let updateChecked = "updateLastCheck"
    static let updateLater = "updateLater"
        static let updateLaterFor = "updateLaterFor"
    static let updateSkipped = "updateSkippedVersion"
    static let updateFound = "updateFound"
    /// The app a swap set aside, and the version that has to start before it goes.
    static let updateOld = "updateOldApp"
    static let updateOldFor = "updateOldAppFor"
}

/// Updates of Medium itself. Nothing installs without a press on "Update".
@MainActor @Observable
final class Updater {
    static let shared = Updater()

    enum Phase: Equatable {
        case idle, downloading(Double), checking, installing
        /// In place; Medium has to start anew.
        case installed
        case note(String)
        var isBusy: Bool {
            switch self { case .downloading, .checking, .installing: true; default: false }
        }
    }

    private(set) var found: UpdateRelease?
    var phase = Phase.idle
    /// The pop-up is open.
    var offering = false
    private(set) var looking = false
    /// What the last press on "Look now" said.
    private(set) var answer: String?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var reopen: (app: URL, asked: Date)?
    @ObservationIgnored private let defaults: UserDefaults
    let current: String

    init(defaults: UserDefaults = .standard, current: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0") {
        self.defaults = defaults; self.current = current
        if let data = defaults.data(forKey: Preferences.Key.updateFound), let r = try? JSONDecoder().decode(UpdateRelease.self, from: data),
           UpdateSource.isNewer(r.version, than: current) { found = r }
    }

    var looksByItself: Bool { defaults.object(forKey: Preferences.Key.lookForUpdates) as? Bool ?? true }

    /// The pop-up may come on its own: not skipped, and "Later" was at least a day ago.
    func wantsToOffer(now: Date = .now) -> Bool {
        guard let found, found.runsHere, looksByItself, phase == .idle, found.version != defaults.string(forKey: Preferences.Key.updateSkipped) else { return false }
        // "Later" was about one version: a newer one asks at once.
        if found.version != defaults.string(forKey: Preferences.Key.updateLaterFor) { return true }
        return UpdateSource.isDue(defaults.object(forKey: Preferences.Key.updateLater) as? Date, now: now)
    }

    func later() { defaults.set(Date.now, forKey: Preferences.Key.updateLater); defaults.set(found?.version, forKey: Preferences.Key.updateLaterFor); offering = false }
    func skip() { defaults.set(found?.version, forKey: Preferences.Key.updateSkipped); offering = false }

    /// The newest release, if it is newer than this Medium.
    func take(_ release: UpdateRelease?) {
        found = release.flatMap { UpdateSource.isNewer($0.version, than: current) ? $0 : nil }
        defaults.set(found.flatMap { try? JSONEncoder().encode($0) }, forKey: Preferences.Key.updateFound)
    }

    func look(byHand: Bool) async {
        guard !looking, !phase.isBusy, phase != .installed else { return }
        looking = true
        defer { looking = false }
        answer = nil
        defaults.set(Date.now, forKey: Preferences.Key.updateChecked)
        let release = (try? await UpdateLoader.data(from: UpdateSource.manifest, limit: UpdateSource.manifestLimit)).flatMap(UpdateSource.decode)
        if let release {
            take(release)
            if case .note = phase { phase = .idle }   // an update pressed meanwhile goes on
        }
        guard byHand else { return }
        if release == nil { answer = L("Gerade ließ sich nicht nach Updates suchen.") }
        else if found == nil { answer = L("Du hast die neueste Version.") }
    }

    /// Runs as long as the window does: looks at every start and every hour, and offers when nothing is in the way.
    /// `calm`: no game runs or starts. `free`: and no other pop-up, introduction or Big Picture.
    func watch(calm: @escaping () -> Bool, free: @escaping () -> Bool) async {
        // Test copies never look by themselves.
        guard ProcessInfo.processInfo.environment["MEDIUM_QUIET"] == nil, Bundle.main.bundleIdentifier == UpdateInstall.identifier else { return }
        do {
            var starts = true
            try await Task.sleep(for: .seconds(1))
            tidy()
            while true {
                if looksByItself, calm(), starts || UpdateSource.isDue(defaults.object(forKey: Preferences.Key.updateChecked) as? Date, every: 3600) { starts = false; await look(byHand: false) }
                if !offering, calm(), free(), wantsToOffer() { offering = true }
                try await Task.sleep(for: .seconds(wantsToOffer() && !offering ? 5 : 600), tolerance: .seconds(2))
            }
        } catch {}
    }

    /// Old downloads, and the app set aside once its successor has started.
    private func tidy() {
        if !phase.isBusy { try? FileManager.default.removeItem(at: Self.folder) }
        guard let old = defaults.string(forKey: Preferences.Key.updateOld), defaults.string(forKey: Preferences.Key.updateOldFor) == current else { return }
        UpdateInstall.removeOld(URL(filePath: old, directoryHint: .isDirectory), running: Bundle.main.bundleURL)
        defaults.removeObject(forKey: Preferences.Key.updateOld)
        defaults.removeObject(forKey: Preferences.Key.updateOldFor)
    }

    static var folder: URL { URL.cachesDirectory.appending(path: "app.medium.launcher/Update", directoryHint: .isDirectory) }

    /// Why not now, or nil.
    static func obstacle(_ store: LibraryStore) async -> String? {
        await store.lookAtSteam()
        if store.anyGameRunning || !store.launching.isEmpty { return L("Ein Spiel läuft noch. Aktualisiere danach.") }
        if store.isWorking || store.runtimeInstall.isBusy || store.vm.phase.isBusy || store.steamDownloads.contains(where: { $0.stage != .paused }) {
            return L("Gerade wird etwas geladen oder installiert. Aktualisiere danach.")
        }
        return nil
    }

    func update(_ store: LibraryStore) {
        guard let release = found, !phase.isBusy, phase != .installed else { return }
        phase = .downloading(0)
        Trail.step(.updates)
        work = Task {
            do {
                try await install(release, store)
            } catch is CancellationError {
                phase = .idle
            } catch {
                Reports.problem(.update, error)
                phase = .note((error as? UpdateError ?? .unreachable).localizedDescription)
            }
        }
    }

    func cancel() {
        guard case .installing = phase else { work?.cancel(); return }
    }

    private func install(_ release: UpdateRelease, _ store: LibraryStore) async throws {
        if let why = await Self.obstacle(store) { phase = .note(why); return }
        guard release.runsHere else { phase = .note(L("Medium \(release.version) braucht macOS \(release.minimum ?? "") oder neuer.")); return }
        let folder = Self.folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        var keep = false
        defer { if !keep { try? FileManager.default.removeItem(at: folder) } }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let image = folder.appending(path: UpdateSource.file)
        try await UpdateLoader.load(UpdateSource.package, to: image, limit: release.size) { got in
            let part = (Double(got) / Double(release.size) * 100).rounded() / 100
            Task { @MainActor in
                if case .downloading(let was) = Updater.shared.phase, part > was { Updater.shared.phase = .downloading(part) }
            }
        }
        phase = .checking
        let app = Bundle.main.bundleURL, version = release.version
        try await Self.background { try UpdateInstall.verify(image, size: release.size, sha256: release.sha256) }
        if await !Task.detached(operation: { UpdateInstall.canReplace(app) }).value {
            try await Self.background { try UpdateInstall.withImage(image, mountIn: folder) { try UpdateInstall.check($0, version: version) } }
            try Task.checkCancellation()
            keep = true
            NSWorkspace.shared.open(image)
            phase = .note(L("Hier kann Medium sich nicht selbst ersetzen. Beende Medium und zieh es aus dem geöffneten Fenster auf Programme."))
            return
        }
        let copy = try await Self.background { try UpdateInstall.stage(image, mountIn: folder, beside: app, version: version) }
        defer { try? FileManager.default.removeItem(at: copy) }   // gone already after a swap
        try Task.checkCancellation()
        // The download took a while: a game may have begun meanwhile.
        if let why = await Self.obstacle(store) { phase = .note(why); return }
        try Task.checkCancellation()
        phase = .installing
        let old = try UpdateInstall.swap(app, with: copy)
        defaults.set(old.path, forKey: Preferences.Key.updateOld)
        defaults.set(version, forKey: Preferences.Key.updateOldFor)
        phase = .installed
        await restart()
    }

    /// Off the main thread, and a cancel reaches it.
    private static func background<T: Sendable>(_ run: @escaping @Sendable () throws -> T) async throws -> T {
        let task = Task.detached(operation: run)
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// Quits the usual way; the new Medium opens once this one is gone.
    func restart() async {
        offering = false
        try? await Task.sleep(for: .milliseconds(700))   // macOS does not quit under an open pop-up
        reopen = (Bundle.main.bundleURL, .now)
        NSApp.terminate(nil)
    }

    /// The person stayed, or the Mac is shutting down: nothing opens again.
    func stayed() { reopen = nil }

    /// Called as Medium ends.
    func leaving() {
        // Much later it is a quit of its own, after which nobody wants Medium back.
        guard let reopen, Date.now.timeIntervalSince(reopen.asked) < 180 else { return }
        try? UpdateInstall.relauncher(after: ProcessInfo.processInfo.processIdentifier, open: reopen.app).run()
    }
}
