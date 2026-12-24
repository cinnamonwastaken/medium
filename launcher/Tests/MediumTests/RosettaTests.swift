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
