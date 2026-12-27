import Foundation
import Testing
@testable import Medium

private func times(fps: Double, seconds: Double, stutterEvery n: Int = 0) -> [Double] {
    var t = 100.0, out = [t]
    for i in 1...Int(fps * seconds) { t += n > 0 && i % n == 0 ? 0.1 : 1 / fps; out.append(t) }
    return out
}

@Test func steadyFramesAreSmoothAndStuttersCount() throws {
    let s = try #require(FrameLog.session(times: times(fps: 60, seconds: 60), date: .now, settings: nil))
    #expect(abs(s.averageFPS - 60) < 0.5 && abs(s.onePercentLow - 60) < 0.5 && s.stutters == 0 && s.rating == .smooth)
    let r = try #require(FrameLog.session(times: times(fps: 60, seconds: 60, stutterEvery: 120), date: .now, settings: nil))
    #expect(r.stutters == 30 && r.onePercentLow < 20 && r.rating == .rough)
    #expect(FrameLog.session(times: times(fps: 60, seconds: 10), date: .now, settings: nil) == nil)
}

@Test func pausesAreNotStutters() throws {
    let a = times(fps: 60, seconds: 40)
    let s = try #require(FrameLog.session(times: a + a.map { $0 + 300 }, date: .now, settings: nil))
    #expect(s.stutters == 0 && abs(s.seconds - 80) < 1 && s.curve.count <= 240)
}

@Test func comparisonNamesTheSmootherSettings() {
    func session(_ cap: Int, stutters: Int, low: Double, seconds: Double = 300) -> PlaySession {
        PlaySession(date: .now, seconds: seconds, averageFPS: 60, onePercentLow: low, stutters: stutters, curve: [], settings: SessionSettings(fpsLimit: cap))
    }
    #expect(SettingsComparison.from([session(0, stutters: 50, low: 20), session(60, stutters: 1, low: 50)])?.best.fpsLimit == 60)
    #expect(SettingsComparison.from([session(0, stutters: 1, low: 50), session(60, stutters: 1, low: 50)]) == nil)
    #expect(SettingsComparison.from([session(0, stutters: 9, low: 50), session(60, stutters: 0, low: 50, seconds: 40)]) == nil)
}

@Test func frameLogsAreCollectedOnce() throws {
    var bottle = Bottle(name: "t"); bottle.id = UUID()
    let game = Game(name: "G", exePath: "/x/My-Game.exe", bottleID: bottle.id)
    let dir = SessionStore.framesDir(bottle)
    defer {
        try? FileManager.default.removeItem(at: bottle.prefixURL)
        try? FileManager.default.removeItem(at: SessionStore.dir.appending(path: "\(game.id.uuidString).json"))
    }
    let set = SessionSettings(fpsLimit: 60)
    SessionStore.prepare(game, bottle: bottle, enabled: true, settings: set, steamRunning: false)
    let data = times(fps: 60, seconds: 40).reduce(into: Data()) { d, t in withUnsafeBytes(of: t.bitPattern.littleEndian) { d.append(contentsOf: $0) } }
    let log = dir.appending(path: "my-game.exe-1797946107-55.frames")
    try data.write(to: log)
    #expect(SessionStore.collect(games: [game], bottles: [bottle]).isEmpty)   // may still be written
    let later = Date.now.addingTimeInterval(60)
    #expect(SessionStore.collect(games: [game], bottles: [bottle], now: later) == [game.id])
    #expect(SessionStore.load(game.id).map(\.settings) == [set])
    #expect(!FileManager.default.fileExists(atPath: log.path))
    #expect(SessionStore.collect(games: [game], bottles: [bottle], now: later).isEmpty)
}

@Test func doctorNamesTheMissingFile() {
    let game = Game(name: "G", exePath: "/x/game.exe", bottleID: UUID())
    let log = #"""
    0024:err:module:import_dll Library steamthing.dll (which is needed by L"C:\\Steam\\steam.exe") not found
    0100:err:module:import_dll Library MSVCP140.dll (which is needed by L"Z:\\games\\game.exe") not found
    """#
    let vc = URL(filePath: "/r/vcredist/2022/VC_redist.x64.exe"), x86 = URL(filePath: "/r/vcredist/2022/VC_redist.x86.exe")
    #expect(LogDoctor.diagnose(log: log, .init(game: game, redistributables: [x86, vc]))?.fix == .installRuntimes([vc]))
    if case .website = LogDoctor.diagnose(log: log, .init(game: game))?.fix {} else { Issue.record("no download page") }
    let old = log.replacing("MSVCP140", with: "MSVCR100")
    let vc10 = URL(filePath: "/r/vcredist/2010/vcredist_x64.exe")
    #expect(LogDoctor.diagnose(log: old, .init(game: game, redistributables: [vc, vc10]))?.fix == .installRuntimes([vc10]))
}

@Test func doctorHandlesCrashesAndSilence() {
    var game = Game(name: "G", exePath: "/x/game.exe", bottleID: UUID())
    let crash = "wine: Unhandled page fault on read access to 0 at address 1 (thread 0354), starting debugger..."
    #expect(LogDoctor.diagnose(log: "info: all fine", .init(game: game)) == nil)
    #expect(LogDoctor.diagnose(log: "", .init(game: game, exeExists: false))?.fix == .chooseProgram)
    game.analysis = ExeAnalysis(exe: "game.exe", graphics: [.d3d11, .d3d12])
    #expect(LogDoctor.diagnose(log: crash, .init(game: game))?.fix == .useDirect3D11)
    game.arguments = "-dx11"
    #expect(LogDoctor.diagnose(log: crash, .init(game: game))?.fix == .resetSettings)
    game.arguments = ""; game.analysis = nil; game.steamAppID = 5
    #expect(LogDoctor.diagnose(log: crash, .init(game: game))?.fix == .verifyFiles(5))
}

@Test func padMapKeepsOnlyChanges() {
    var m = PadMap()
    m[.a] = .b; m[.lt] = .x; m[.y] = .y
    #expect(m.text == "a=b\nlt=x\n" && m[.b] == .b)
    m[.a] = .a; m[.lt] = .lt
    #expect(m.isEmpty)
}

@Test func collectionRules() {
    let month = Date.now.addingTimeInterval(-40 * 86_400)
    #expect(CollectionRule.unplayed.matches(lastPlayed: nil, minutes: 0, lastSession: nil))
    #expect(!CollectionRule.unplayed.matches(lastPlayed: nil, minutes: 5, lastSession: nil))
    #expect(CollectionRule.barelyPlayed.matches(lastPlayed: .now, minutes: 90, lastSession: nil))
    #expect(CollectionRule.rediscover.matches(lastPlayed: month, minutes: nil, lastSession: nil))
    #expect(!CollectionRule.smooth.matches(lastPlayed: .now, minutes: 1, lastSession: nil))
}

@Test func oldLibrariesStillOpen() throws {
    let id = UUID(), b = UUID()
    let old = #"{"games":[{"id":"\#(id)","name":"A","exePath":"/a.exe","bottleID":"\#(b)"}],"bottles":[{"id":"\#(b)","name":"S"}]}"#
    var snap = try JSONDecoder().decode(LibrarySnapshot.self, from: Data(old.utf8))
    #expect(snap.games.count == 1 && snap.collections.isEmpty && snap.skipped == 0)
    snap.games[0].padMap = .nintendo; snap.games[0].cover = "c.jpg"
    snap.collections = [GameCollection(name: "C", rule: .unplayed), GameCollection(name: "D", gameIDs: [id])]
    let again = try JSONDecoder().decode(LibrarySnapshot.self, from: JSONEncoder().encode(snap))
    #expect(again.games == snap.games && again.collections == snap.collections)
}

/// Needs the installed Wine; works on a copy.
@Test(.enabled(if: FileManager.default.fileExists(atPath: RosettaRuntime.loader.path)))
func loaderIsMarkedAsGameAndStaysSigned() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appending(path: UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let copy = dir.appending(path: "wine")
    let orig = RosettaRuntime.loader.appendingPathExtension("orig")
    try fm.copyItem(at: fm.fileExists(atPath: orig.path) ? orig : RosettaRuntime.loader, to: copy)
    #expect(RosettaRuntime.markAsGame(copy))
    #expect(try Data(contentsOf: copy).range(of: Data("public.app-category.games".utf8)) != nil)
    let p = Process()
    p.executableURL = URL(filePath: "/usr/bin/codesign"); p.arguments = ["--verify", "--strict", copy.path]
    try p.run(); p.waitUntilExit()
    #expect(p.terminationStatus == 0)
    // Into its bundle, with the old path still leading to it. Safe to repeat.
    #expect(RosettaRuntime.bundleLoader(copy) && RosettaRuntime.bundleLoader(copy))
    let app = dir.appending(path: "Wine.app")
    #expect(try fm.destinationOfSymbolicLink(atPath: copy.path) == "Wine.app/Contents/MacOS/wine")
    #expect(try Data(contentsOf: copy) == Data(contentsOf: app.appending(path: "Contents/MacOS/wine")))
    #expect(try Data(contentsOf: copy).range(of: Data(contentsOf: app.appending(path: "Contents/Info.plist"))) != nil)
    if let out = ProcessInfo.processInfo.environment["MEDIUM_TEST_LOADER_OUT"] { try fm.copyItem(at: copy, to: URL(filePath: out)) }
}

@Test func controllerLayerKeepsWinesFile() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let marker = "C:\\medium\\controllers\\x".data(using: .utf16LittleEndian)!
    let wine = Data(count: 0x40) + Data("Wine builtin DLL".utf8) + Data("wine's own".utf8)
    let layer = root.appending(path: "layer"), lib = root.appending(path: "lib")
    for arch in ["x86_64-windows", "i386-windows"] {
        for d in [layer, lib] { try fm.createDirectory(at: d.appending(path: arch), withIntermediateDirectories: true) }
        for n in ["xinput1_3", "xinput1_4"] {
            try (Data("v1".utf8) + marker).write(to: layer.appending(path: "\(arch)/\(n).dll"))
            try wine.write(to: lib.appending(path: "\(arch)/\(n).dll"))
        }
    }
    #expect(RosettaRuntime.installControllerLayer(from: layer, into: lib))
    let v2 = Data("v2".utf8) + marker
    try v2.write(to: layer.appending(path: "x86_64-windows/xinput1_4.dll"))
    #expect(RosettaRuntime.installControllerLayer(from: layer, into: lib))   // an update must not replace the copy
    #expect(try Data(contentsOf: lib.appending(path: "x86_64-windows/xinput1_4.dll")) == v2)
    let kept = try Data(contentsOf: lib.appending(path: "x86_64-windows/xinput1_4_wine.dll"))
    #expect(kept.count == wine.count && kept.range(of: Data("wine's own".utf8)) != nil && kept.range(of: Data("builtin".utf8)) == nil)
}

@Test func ownWineFileKeepsTheOriginal() throws {
    let fm = FileManager.default, dir = fm.temporaryDirectory.appending(path: UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let ours = dir.appending(path: "ours.dll"), target = dir.appending(path: "wow64cpu.dll")
    try Data("wine".utf8).write(to: target)
    for v in ["v1", "v2"] {
        try Data(v.utf8).write(to: ours)
        #expect(RosettaRuntime.swapIn(ours, for: target) && RosettaRuntime.swapIn(ours, for: target))
        #expect(try String(contentsOf: target, encoding: .utf8) == v)
        #expect(try String(contentsOf: target.appendingPathExtension("orig"), encoding: .utf8) == "wine")
    }
    #expect(!RosettaRuntime.swapIn(dir.appending(path: "none"), for: target))
}

@Test @MainActor func macProgramsAreFoundOnceAndKnowTheirGame() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir.appending(path: "Minecraft.app"), withIntermediateDirectories: true)
    #expect(MacPrograms.found(in: [dir], but: []).map(\.name) == ["Minecraft"])
    #expect(MacPrograms.found(in: [dir], but: ["Minecraft.app"]).isEmpty)
    try FileManager.default.createDirectory(at: dir.appending(path: "Diablo III/Diablo III.app"), withIntermediateDirectories: true)
    #expect(MacPrograms.found(in: [dir], but: ["Minecraft.app"]).map(\.file) == ["Diablo III/Diablo III.app"])
    #expect(MacPrograms.found(in: [dir], but: ["Minecraft.app", "Diablo III/Diablo III.app"]).isEmpty)
    let wow = "/Applications/World of Warcraft/World of Warcraft Launcher.app"
    #expect(MacPrograms.belongs("/Applications/World of Warcraft/_retail_/World of Warcraft.app", to: wow, home: "/Users/a"))
    #expect(!MacPrograms.belongs("/Applications/Battle.net.app", to: wow, home: "/Users/a"))
    let app = "/Applications/Minecraft.app", java = "/Users/a/Library/Application Support/minecraft/runtime/x/bin/java"
    #expect(MacPrograms.belongs(app + "/Contents/MacOS/launcher", to: app, home: "/Users/a") && MacPrograms.belongs(java, to: app, home: "/Users/a"))
    #expect(!MacPrograms.belongs("/Applications/Minecraft.app2/x", to: app, home: "/Users/a") && !MacPrograms.belongs(java, to: "/Applications/Other.app", home: "/Users/a"))
}

@Test func everySettingOfAGameSurvivesARestart() throws {
    var p = GameProfile()
    p.outOfStep = true; p.fpsLimit = 40; p.retina.toggle(); p.metalHUD.toggle()
    #expect(try JSONDecoder().decode(GameProfile.self, from: JSONEncoder().encode(p)) == p)
}
