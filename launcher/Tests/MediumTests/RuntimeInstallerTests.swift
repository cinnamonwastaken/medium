import CryptoKit
import Foundation
import Testing
@testable import Medium

private func machO(cpu: UInt32) -> Data {
    var d = Data([0xCF, 0xFA, 0xED, 0xFE])
    withUnsafeBytes(of: cpu.littleEndian) { d.append(contentsOf: $0) }
    return d + Data(count: 56)
}

private func fat(_ cpus: [UInt32]) -> Data {
    var d = Data()
    func be(_ v: UInt32) { withUnsafeBytes(of: v.bigEndian) { d.append(contentsOf: $0) } }
    be(0xCAFE_BABE); be(UInt32(cpus.count))
    for c in cpus { be(c); be(0); be(0); be(0); be(0) }
    return d
}

@Test func machOArchCheck() {
    #expect(MachO.isArm64Only(machO(cpu: 0x0100_000C)) == true)
    #expect(MachO.isArm64Only(machO(cpu: 0x0100_0007)) == false)            // x86_64
    #expect(MachO.isArm64Only(fat([0x0100_000C])) == true)
    #expect(MachO.isArm64Only(fat([0x0100_000C, 0x0100_0007])) == false)   // universal
    #expect(MachO.isArm64Only(Data("MZ\u{90}\u{0}not a mach-o".utf8)) == nil)
}

@Test func manifestRejectsBadInput() throws {
    let good = #"{"version":"1","file":"r.tar.xz","size":3,"sha256":"\#(String(repeating: "a", count: 64))"}"#
    #expect(try RuntimeInstaller.decode(Data(good.utf8)).version == "1")
    let traversal = good.replacingOccurrences(of: "r.tar.xz", with: "../evil")
    #expect(throws: RuntimeInstallError.self) { try RuntimeInstaller.decode(Data(traversal.utf8)) }
    let future = good.replacingOccurrences(of: "}", with: #","minimumSystemVersion":"99.0"}"#)
    #expect(throws: RuntimeInstallError.self) { try RuntimeInstaller.decode(Data(future.utf8)) }
}

/// Build a tiny package, verify it, install it, and make sure a bad one never replaces it.
@Test func installVerifiesAndSwaps() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appending(path: "medium-test-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }
    func package(_ name: String, wine: Data) throws -> (URL, RuntimeManifest) {
        let stage = tmp.appending(path: "stage-\(name)")
        try fm.createDirectory(at: stage.appending(path: "wine/bin"), withIntermediateDirectories: true)
        try fm.createDirectory(at: stage.appending(path: "fex"), withIntermediateDirectories: true)
        try wine.write(to: stage.appending(path: "wine/bin/wine"))
        try Data("MZ".utf8).write(to: stage.appending(path: "fex/libarm64ecfex.dll"))
        let archive = tmp.appending(path: "\(name).tar.xz")
        let tar = Process()
        tar.executableURL = URL(filePath: "/usr/bin/tar")
        tar.arguments = ["-C", stage.path, "-cJf", archive.path, "."]
        try tar.run(); tar.waitUntilExit()
        let data = try Data(contentsOf: archive)
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return (archive, RuntimeManifest(version: name, file: archive.lastPathComponent, size: Int64(data.count), sha256: sha))
    }
    let root = tmp.appending(path: "Runtime")

    let (good, gm) = try package("1.0", wine: machO(cpu: 0x0100_000C))
    try RuntimeInstaller.verify(good, against: gm)
    try RuntimeInstaller.install(good, version: gm.version, into: root)
    #expect(fm.fileExists(atPath: root.appending(path: "wine/bin/wine").path))

    var tampered = gm; tampered.sha256 = String(repeating: "0", count: 64)
    #expect(throws: RuntimeInstallError.self) { try RuntimeInstaller.verify(good, against: tampered) }

    let (x86, _) = try package("2.0", wine: machO(cpu: 0x0100_0007))
    #expect(throws: RuntimeInstallError.self) { try RuntimeInstaller.install(x86, version: "2.0", into: root) }
    let installed = try JSONDecoder.iso.decode(InstalledRuntime.self, from: Data(contentsOf: root.appending(path: "INSTALLED.json")))
    #expect(installed.version == "1.0")   // the bad package left the old runtime in place
}
