import CryptoKit
import Foundation

/// What `ci/build-runtime.sh` writes next to the package: the app reads it before downloading.
struct RuntimeManifest: Codable, Equatable, Sendable {
    var version: String
    var file: String
    var size: Int64
    var sha256: String
    var minimumSystemVersion: String?
}

/// Where the installed package came from (Runtime/INSTALLED.json).
struct InstalledRuntime: Codable, Equatable {
    var version: String
    var installed: Date
}

enum RuntimeInstallPhase: Equatable {
    case idle
    case checking
    case downloading(received: Int64, total: Int64)
    case verifying
    case installing
    case done(String)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing: true
        default: false
        }
    }

    var fraction: Double? {
        if case let .downloading(r, t) = self, t > 0 { return min(1, Double(r) / Double(t)) }
        return nil
    }

    var title: String {
        switch self {
        case .idle: ""
        case .checking: L("Suche nach der Laufzeit …")
        case let .downloading(r, t):
            L("\(r.formatted(.byteCount(style: .file))) von \(t.formatted(.byteCount(style: .file)))")
        case .verifying: L("Prüfe die Datei …")
        case .installing: L("Installiere …")
        case .done(let v): L("Laufzeit \(v) ist installiert.")
        case .failed(let msg): msg
        }
    }
}

enum RuntimeInstallError: LocalizedError {
    case noSource, badManifest, needsNewerSystem(String), sizeMismatch, checksum
    case notArm64(String), incomplete(String), extract, http(Int), noManifestNextToFile

    var errorDescription: String? {
        switch self {
        case .noSource: L("Für die Laufzeit ist noch keine Download-Adresse eingerichtet.")
        case .badManifest: L("Die Beschreibung der Laufzeit ist unlesbar.")
        case .needsNewerSystem(let v): L("Diese Laufzeit braucht macOS \(v) oder neuer.")
        case .sizeMismatch, .checksum: L("Die geladene Datei ist beschädigt oder wurde verändert. Nichts wurde installiert.")
        case .notArm64(let f): L("„\(f)“ ist kein reines arm64-Programm. Nichts wurde installiert.")
        case .incomplete(let c): L("Im Paket fehlt \(c). Nichts wurde installiert.")
        case .extract: L("Das Paket ließ sich nicht entpacken.")
        case .http(let code): L("Der Server antwortete mit Fehler \(code).")
        case .noManifestNextToFile: L("Neben dem Paket fehlt „manifest.json“. Ohne sie kann Medium die Datei nicht prüfen.")
        }
    }
}

enum RuntimeInstaller {
    /// manifest.json's address: set per build (Info.plist `MediumRuntimeManifestURL`, from
    /// `MEDIUM_RUNTIME_URL` in ci/build-app.sh) or per user (`defaults write app.medium.launcher
    /// runtimeManifestURL <url>`). Only https.
    static var manifestURL: URL? {
        let raw = UserDefaults.standard.string(forKey: "runtimeManifestURL")
            ?? Bundle.main.object(forInfoDictionaryKey: "MediumRuntimeManifestURL") as? String
        guard let raw, let url = URL(string: raw), url.scheme == "https" else { return nil }
        return url
    }

    static var installed: InstalledRuntime? {
        guard let data = try? Data(contentsOf: Paths.runtime.appending(path: "INSTALLED.json")) else { return nil }
        return try? JSONDecoder.iso.decode(InstalledRuntime.self, from: data)
    }

    static func fetchManifest(_ url: URL) async throws -> RuntimeManifest {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let code = (resp as? HTTPURLResponse)?.statusCode, code != 200 { throw RuntimeInstallError.http(code) }
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> RuntimeManifest {
        guard let m = try? JSONDecoder().decode(RuntimeManifest.self, from: data),
              m.size > 0, m.sha256.count == 64, !m.file.contains("/") else { throw RuntimeInstallError.badManifest }
        if let min = m.minimumSystemVersion, !systemIsAtLeast(min) { throw RuntimeInstallError.needsNewerSystem(min) }
        return m
    }

    static func systemIsAtLeast(_ version: String) -> Bool {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        let v = OperatingSystemVersion(majorVersion: parts.first ?? 0,
                                       minorVersion: parts.count > 1 ? parts[1] : 0,
                                       patchVersion: parts.count > 2 ? parts[2] : 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(v)
    }

    /// Size and SHA-256 must both match the manifest.
    nonisolated static func verify(_ file: URL, against m: RuntimeManifest) throws {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? -1
        guard size == m.size else { throw RuntimeInstallError.sizeMismatch }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        let hex = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard hex == m.sha256.lowercased() else { throw RuntimeInstallError.checksum }
    }

    /// Unpacks next to the current runtime, checks it, then swaps it in. The old runtime goes to
    /// the Trash only after the new one is complete, so a failure never leaves nothing behind.
    nonisolated static func install(_ archive: URL, version: String, into root: URL = Paths.runtime) throws {
        let fm = FileManager.default
        let parent = root.deletingLastPathComponent()
        let staging = parent.appending(path: "Runtime.new-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        var keepStaging = false
        defer { if !keepStaging { try? fm.removeItem(at: staging) } }

        let tar = Process()
        tar.executableURL = URL(filePath: "/usr/bin/tar")
        tar.arguments = ["-xf", archive.path, "-C", staging.path]
        tar.standardError = FileHandle.nullDevice
        try tar.run()
        tar.waitUntilExit()
        guard tar.terminationStatus == 0 else { throw RuntimeInstallError.extract }

        for kind in [RuntimeComponent.Kind.wine, .fex] {
            let c = RuntimeComponent(kind: kind, status: .missing)
            guard fm.fileExists(atPath: staging.appending(path: c.probe).path) else {
                throw RuntimeInstallError.incomplete(c.title)
            }
        }
        if let bad = firstNonArm64MachO(in: staging) { throw RuntimeInstallError.notArm64(bad) }

        let record = InstalledRuntime(version: version, installed: .now)
        try JSONEncoder.iso.encode(record).write(to: staging.appending(path: "INSTALLED.json"))

        if fm.fileExists(atPath: root.path) {
            try fm.trashItem(at: root, resultingItemURL: nil)
        }
        try fm.moveItem(at: staging, to: root)
        keepStaging = true
    }

    /// Hard rule 1 on the unpacked package: the relative path of the first Mach-O that is not
    /// arm64-only, or nil. Reads headers directly (thin and fat), so it needs no `lipo` per file.
    nonisolated static func firstNonArm64MachO(in dir: URL) -> String? {
        guard let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
        for case let url as URL in files {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let h = try? FileHandle(forReadingFrom: url) else { continue }
            let head = (try? h.read(upToCount: 4096)) ?? Data()
            try? h.close()
            if case .some(false) = MachO.isArm64Only(head) {
                return url.path.replacingOccurrences(of: dir.path + "/", with: "")
            }
        }
        return nil
    }
}

/// Just enough Mach-O parsing for the arm64 check.
enum MachO {
    static let arm64: UInt32 = 0x0100_000C

    /// nil = not a Mach-O; true = only arm64 slices; false = anything else (x86_64, i386, 32-bit).
    static func isArm64Only(_ d: Data) -> Bool? {
        guard d.count >= 8 else { return nil }
        func le(_ o: Int) -> UInt32 { d.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: o, as: UInt32.self)) } }
        func be(_ o: Int) -> UInt32 { d.withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: o, as: UInt32.self)) } }
        switch be(0) {
        case 0xCFFA_EDFE: return le(4) == arm64                         // thin 64-bit, little-endian
        case 0xCEFA_EDFE, 0xFEED_FACE, 0xFEED_FACF: return false         // 32-bit or big-endian
        case 0xCAFE_BABE, 0xCAFE_BABF:                                    // fat / fat64
            let n = Int(be(4)), stride = be(0) == 0xCAFE_BABF ? 32 : 20
            guard n > 0, n < 16, d.count >= 8 + n * stride else { return nil } // 0xCAFEBABE is also Java
            return (0..<n).allSatisfy { be(8 + $0 * stride) == arm64 }
        default: return nil
        }
    }
}

/// Downloads one file with progress and cancellation.
final class RuntimeDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<URL, Error>?
    private var task: URLSessionDownloadTask?
    private let progress: @Sendable (Int64, Int64) -> Void
    private let lock = NSLock()

    init(progress: @escaping @Sendable (Int64, Int64) -> Void) { self.progress = progress }

    func run(_ url: URL) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
                lock.withLock { continuation = c; task = session.downloadTask(with: url) }
                task?.resume()
                if Task.isCancelled { task?.cancel() }   // called off before there was a task
            }
        } onCancel: {
            lock.withLock { task }?.cancel()
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        let c = lock.withLock { () -> CheckedContinuation<URL, Error>? in defer { continuation = nil }; return continuation }
        c?.resume(with: result)
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let code = (downloadTask.response as? HTTPURLResponse)?.statusCode, code != 200 {
            return finish(.failure(RuntimeInstallError.http(code)))
        }
        // The file at `location` is deleted when this returns: move it somewhere we own.
        let dest = FileManager.default.temporaryDirectory.appending(path: "medium-runtime-\(UUID().uuidString)")
        do { try FileManager.default.moveItem(at: location, to: dest); finish(.success(dest)) }
        catch { finish(.failure(error)) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        s.finishTasksAndInvalidate()
        if let error { finish(.failure((error as? URLError)?.code == .cancelled ? CancellationError() : error)) }
    }
}

extension JSONDecoder {
    static let iso: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
extension JSONEncoder {
    static let iso: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}
