import CryptoKit
import Foundation
import Testing
@testable import Medium

private let hex = String(repeating: "a", count: 64)

private func manifest(format: Int = 1, version: String = "1.0.4", file: String = "Medium.dmg", size: Int64 = 100, sha: String = hex, extra: String = "") -> Data {
    Data(#"{"format":\#(format),"notes":{"en":"new","de":"neu"},"mac":{"version":"\#(version)","file":"\#(file)","size":\#(size),"sha256":"\#(sha)","minimum":"27.0"}\#(extra)}"#.utf8)
}

private func temporaryFolder() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appending(path: "upd-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func text(_ u: URL) -> String? { try? String(contentsOf: u.appending(path: "mark"), encoding: .utf8) }

private func folder(_ u: URL, mark: String) throws {
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    try Data(mark.utf8).write(to: u.appending(path: "mark"))
}

/// Answers requests without a network.
private final class Stub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let size = url.lastPathComponent == "large" ? 70_000 : 10
        let status = url.lastPathComponent == "missing" ? 404 : 200
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(repeating: 1, count: size))
        client?.urlProtocolDidFinishLoading(self)
    }
    static var configuration: URLSessionConfiguration {
        let c = UpdateSource.configuration; c.protocolClasses = [Stub.self]; return c
    }
}

@Suite struct UpdateTests {
    @Test func versionsAreNumbers() {
        #expect(UpdateSource.isNewer("1.0.10", than: "1.0.9"))
        #expect(UpdateSource.isNewer("1.1", than: "1.0.9"))
        #expect(!UpdateSource.isNewer("1.0.3", than: "1.0.3"))
        #expect(!UpdateSource.isNewer("1.1.0", than: "1.1"))
        #expect(!UpdateSource.isNewer("1.0.2", than: "1.0.3"))
        #expect(!UpdateSource.isNewer("2.0-beta", than: "1.0"))
        #expect(!UpdateSource.isNewer("", than: "1.0"))
    }

    @Test func newsComeAsAList() {
        let r = UpdateSource.decode(manifest(extra: #","news":[{"icon":"flag","en":["A","One."],"de":["B","Eins."],"in":["mac","windows","android"]},{"icon":"star","en":["Mac","x"],"de":["Mac","x"],"in":["mac"]},{"icon":"../x","en":["C","y"],"de":["D","z"]},{"icon":"bolt","en":["only one"],"de":["E","z"]}]"#))
        #expect(r?.news.count == 3 && r?.news.first?.icon == "flag" && r?.news.last?.icon == "sparkles")
        #expect(UpdateSource.decode(manifest())?.news == [])
        #expect(UpdateSource.decode(manifest(extra: #","news":[{"icon":"flag","en":["A","B"],"de":["A","B"],"in":["windows"]}]"#))?.news == [])
    }

    @Test func manifestIsReadStrictly() {
        let r = UpdateSource.decode(manifest(extra: #","windows":{"anything":1}"#))
        #expect(r?.version == "1.0.4" && r?.size == 100 && r?.sha256 == hex && r?.minimum == "27.0")
        #expect(UpdateSource.decode(Data("{".utf8)) == nil)
        #expect(UpdateSource.decode(Data("<html>".utf8)) == nil)
        #expect(UpdateSource.decode(manifest(format: 2)) == nil)
        #expect(UpdateSource.decode(manifest(file: "Other.dmg")) == nil)
        #expect(UpdateSource.decode(manifest(file: "../Medium.dmg")) == nil)
        #expect(UpdateSource.decode(manifest(version: "1.x")) == nil)
        #expect(UpdateSource.decode(manifest(size: 0)) == nil)
        #expect(UpdateSource.decode(manifest(size: (1 << 30) + 1)) == nil)
        #expect(UpdateSource.decode(manifest(sha: "abc")) == nil)
        #expect(UpdateSource.decode(manifest(sha: String(repeating: "z", count: 64))) == nil)
        #expect(UpdateSource.decode(manifest(extra: #","pad":"\#(String(repeating: "x", count: 65_536))""#)) == nil)
    }

    @Test func onlyGitHubOverHTTPS() {
        func ok(_ s: String) -> Bool { UpdateSource.allows(URL(string: s)!) }
        #expect(ok(UpdateSource.manifest.absoluteString) && ok(UpdateSource.package.absoluteString))
        #expect(ok("https://objects.githubusercontent.com/x"))
        #expect(!ok("http://github.com/x"))
        #expect(!ok("https://github.com.evil.example/x"))
        #expect(!ok("https://evilgithubusercontent.com/x"))
        #expect(!ok("https://someone@github.com/x"))
        #expect(!ok("https://github.com:8443/x"))
        let r = UpdateSource.request(UpdateSource.manifest)
        #expect(r.value(forHTTPHeaderField: "User-Agent") == "Medium")
        #expect(r.url?.query() == nil)
    }

    @Test func loaderKeepsItsLimits() async throws {
        let base = URL(string: "https://github.com/x/")!
        #expect(try await UpdateLoader.data(from: base.appending(path: "ok"), limit: 65_536, configuration: Stub.configuration).count == 10)
        for path in ["large", "missing"] {
            await #expect(throws: (any Error).self) { try await UpdateLoader.data(from: base.appending(path: path), limit: 65_536, configuration: Stub.configuration) }
        }
        await #expect(throws: (any Error).self) { try await UpdateLoader.data(from: URL(string: "https://example.org/ok")!, limit: 100, configuration: Stub.configuration) }
    }

    @Test func checksum() throws {
        let dir = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "f"), data = Data("Medium".utf8)
        try data.write(to: file)
        let sum = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try UpdateInstall.verify(file, size: 6, sha256: sum.uppercased())
        #expect(throws: UpdateError.damaged) { try UpdateInstall.verify(file, size: 7, sha256: sum) }
        #expect(throws: UpdateError.damaged) { try UpdateInstall.verify(file, size: 6, sha256: hex) }
        #expect(throws: UpdateError.damaged) { try UpdateInstall.verify(dir.appending(path: "none"), size: 6, sha256: sum) }
    }

    @Test func onceADayLaterAndSkip() async {
        let now = Date.now
        #expect(UpdateSource.isDue(nil, now: now))
        #expect(!UpdateSource.isDue(now.addingTimeInterval(-3600), now: now))
        #expect(UpdateSource.isDue(now.addingTimeInterval(-86_401), now: now))
        #expect(UpdateSource.isDue(now.addingTimeInterval(-3601), every: 3600, now: now) && !UpdateSource.isDue(now.addingTimeInterval(-3000), every: 3600, now: now))
        #expect(UpdateSource.isDue(now.addingTimeInterval(90_000), now: now))
        let name = "upd-\(UUID().uuidString)"
        await MainActor.run {
            let d = UserDefaults(suiteName: name)!
            defer { d.removePersistentDomain(forName: name) }
            var release = UpdateSource.decode(manifest())!
            release.minimum = nil
            let u = Updater(defaults: d, current: "1.0.3")
            u.take(release)
            #expect(u.wantsToOffer())
            #expect(Updater(defaults: d, current: "1.0.3").found == release)   // kept over a restart
            #expect(Updater(defaults: d, current: "1.0.4").found == nil)
            u.later()
            #expect(!u.wantsToOffer() && u.wantsToOffer(now: now.addingTimeInterval(90_000)))
            var next = release; next.version = "1.0.9"
            u.take(next)
            #expect(u.wantsToOffer())   // "Later" was about the other one
            u.take(release)
            d.removeObject(forKey: Preferences.Key.updateLater)
            u.skip()
            #expect(!u.wantsToOffer() && u.found != nil)
            release.version = "1.0.5"
            u.take(release)
            #expect(u.wantsToOffer())
            d.set(false, forKey: Preferences.Key.lookForUpdates)
            #expect(!u.wantsToOffer())
            release.version = "1.0.2"
            u.take(release)
            #expect(u.found == nil)
        }
    }

    @Test func swapAndGoingBack() throws {
        let dir = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appending(path: "Medium.app"), new = dir.appending(path: ".new.app")
        try folder(app, mark: "old"); try folder(new, mark: "new")
        struct Broken: Error {}
        // The second step fails: the old one comes back.
        var calls = 0
        #expect(throws: UpdateError.swap) {
            try UpdateInstall.swap(app, with: new) { a, b in
                calls += 1
                if calls == 2 { throw Broken() }
                try FileManager.default.moveItem(at: a, to: b)
            }
        }
        #expect(text(app) == "old" && text(new) == "new" && calls == 3)
        // The first step fails: nothing moved.
        #expect(throws: UpdateError.swap) { try UpdateInstall.swap(app, with: new) { _, _ in throw Broken() } }
        #expect(text(app) == "old")
        let old = try UpdateInstall.swap(app, with: new)
        #expect(text(app) == "new" && text(old) == "old")
        UpdateInstall.removeOld(app, running: app)
        #expect(text(app) == "new")
        UpdateInstall.removeOld(old, running: app)
        #expect(text(old) == nil && text(app) == "new")
    }

    @Test func whereNothingIsSwapped() throws {
        let dir = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appending(path: "Medium.app")
        try folder(app, mark: "old")
        #expect(UpdateInstall.canReplace(app, mounts: []))
        #expect(!UpdateInstall.canReplace(app, mounts: [dir.standardizedFileURL.path]))
        #expect(!UpdateInstall.canReplace(URL(filePath: "/private/var/x/AppTranslocation/1/d/Medium.app"), mounts: []))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        #expect(!UpdateInstall.canReplace(app, mounts: []))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        let info = try PropertyListSerialization.data(fromPropertyList: ["images": [["system-entities": [["mount-point": "/Volumes/Medium"], ["dev-entry": "x"]]]]], format: .xml, options: 0)
        #expect(UpdateInstall.imageMounts(info) == ["/Volumes/Medium"])
    }

    /// A real image with a small signed app in it: checked, copied, detached and swapped.
    @Test func imageToSwap() throws {
        let fm = FileManager.default
        let dir = try temporaryFolder()
        defer { try? fm.removeItem(at: dir) }
        let content = dir.appending(path: "content"), app = content.appending(path: "Medium.app")
        let macos = app.appending(path: "Contents/MacOS")
        try fm.createDirectory(at: macos, withIntermediateDirectories: true)
        #expect(UpdateInstall.run("/usr/bin/lipo", ["/usr/bin/true", "-thin", "arm64e", "-output", macos.appending(path: "Medium").path]).ok)
        let info = ["CFBundleIdentifier": "app.medium.launcher", "CFBundleExecutable": "Medium", "CFBundlePackageType": "APPL",
                    "CFBundleShortVersionString": "9.0", "LSMinimumSystemVersion": "14.0"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
        #expect(UpdateInstall.run("/usr/bin/codesign", ["-s", "-", "-f", app.path]).ok)
        let image = dir.appending(path: "Medium.dmg")
        #expect(UpdateInstall.run("/usr/bin/hdiutil", ["create", "-quiet", "-volname", "MediumTest", "-srcfolder", content.path, image.path]).ok)

        let apps = dir.appending(path: "apps"), installed = apps.appending(path: "Medium.app"), work = dir.appending(path: "work")
        try folder(installed, mark: "old")
        #expect(throws: UpdateError.wrongApp) { try UpdateInstall.stage(image, mountIn: work, beside: installed, version: "9.1") }
        #expect(try fm.contentsOfDirectory(atPath: apps.path) == ["Medium.app"])
        #expect(!fm.fileExists(atPath: work.appending(path: "image").path))   // detached after the error
        let copy = try UpdateInstall.stage(image, mountIn: work, beside: installed, version: "9.0")
        #expect(!fm.fileExists(atPath: work.appending(path: "image").path))
        let old = try UpdateInstall.swap(installed, with: copy)
        #expect(text(old) == "old")
        try UpdateInstall.check(installed, version: "9.0")
        // Changed after signing, or Intel code outside the one exception: refused.
        try Data([0xCF, 0xFA, 0xED, 0xFE, 7, 0, 0, 1, 0, 0]).write(to: installed.appending(path: "Contents/Resources-x"))
        #expect(!UpdateInstall.isArm64(installed))
        #expect(throws: UpdateError.wrongApp) { try UpdateInstall.check(installed, version: "9.0") }
    }

    @Test func relaunchWaitsForTheOldOne() throws {
        let dir = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let sleeper = Process()
        sleeper.executableURL = URL(filePath: "/bin/sleep"); sleeper.arguments = ["1"]
        try sleeper.run()
        // `touch` in place of `open`; a name with a space and a quote stays one argument.
        let target = dir.appending(path: "a 'b.app")
        let helper = UpdateInstall.relauncher(after: sleeper.processIdentifier, open: target, with: "/usr/bin/touch")
        try helper.run()
        #expect(!FileManager.default.fileExists(atPath: target.path))
        sleeper.waitUntilExit()
        helper.waitUntilExit()
        #expect(FileManager.default.fileExists(atPath: target.path))
    }
}
