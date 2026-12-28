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
    // Where it crashed stays: an address in memory says nothing about anybody.
    #expect(Reports.errors(in: "wine: Unhandled page fault on write access to 0000000000000000 at address 0000000000011353 (thread 00f4)") == ["wine: Unhandled page fault on write access to 0x0 at address 0x11353 (thread 00f4)"])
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
    let s = CrashReports.strip(e, number: nil)
    #expect(s.user == nil && s.tags == ["kind": "rough", "app": "Portal 2", "steam": "1229490", "code": "0xC0000005"])
    #expect(s.breadcrumbs?.map(\.message) == ["play"])
    #expect(Set((s.context ?? [:]).keys) == ["medium", "device"] && s.context?["device"]?["name"] == nil && s.message != nil)
    // Only Medium's own random number may stand there, never the one Sentry makes up.
    let numbered = CrashReports.strip(e, number: "n-1")
    #expect(numbered.user?.userId == "n-1" && numbered.user?.ipAddress == nil && numbered.user?.name == nil)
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

@Test @MainActor func theQuestionShowsEverythingThatLeaves() throws {
    var tags = Reports.about(nil, full: true); tags["code"] = "0xC0000005"; tags["cause"] = "missing parts"
    let more: [String: any Sendable] = ["error": "Broken", "log": ["err:one", "err:two"], "settings": Reports.settings, "steps": ["play, 3 s before"]]
    let d = ReportDraft(title: "", message: "A game ended right away", tags: tags, more: more, group: [], key: "")
    let shown = d.lines.map(\.text).joined(separator: "\n")
    for v in tags.values { #expect(shown.contains(v)) }
    for v in more.values { #expect(shown.contains((v as? [String])?.joined(separator: "\n") ?? v as? String ?? "?")) }
    #expect(Set(tags.keys).isSubset(of: CrashReports.tags))   // and nothing of it is thrown away on the way
    #expect(Reports.free(4_900_000_000) == "under 5 GB" && Reports.free(5_000_000_000) == "5 to 20 GB")
}

@Test func aCrashOfMediumIsReadFromTheSystemsFile() throws {
    let text = """
    {"app_name":"Medium","app_version":"1.7.0","bundleID":"app.medium.launcher"}
    {"exception":{"type":"EXC_BREAKPOINT","signal":"SIGTRAP"},"faultingThread":1,"procPath":"/Users/ann/Medium.app","asi":{"x":["Ann"]},
     "threads":[{"frames":[]},{"frames":[{"imageOffset":16,"imageIndex":0,"symbol":"inner"},{"imageOffset":32,"imageIndex":1}]}],
     "usedImages":[{"uuid":"aa","base":4096,"name":"libswiftCore.dylib","path":"/usr/lib/x"},{"uuid":"bb","base":8192,"name":"Medium","path":"/Users/ann/Medium"}]}
    """
    let c = try #require(CrashNote(text, bundle: "app.medium.launcher"))
    #expect(c.kind == "EXC_BREAKPOINT SIGTRAP" && c.version == "1.7.0" && c.frames.map(\.image) == ["libswiftCore.dylib", "Medium"])
    #expect(CrashNote(text, bundle: "other") == nil && CrashNote("", bundle: "x") == nil)
    let e = Event(level: .fatal); e.tags = ["kind": "crash"]; c.fill(e)
    let s = CrashReports.strip(e, number: nil)
    #expect(s.exceptions?.first?.stacktrace?.frames.last?.instructionAddress == "0x1010" && s.debugMeta?.count == 2 && s.releaseName == "medium-mac@1.7.0")
}

/// A report somebody wrote was called "Somebody reports a problem", its words were hard to find.
@Test func aWrittenReportShowsItsWordsFirst() {
    #expect(Reports.heading(.other, game: nil, words: " page not\n big enough ") == "Report: page not big enough")
    #expect(Reports.heading(.stutter, game: "Hades", words: "after an hour") == "Report (Stutters, Hades): after an hour")
    #expect(Reports.heading(.look, game: nil, words: "blurry") == "Report (Looks wrong): blurry")
    #expect(Reports.heading(.idea, game: nil, words: "a bigger shelf") == "Report (Idea): a bigger shelf")
    #expect(Reports.heading(.sound, game: nil, words: "") == "Report (Sound): nothing written")
    let words = Array(repeating: "word", count: 40).joined(separator: " "), s = Reports.heading(.other, game: nil, words: words)
    let first = s.split(separator: "\n").first ?? ""
    #expect(first.count < 110 && first.hasSuffix("…") && s.hasSuffix("\n\n" + words))
    func sent(_ kind: String) -> Event {
        let e = Event(level: .warning); e.message = SentryMessage(formatted: "Report: x"); e.tags = ["kind": kind]; e.threads = [SentryThread(threadId: 1)]
        return CrashReports.strip(e, number: nil)
    }
    #expect(sent("byhand").threads == nil && sent("byhand").message?.formatted == "Report: x" && sent("problem").threads?.count == 1)
}

/// Reports hold something new? Then raise `ReportKind.words`, so that everybody is asked again, and change this line with it.
@Test func moreInReportsMeansAskingAgain() {
    #expect(ReportKind.words == 6 && CrashReports.tags.sorted().joined(separator: " ")
        == "about after anticheat app bits cause chip code discord engine free graphics heat hz instep kind limit metalfx power ram retina screens steam used way wine")
}

/// The example in the question shows nothing that could not leave, and says it all.
@Test @MainActor func theExampleIsATrueOne() {
    let d = Reports.example([]), shown = d.lines.map(\.text).joined(separator: "\n")
    for (k, v) in d.tags { #expect(CrashReports.tags.contains(k) && shown.contains(v)) }
    #expect(d.tags["steam"] != nil && Reports.example([.crashes, .problems]).tags["steam"] == nil && Reports.example([.crashes, .names]).tags["used"] == nil)
}

/// Only what Medium measured itself leaves, without what the Mac was doing meanwhile.
@Test @MainActor func timesSayWhatTookLongAndNothingElse() {
    let e = Event(level: .info); e.type = "transaction"; e.transaction = "Start a game"
    e.tags = ["kind": "speed", "chip": "Apple M5", "app": "Hades", "steam": "1145360", "way": "rosetta"]
    e.context = ["trace": ["op": "game.start", "trace_id": "a", "data": ["thread.name": "main"]], "medium": ["settings": "x"], "device": ["model": "Mac17,2", "name": "Ann"]]
    let s = CrashReports.strip(e, number: nil)
    #expect(s.transaction == "Start a game" && s.tags == ["kind": "speed", "chip": "Apple M5", "way": "rosetta"])
    #expect(s.context?["trace"]?["op"] as? String == "game.start" && s.context?["trace"]?["data"] == nil && s.context?["medium"] == nil && s.context?["device"]?["name"] == nil)
    let other = Event(level: .info); other.type = "transaction"; other.transaction = "/Users/ann"
    #expect(CrashReports.strip(other, number: nil).transaction == nil)
    let d = Reports.example([.speed]); #expect(d.lines.contains { $0.text.contains("Open Medium") } && d.tags["app"] == nil)
}

/// Three choices stand for six kinds; the random number comes and goes with them.
@Test func threeChoicesCoverEveryKind() {
    let all = ReportGroup.allCases.reduce(Set<ReportKind>()) { $1.turned(true, in: $0) }
    #expect(all == Set(ReportKind.allCases) && ReportGroup.errors.turned(true, in: []) == [.crashes, .problems, .number])
    #expect(ReportGroup.names.turned(true, in: []) == [.names] && ReportGroup.errors.turned(false, in: [.crashes, .problems, .number, .names]) == [.names])
}
