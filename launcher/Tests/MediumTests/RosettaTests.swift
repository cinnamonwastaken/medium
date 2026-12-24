import Foundation
import Testing
@testable import Medium

private func folder() throws -> URL {
    let d = FileManager.default.temporaryDirectory.appending(path: "rosetta-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

private let steamHelper = Data(repeating: 0x5A, count: RosettaRuntime.standInLimit + 1)
private let oldStandIn = Data("old stand-in".utf8), newStandIn = Data("new stand-in".utf8)

@Test func standInReplacesSteamsHelper() throws {
    let d = try folder()
    try steamHelper.write(to: d.appending(path: "steamwebhelper.exe"))
    #expect(try RosettaRuntime.placeStandIn(newStandIn, in: d))
    #expect(try Data(contentsOf: d.appending(path: "steamwebhelper_real.exe")) == steamHelper)
    #expect(try Data(contentsOf: d.appending(path: "steamwebhelper.exe")) == newStandIn)
}

/// A new build of the stand-in must replace the old one and leave Steam's helper alone
/// (the old code moved the old stand-in over the original).
@Test func newerStandInKeepsOriginal() throws {
    let d = try folder()
    try steamHelper.write(to: d.appending(path: "steamwebhelper_real.exe"))
    try oldStandIn.write(to: d.appending(path: "steamwebhelper.exe"))
    #expect(try RosettaRuntime.placeStandIn(newStandIn, in: d))
    #expect(try Data(contentsOf: d.appending(path: "steamwebhelper_real.exe")) == steamHelper)
    #expect(try Data(contentsOf: d.appending(path: "steamwebhelper.exe")) == newStandIn)
}

@Test func lostOriginalIsLeftForSteamToRestore() throws {
    let d = try folder()
    try oldStandIn.write(to: d.appending(path: "steamwebhelper_real.exe"))
    try oldStandIn.write(to: d.appending(path: "steamwebhelper.exe"))
    #expect(try RosettaRuntime.placeStandIn(newStandIn, in: d) == false)
    #expect(!FileManager.default.fileExists(atPath: d.appending(path: "steamwebhelper.exe").path))
    #expect(!FileManager.default.fileExists(atPath: d.appending(path: "steamwebhelper_real.exe").path))
}

/// The first start after Steam's installer must let Steam check its files: that check fetches the client.
@Test func freshSteamStartsWithoutSwitch() throws {
    let root = try folder()
    func put(_ path: String, _ data: Data = Data([1])) throws {
        let u = root.appending(path: path)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: u)
    }
    try put("steam.exe")
    #expect(!RosettaRuntime.clientComplete(in: root))
    // The first of two steps: the 32-bit client.
    try put("steamui.dll"); try put("package/steam_client_win32.installed"); try put("bin/cef/cef.win7x64/steamwebhelper.exe", steamHelper)
    #expect(!RosettaRuntime.clientComplete(in: root))
    try put("bin/cef/cef.win64/steamwebhelper.exe", steamHelper)
    #expect(!RosettaRuntime.clientComplete(in: root))
    try put("package/steam_client_win64.installed")
    #expect(RosettaRuntime.clientComplete(in: root))
    // Medium's stand-in took the helper's place.
    try FileManager.default.moveItem(at: root.appending(path: "bin/cef/cef.win64/steamwebhelper.exe"), to: root.appending(path: "bin/cef/cef.win64/steamwebhelper_real.exe"))
    #expect(RosettaRuntime.clientComplete(in: root))
}
