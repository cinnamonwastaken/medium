import Foundation
import Testing
@testable import Medium

struct MoveInTests {
    @Test func knowsWhereAnAppOnlyLies() {
        let home = URL(filePath: "/Users/x")
        func passing(_ p: String, _ readOnly: Bool = false) -> Bool { MoveIn.isPassing(URL(filePath: p), home: home, readOnly: readOnly) }
        #expect(passing("/private/var/folders/a/AppTranslocation/1/d/Medium.app"))
        #expect(passing("/Volumes/Medium/Medium.app", true))
        #expect(passing("/Users/x/Downloads/Medium.app"))
        #expect(!passing("/Applications/Medium.app"))
        #expect(!passing("/Users/x/Applications/Medium.app"))
        #expect(!passing("/Users/x/medium/build/Medium.app"))
    }

    @Test func neverGoesBackToAnOlderVersion() {
        #expect(MoveIn.way(there: nil, mine: "1.16.0") == .install)
        #expect(MoveIn.way(there: "1.9.0", mine: "1.16.0") == .update(from: "1.9.0"))
        #expect(MoveIn.way(there: "1.16.0", mine: "1.16.0") == .open)
        #expect(MoveIn.way(there: "1.17.0", mine: "1.16.0") == .open)
    }

    /// A small signed app stands in for Medium.
    @Test func movesInAndReplacesOnlyItself() throws {
        let files = FileManager.default, dir = files.temporaryDirectory.appending(path: "movein-" + UUID().uuidString)
        defer { try? files.removeItem(at: dir) }
        func app(_ at: URL, _ version: String, _ id: String = UpdateInstall.identifier) throws -> URL {
            try files.createDirectory(at: at.appending(path: "Contents"), withIntermediateDirectories: true)
            let info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundlePackageType": "APPL", "CFBundleName": "Medium"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: at.appending(path: "Contents/Info.plist"))
            #expect(UpdateInstall.run("/usr/bin/codesign", ["-s", "-", at.path]).ok)
            return at
        }
        let from = try app(dir.appending(path: "image/Medium.app"), "2.0"), target = dir.appending(path: "Programs/Medium.app")
        #expect(UpdateInstall.run("/usr/bin/xattr", ["-w", "com.apple.quarantine", "0081;00000000;x;", from.path]).ok)
        try MoveIn.install(from, to: target, version: "2.0") { _ in }
        #expect(!UpdateInstall.run("/usr/bin/xattr", ["-p", "com.apple.quarantine", target.path]).ok)
        #expect(MoveIn.version(of: target) == "2.0")
        let newer = try app(dir.appending(path: "image2/Medium.app"), "2.1")
        try MoveIn.install(newer, to: target, version: "2.1") { _ in }
        #expect(MoveIn.version(of: target) == "2.1")
        #expect(try files.contentsOfDirectory(atPath: target.deletingLastPathComponent().path) == ["Medium.app"])
        // Something else under Medium's name stays.
        let other = try app(dir.appending(path: "Others/Medium.app"), "1.0", "org.example.medium")
        #expect(throws: (any Error).self) { try MoveIn.install(newer, to: other, version: "2.1") { _ in } }
        #expect(try Data(contentsOf: other.appending(path: "Contents/Info.plist")).count > 0)
        #expect(MoveIn.version(of: other) == nil)
    }
}
