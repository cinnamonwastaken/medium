import Testing
import Foundation
@testable import Medium

@Test func vdfParsesLoginUsersAndManifests() {
    let text = """
    "users"
    {
        "76561190000000001" { "AccountName" "a" "MostRecent" "0" "Timestamp" "10" }
        "76561190000000002" { "AccountName" "b" "MostRecent" "1" "Timestamp" "5" }
    }
    """
    let users = VDF.parse(text)["users"]?.pairs ?? []
    #expect(users.count == 2)
    #expect(users[1].1["mostrecent"]?.string == "1")
    let acf = #""AppState" { "appid" "292030" "name" "The Witcher 3" "installdir" "The Witcher 3" }"#
    #expect(VDF.parse(acf)["appstate"]?["installdir"]?.string == "The Witcher 3")
}

/// Builds a minimal PE32+ file importing the given DLLs.
func makePE(machine: UInt16 = 0x8664, imports: [String], clr: Bool = false) -> Data {
    var d = Data(count: 0x600)
    func w16(_ o: Int, _ v: Int) { d[o] = UInt8(v & 0xFF); d[o + 1] = UInt8(v >> 8 & 0xFF) }
    func w32(_ o: Int, _ v: Int) { w16(o, v & 0xFFFF); w16(o + 2, v >> 16) }
    w16(0, 0x5A4D); w32(0x3C, 0x40); w32(0x40, 0x4550)
    w16(0x44, Int(machine)); w16(0x46, 1); w16(0x54, 240)
    let opt = 0x58; w16(opt, 0x20B)
    let dirs = opt + 112
    w32(dirs + 8, 0x1000)                         // import directory RVA
    if clr { w32(dirs + 14 * 8, 0x1400); w32(dirs + 14 * 8 + 4, 72) }
    let sec = opt + 240
    w32(sec + 8, 0x400); w32(sec + 12, 0x1000); w32(sec + 16, 0x400); w32(sec + 20, 0x200)
    for (i, name) in imports.enumerated() {
        let nameRVA = 0x1100 + i * 32
        w32(0x200 + i * 20 + 12, nameRVA)
        let off = nameRVA - 0x1000 + 0x200
        d.replaceSubrange(off..<off + name.utf8.count, with: Data(name.utf8))
    }
    return d
}

@Test func peReaderFindsArchAndGraphics() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let exe = dir.appending(path: "game.exe")
    try makePE(imports: ["KERNEL32.dll", "d3d11.dll", "dxgi.dll"]).write(to: exe)
    let a = try #require(PEReader.analyze(exe))
    #expect(a.arch == .x64)
    #expect(a.graphics == [.d3d11])
    #expect(a.dotNet == false)

    try makePE(machine: 0x14C, imports: ["d3d9.dll"], clr: true).write(to: exe)
    let b = try #require(PEReader.analyze(exe))
    #expect(b.arch == .x86 && b.graphics == [.d3d9] && b.dotNet)

    FileManager.default.createFile(atPath: dir.appending(path: "UnityPlayer.dll").path, contents: Data())
    try FileManager.default.createDirectory(at: dir.appending(path: "EasyAntiCheat"), withIntermediateDirectories: true)
    let c = try #require(PEReader.analyzeFolder(exe: exe, root: dir))
    #expect(c.engine == .unityMono)
    #expect(c.antiCheat == ["Easy Anti-Cheat"])
    #expect(PEReader.mainExecutable(in: dir, gameName: "Game")?.resolvingSymlinksInPath() == exe.resolvingSymlinksInPath())
}

/// Portal 2: a 32-bit Source game whose program imports no Direct3D, with a folder "engine" deep inside.
@Test func sourceGameIsNotUnreal() throws {
    let fm = FileManager.default, dir = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: dir) }
    for d in ["bin", "platform/materials/engine"] { try fm.createDirectory(at: dir.appending(path: d), withIntermediateDirectories: true) }
    let exe = dir.appending(path: "portal2.exe")
    try makePE(machine: 0x14C, imports: ["KERNEL32.dll"]).write(to: exe)
    for f in ["engine.dll", "vphysics.dll", "shaderapidx9.dll"] { try Data().write(to: dir.appending(path: "bin/\(f)")) }
    let a = try #require(PEReader.analyzeFolder(exe: exe, root: dir))
    #expect(a.engine == .source && a.graphics == [.d3d9] && a.arch == .x86 && a.rules == ExeAnalysis.currentRules)

    let other = dir.appending(path: "other")
    try fm.createDirectory(at: other.appending(path: "Engine/Binaries"), withIntermediateDirectories: true)
    try makePE(imports: []).write(to: other.appending(path: "Game.exe"))
    #expect(PEReader.analyzeFolder(exe: other.appending(path: "Game.exe"), root: other)?.engine == .unreal)
}

@Test func advisorPicksFastestCorrectPath() {
    let m5 = ChipInfo(brand: "Apple M5", generation: 5)
    var a = ExeAnalysis(exe: "x.exe", arch: .x64, graphics: [.d3d11])
    var r = ProfileAdvisor.recommend(analysis: a, store: nil, appID: nil, chip: m5)
    #expect(r.verdict == .good && r.profile.d3d11 == .dxmt && r.profile.tso == .relaxed && !r.profile.retina)

    a.graphics = [.d3d11, .d3d12]
    r = ProfileAdvisor.recommend(analysis: a, store: nil, appID: nil, chip: m5)
    #expect(r.suggestedArguments == "-dx11")

    a.engine = .unityMono
    #expect(ProfileAdvisor.recommend(analysis: a, store: nil, appID: nil, chip: m5).profile.tso == .full)

    a.antiCheat = ["BattlEye"]
    #expect(ProfileAdvisor.recommend(analysis: a, store: nil, appID: nil, chip: m5).verdict == .blocked)

    let store = SteamStoreDetails(shortDescription: "", developers: [], releaseDate: nil,
                                  windowsRequirements: "OS: Windows 10 DirectX: Version 12", categories: [], genres: [], nativeMac: false)
    #expect(store.directXVersion == 12)
    let m1 = ChipInfo(brand: "Apple M1", generation: 1)
    #expect(ProfileAdvisor.recommend(analysis: nil, store: store, appID: nil, chip: m1).verdict == .uncertain)
}

@Test func gamesWithEacOrCrashInTheirNameAreFound() throws {
    let fm = FileManager.default
    for (game, file) in [("Peacemaker", "Peacemaker.exe"), ("Beach Life", "BeachLife.exe"), ("Crashlands", "Crashlands.exe")] {
        let dir = fm.temporaryDirectory.appending(path: "medium-exe-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        for helper in ["UnityCrashHandler64.exe", "CrashReportClient.exe", "crashpad_handler.exe", "EasyAntiCheat_EOS_Setup.exe", "eac_launcher.exe", "start_eac.exe"] {
            try Data(count: 2_000_000).write(to: dir.appending(path: helper))
        }
        #expect(PEReader.mainExecutable(in: dir, gameName: game) == nil)
        try Data().write(to: dir.appending(path: file))
        #expect(PEReader.mainExecutable(in: dir, gameName: game)?.lastPathComponent == file)
    }
    let new = ["/g/Crashlands.exe", "/g/CrashReportClient.exe"].map { URL(filePath: $0) }
    #expect(PEReader.likely(new, name: "setup_crashlands_1.0").map(\.lastPathComponent) == ["Crashlands.exe"])
}

@Test func storeTextsLoseTheirEntities() {
    #expect(SteamWebAPI.stripHTML("<p>It&#39;s &lt;new&gt;&nbsp;&amp; &#x201E;gut&#8220; &apos;x&apos; &quot;y&quot;</p>") == "It's <new> & \u{201E}gut\u{201C} 'x' \"y\"")
    #expect(SteamWebAPI.stripHTML("&amp;lt; &#99999999;") == "&lt; &#99999999;")
}
