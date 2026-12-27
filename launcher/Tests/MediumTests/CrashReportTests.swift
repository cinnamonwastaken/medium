import Foundation
import Testing
#if canImport(SentrySwift)
import SentrySwift
#else
import Sentry
#endif
@testable import Medium

@Test func reportsNameNobody() {
    for (from, to) in [
        (#"Could not find file 'C:\Users\Ann\it's.txt'."#, "Could not find file <text>."),
        ("open failed: /Users/ann/My Game/save.dat", "open failed: <path>"),
        ("GET https://example.com/a?id=5 failed", "GET <link> failed"),
        ("mail ann@example.com, id 76561198000000000", "mail <address> id <number>"),
        ("Index 7 out of range", "Index 7 out of range"), ("Ann was here", "<name> was here"),
    ] { #expect(CrashReports.clean(from, names: ["ann"]) == to) }
    #expect(CrashReports.clean(nil) == nil)
}

@Test func reportsKeepOnlyErrorLinesOfALog() {
    let log = """
    [2026-12-27 01:00:00] Logging on friend Mira
    0104:err:module:import_dll Library vcruntime140.dll (which is needed by L"C:\\\\Games\\\\Secret Name\\\\game.exe") not found
    err:   CreateMTLTextureDescriptorInternal: creating a texture 1024
    err:   CreateMTLTextureDescriptorInternal: creating a texture 2048
    0104:err:steamclient:connect Mira is online
    hello from the game
    """
    let lines = Reports.errors(in: log)
    #expect(lines.count == 2)
    #expect(lines.first?.hasPrefix("err:module:import_dll Library vcruntime140.dll") == true)
    #expect(!lines.joined().contains("Secret") && !lines.joined().contains("Mira") && !lines.joined().contains("game.exe"))
}

@Test func ownReportsCarryOnlyWhatIsListed() {
    let e = Event(level: .warning)
    e.message = SentryMessage(formatted: "A game ran unevenly")
    e.tags = ["kind": "rough", "app": "Portal 2", "steam": "1229490", "code": "0xC0000005", "other": "x"]
    e.context = ["medium": ["fps": 58.0], "app": ["app_name": "Medium"], "device": ["model": "Mac17,3", "name": "Ann's Mac"]]
    let user = User(); user.userId = "123"; e.user = user
    let b = Breadcrumb(level: .info, category: "medium"); b.message = "play"
    let c = Breadcrumb(level: .info, category: "medium"); c.message = "Portal 2 was opened"
    e.breadcrumbs = [b, c]
    let s = CrashReports.strip(e)
    #expect(s.user == nil && s.tags == ["kind": "rough", "app": "Portal 2", "steam": "1229490", "code": "0xC0000005"])
    #expect(s.breadcrumbs?.map(\.message) == ["play"])
    #expect(Set((s.context ?? [:]).keys) == ["medium", "device"] && s.context?["device"]?["name"] == nil && s.message != nil)
    // An error of anybody else keeps no text.
    let other = Event(level: .error); other.message = SentryMessage(formatted: "Ann"); other.tags = ["app": "x"]
    #expect(CrashReports.strip(other).message == nil)
}

@Test func onlyLeftoverServicesEnd() {
    let now = Date.now, server = now.addingTimeInterval(-600)
    func p(_ pid: pid_t, _ name: String, _ ago: Double) -> WindowsProcess { WindowsProcess(pid: pid, program: "C:\\windows\\system32\\" + name, prefix: "/b", started: now.addingTimeInterval(-ago)) }
    let list = [p(1, "winedevice.exe", 14000), p(2, "winedevice.exe", 598), p(3, "game.exe", 14000), p(4, "lsass.exe", 14000)]
    #expect(WindowsProcess.orphans(list, servers: [server]).map(\.pid) == [1, 4])
    #expect(WindowsProcess.orphans([p(5, "services.exe", 2)], servers: []).isEmpty)   // just starting
}

@Test func profileKeepsTheStep() {
    var p = GameProfile(); #expect(SessionSettings(p).inStep == SessionSettings.step(p))
    p.outOfStep = true
    #expect(ProfileEnvironment.profile(fromTOML: ProfileEnvironment.toml(p, exeName: "a.exe")).outOfStep == true && SessionSettings.step(p) == nil)
    #expect((try? JSONDecoder().decode(GameProfile.self, from: JSONEncoder().encode(GameProfile())))?.outOfStep == nil)
}
