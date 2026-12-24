import Foundation
import Testing
@testable import Medium

private func date(_ s: String) -> Date {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f.date(from: s)!
}

private let log = """
[2026-12-22 14:00:00] AppID 42 state changed : Fully Installed,App Running,
[2026-12-22 15:00:00] AppID 7 state changed : Update Required,Update Queued,
[2026-12-22 15:00:01] AppID 7 App update changed : Running Update,
[2026-12-22 15:00:02] AppID 7 update started : download 1000000/101000000, store 0/0, reuse 0/0
[2026-12-22 15:00:10] AppID 7 App update changed : Running Update,Downloading,Staging,
[2026-12-22 15:00:20] Current download rate: 8.000 Mbps
"""

@Test func steamLogGivesProgressAndSpeed() throws {
    let l = SteamLog.parse(log, since: date("2026-12-22 14:59:00"))
    #expect(l.runningApps.isEmpty)   // from an earlier client
    let a = try #require(l.apps[7])
    #expect(a.total == 101_000_000 && a.rate == 1_000_000)
    #expect(l.stage(7, steamAlive: true) == .downloading && l.stage(7, steamAlive: false) == .paused)
    // 1 MB at the start, 10 s up to the report, 5 s since.
    #expect(a.done(at: date("2026-12-22 15:00:25")) == 16_000_000)
    #expect(SteamLog.parse(log, since: nil).runningApps == [42])
}

@Test func steamLogFollowsTheEndAndTheWorkshop() {
    let more = log + """

    [2026-12-22 15:00:30] AppID 7 App update changed : Running Update,Committing,
    [2026-12-22 15:00:31] AppID 7 state changed : Fully Installed,
    [2026-12-22 15:00:32] AppID 7 Workshop update changed : Running Update,Downloading,
    """.replacingOccurrences(of: "\n    ", with: "\n")
    let a = SteamLog.parse(more, since: nil).apps[7]
    #expect(a?.state == "Fully Installed," && a?.workshop == true)
    let committing = SteamLog.parse(more.components(separatedBy: "\n").dropLast(2).joined(separator: "\n"), since: nil)
    #expect(committing.stage(7, steamAlive: true) == .installing)
}

@Test func manifestStatesTellLoadingFromInstalled() {
    var a = InstalledSteamApp(appID: 1, name: "A", installDir: URL(filePath: "/x"), bottleID: UUID())
    #expect(a.isComplete && !a.isUpdating)
    a.stateFlags = 1026; #expect(!a.isComplete && a.isUpdating)   // first install
    a.stateFlags = 6; #expect(a.isComplete && !a.isUpdating)      // update available
    a.stateFlags = 1030; #expect(a.isComplete && a.isUpdating)    // update running
}

@Test func windowsProgramsAreReadAndMatched() throws {
    let raw = ["/r/wine", "C:\\Games\\Foo\\foo.exe", "-x", "HOME=/u", "WINEPREFIX=/b/1"].joined(separator: "\0") + "\0"
    let p = try #require(WindowsProcess.parse(ArraySlice(raw.utf8)))
    #expect(p.program == #"C:\Games\Foo\foo.exe"# && p.prefix == "/b/1")
    #expect(WindowsProcess.parse(ArraySlice("/r/wine\0a.exe\0HOME=/u\0".utf8)) == nil)
    let list = [#"C:\Games\Foo\Bin\real.exe"#, #"C:\Games\Foobar\foo.exe"#, #"C:\Program Files (x86)\Steam\steam.exe"#]
        .map { WindowsProcess(pid: 1, program: $0, prefix: "/b/1", started: .now) }
    let found = WindowsProcess.belonging(to: URL(filePath: "/b/1/drive_c/Games/Foo"), exe: "foo.exe", in: list)
    #expect(found.map(\.exeName) == ["real.exe"])   // the neighbour with a similar name stays alive
}

@Test func logsAppendAndStartOver() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).log")
    defer { try? FileManager.default.removeItem(at: url) }
    let a = try #require(RosettaRuntime.openLog(url, fresh: false)), b = try #require(RosettaRuntime.openLog(url, fresh: false))
    try a.write(contentsOf: Data("one\n".utf8)); try b.write(contentsOf: Data("two\n".utf8)); try a.write(contentsOf: Data("three\n".utf8))
    #expect(LogDoctor.tail(of: url) == "one\ntwo\nthree\n" && LogDoctor.tail(of: url, from: 4) == "two\nthree\n")
    _ = RosettaRuntime.openLog(url, fresh: true)
    try b.write(contentsOf: Data("four\n".utf8))
    #expect(LogDoctor.tail(of: url) == "four\n" && LogDoctor.tail(of: url, from: 100) == "four\n")
}
