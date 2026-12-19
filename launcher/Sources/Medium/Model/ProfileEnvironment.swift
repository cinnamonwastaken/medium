import Foundation

/// Turns a profile into TOML (for profiles/) and into the environment Wine/FEX/DXMT read.
/// Option names follow upstream docs; whether each one has the intended effect in the
/// arm64 macOS stack is unverified (CLAUDE.md V2, V4, V7).
enum ProfileEnvironment {

    static func toml(_ p: GameProfile, exeName: String) -> String {
        """
        # Medium profile for \(exeName). Keys override profiles/_default.toml.

        [fex]
        tso = "\(p.tso.rawValue)"
        multiblock = \(p.multiblock)

        [graphics]
        d3d11 = "\(p.d3d11.rawValue)"
        d3d12 = "vkd3d"
        vulkan_driver = "\(p.vulkanDriver.rawValue)"
        metal_hud = \(p.metalHUD)
        metalfx_upscaling = \(p.metalFXUpscaling)

        [wine]
        msync = \(p.msync)
        retina = \(p.retina)
        fps_limit = \(p.fpsLimit)

        """
    }

    /// Minimal reader for the flat TOML we write ourselves (section.key = value).
    static func profile(fromTOML text: String) -> GameProfile {
        var p = GameProfile()
        var section = ""
        for raw in text.split(separator: "\n") {
            let line = raw.split(separator: "#", maxSplits: 1).first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if line.isEmpty { continue }
            if line.hasPrefix("[") { section = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]")); continue }
            let kv = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2 else { continue }
            let value = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let bool = value == "true"
            switch "\(section).\(kv[0])" {
            case "fex.tso": p.tso = TSOMode(rawValue: value) ?? p.tso
            case "fex.multiblock": p.multiblock = bool
            case "graphics.d3d11": p.d3d11 = D3D11Backend(rawValue: value) ?? p.d3d11
            case "graphics.vulkan_driver": p.vulkanDriver = VulkanDriver(rawValue: value) ?? p.vulkanDriver
            case "graphics.metal_hud": p.metalHUD = bool
            case "graphics.metalfx_upscaling": p.metalFXUpscaling = bool
            case "wine.msync": p.msync = bool
            case "wine.retina": p.retina = bool
            case "wine.fps_limit": p.fpsLimit = Int(value) ?? 0
            default: break
            }
        }
        return p
    }

    static func environment(for p: GameProfile, prefix: URL, runtime: RuntimeLayout, chip: ChipInfo,
                            power: PowerState? = nil, cacheKey: String = "default") -> [String: String] {
        var env: [String: String] = [
            "WINEPREFIX": prefix.path,
            "WINEDEBUG": "-all",
            // FEX reads FEX_<Option> from the environment.
            "FEX_TSOENABLED": p.tso == .off ? "0" : "1",
            "FEX_VECTORTSOENABLED": p.tso == .full ? "1" : "0",
            "FEX_MEMCPYSETTSOENABLED": p.tso == .full ? "1" : "0",
            "FEX_MULTIBLOCK": p.multiblock ? "1" : "0",
        ]
        if p.msync { env["WINEMSYNC"] = "1" }
        let saving = power?.saveEnergy == true
        if p.metalHUD && !saving { env["MTL_HUD_ENABLED"] = "1" }

        // Frame cap: the game's own limit, lowered on battery / Low Power Mode. Each layer
        // has its own knob; DXMT's name is unverified (V4), the others follow upstream docs.
        var cap = p.fpsLimit
        if saving, let power { cap = cap == 0 ? power.batteryFPSLimit : min(cap, power.batteryFPSLimit) }
        if cap > 0 {
            for key in ["MEDIUM_FPS_LIMIT", "DXMT_FRAME_RATE", "VKD3D_FRAME_RATE", "DXVK_FRAME_RATE"] { env[key] = String(cap) }
        }
        // Retina costs up to 4x the pixels; never on battery.
        env["MEDIUM_RETINA"] = (p.retina && !saving) ? "1" : "0"

        // Persistent shader caches: compile once, reuse every launch (less stutter, less heat).
        let cache = Paths.shaderCache.appending(path: cacheKey, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        env["VKD3D_SHADER_CACHE_PATH"] = cache.path
        env["DXVK_STATE_CACHE_PATH"] = cache.path
        env["DXMT_SHADER_CACHE_PATH"] = cache.path
        env["MVK_CONFIG_SHADER_CACHE_PATH"] = cache.path
        // DXMT and vkd3d-proton sit in system32 (GameLauncher.installSystemDLLs); pick them or
        // Wine's own builtins explicitly instead of relying on the default load order.
        env["WINEDLLOVERRIDES"] = [
            p.d3d11 == .dxmt ? "d3d11,dxgi,d3d10core=n,b" : "d3d11,dxgi,d3d10core=b",
            "d3d12,d3d12core=n,b",
        ].joined(separator: ";")
        // Bundled FreeType/GnuTLS; the system's own libraries stay the fallback.
        env["DYLD_FALLBACK_LIBRARY_PATH"] = runtime.wineLibs.path + ":/usr/local/lib:/usr/lib"
        let driver: VulkanDriver = p.vulkanDriver == .auto
            ? (chip.supportsKosmicKrisp ? .kosmickrisp : .moltenvk)
            : p.vulkanDriver
        if let icd = runtime.vulkanICD(driver) { env["VK_DRIVER_FILES"] = icd.path }
        return env
    }
}
