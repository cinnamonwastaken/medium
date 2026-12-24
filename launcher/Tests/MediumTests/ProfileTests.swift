import Testing
import Foundation
@testable import Medium

@Test func tomlRoundTrip() {
    var p = GameProfile()
    p.tso = .full; p.multiblock = false; p.d3d11 = .wined3d
    p.vulkanDriver = .moltenvk; p.metalHUD = true; p.msync = false; p.retina = true
    let back = ProfileEnvironment.profile(fromTOML: ProfileEnvironment.toml(p, exeName: "game.exe"))
    #expect(back == p)
}

@Test func defaultTOMLFileParses() throws {
    let url = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../profiles/_default.toml").standardized
    let p = ProfileEnvironment.profile(fromTOML: try String(contentsOf: url, encoding: .utf8))
    #expect(p == GameProfile())
}

@Test func tsoModesMapToFEXEnv() {
    let chip = ChipInfo(brand: "Apple M5", generation: 5)
    func env(_ m: TSOMode) -> [String: String] {
        var p = GameProfile(); p.tso = m
        return ProfileEnvironment.environment(for: p, prefix: URL(filePath: "/tmp/x"), runtime: RuntimeLayout(), chip: chip)
    }
    #expect(env(.full)["FEX_TSOENABLED"] == "1" && env(.full)["FEX_VECTORTSOENABLED"] == "1")
    #expect(env(.relaxed)["FEX_TSOENABLED"] == "1" && env(.relaxed)["FEX_MEMCPYSETTSOENABLED"] == "0")
    #expect(env(.off)["FEX_TSOENABLED"] == "0")
}

@Test func chipGeneration() {
    #expect(ChipInfo(brand: "Apple M2 Pro", generation: 2).supportsKosmicKrisp == false)
    #expect(SystemInfo.selfTranslated == false)
}

@Test func batteryCapsFrameRateAndCachesShaders() {
    let chip = ChipInfo(brand: "Apple M5", generation: 5)
    var p = GameProfile(); p.retina = true; p.metalHUD = true
    let battery = PowerState(onBattery: true, lowPowerMode: false, displayMaxFPS: 120)
    let env = ProfileEnvironment.environment(for: p, prefix: URL(filePath: "/tmp/x"), runtime: RuntimeLayout(),
                                             chip: chip, power: battery, cacheKey: "test")
    #expect(env["DXMT_CONFIG"] == "d3d11.preferredMaxFrameRate=60")
    #expect(env["MEDIUM_RETINA"] == "0" && env["MTL_HUD_ENABLED"] == nil)
    #expect(env["VKD3D_SHADER_CACHE_PATH"]?.hasSuffix("/test") == true)

    let ac = PowerState(onBattery: false, lowPowerMode: false, displayMaxFPS: 120)
    let full = ProfileEnvironment.environment(for: p, prefix: URL(filePath: "/tmp/x"), runtime: RuntimeLayout(), chip: chip, power: ac)
    #expect(full["DXMT_CONFIG"] == nil && full["MEDIUM_RETINA"] == "1")

    p.fpsLimit = 40
    let capped = ProfileEnvironment.environment(for: p, prefix: URL(filePath: "/tmp/x"), runtime: RuntimeLayout(), chip: chip, power: battery)
    #expect(capped["DXMT_CONFIG"] == "d3d11.preferredMaxFrameRate=40")
    #expect(PowerState(onBattery: true, lowPowerMode: false, displayMaxFPS: 60).batteryFPSLimit == 60)
}

@Test func rosettaAppliesTheProfile() {
    var p = GameProfile(); p.metalHUD = true; p.metalFXUpscaling = true; p.fpsLimit = 90
    let ac = PowerState(onBattery: false, lowPowerMode: false, displayMaxFPS: 120)
    let env = ProfileEnvironment.rosetta(p, power: ac)
    #expect(env["DXMT_CONFIG"] == nil && ProfileEnvironment.dxmtConfig(p, power: ac) == "d3d11.preferredMaxFrameRate = 90\n")
    #expect(env["DXMT_METALFX_SPATIAL_SWAPCHAIN"] == "1" && env["MTL_HUD_ENABLED"] == "1")

    let battery = PowerState(onBattery: true, lowPowerMode: false, displayMaxFPS: 120)
    #expect(ProfileEnvironment.dxmtConfig(p, power: battery) == "d3d11.preferredMaxFrameRate = 60\n")
    // "Save energy on battery" switched off in the settings: the game's own limit counts.
    let off = PowerState(onBattery: true, lowPowerMode: true, displayMaxFPS: 120, savingAllowed: false)
    #expect(ProfileEnvironment.dxmtConfig(p, power: off) == "d3d11.preferredMaxFrameRate = 90\n")
}

@Test func olderLibraryFileStillLoads() throws {
    // Written before fpsLimit existed, with a TSO value this version doesn't know and one broken entry.
    let json = """
    {"games":[{"id":"8C1F4E52-0D9A-4B0F-9E57-3A4D2B1C0E01","name":"Alt","exePath":"/x/alt.exe",
               "bottleID":"5B2A9C11-7E3D-4F60-8A21-6C9E0D4B3F02","favorite":true,
               "profile":{"tso":"turbo","multiblock":false,"d3d11":"dxmt","vulkanDriver":"auto",
                          "metalHUD":false,"metalFXUpscaling":false,"msync":true,"retina":false}},
              {"name":"kaputt"}],
     "bottles":[{"id":"5B2A9C11-7E3D-4F60-8A21-6C9E0D4B3F02","name":"Standard"}]}
    """
    let snap = try JSONDecoder().decode(LibrarySnapshot.self, from: Data(json.utf8))
    #expect(snap.games.count == 1)
    #expect(snap.skipped == 1)
    let g = try #require(snap.games.first)
    #expect(g.favorite)
    #expect(g.profile.tso == .relaxed)        // unknown value → default
    #expect(g.profile.multiblock == false)    // known value kept
    #expect(g.profile.fpsLimit == 0)          // missing key → default
    #expect(snap.bottles.first?.windowsVersion == .win10)
}
