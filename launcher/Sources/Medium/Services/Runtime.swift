import Foundation

/// The open-source pieces Medium runs on (CLAUDE.md, Path A).
/// Expected under ~/Library/Application Support/Medium/Runtime/<folder>.
struct RuntimeComponent: Identifiable, Hashable {
    enum Kind: String, CaseIterable {
        case wine, fex, dxmt, vkd3d, kosmickrisp, moltenvk
    }
    var kind: Kind
    var id: String { kind.rawValue }
    var status: Status
    var version: String?
    var location: URL?
    var archs: String?

    enum Status: Hashable { case installed, missing, wrongArch, unsupported }

    var title: String {
        switch kind {
        case .wine: "Wine"
        case .fex: "FEX-Emu"
        case .dxmt: "DXMT"
        case .vkd3d: "vkd3d-proton"
        case .kosmickrisp: "KosmicKrisp"
        case .moltenvk: "MoltenVK"
        }
    }
    var role: String {
        switch kind {
        case .wine: L("Windows-Schnittstellen")
        case .fex: "x86/x64 → arm64"
        case .dxmt: "Direct3D 9–11 → Metal"
        case .vkd3d: "Direct3D 12 → Vulkan"
        case .kosmickrisp: L("Vulkan → Metal (ab M3)")
        case .moltenvk: "Vulkan → Metal (M1, M2)"
        }
    }
    var symbol: String {
        switch kind {
        case .wine: "macwindow.on.rectangle"
        case .fex: "cpu"
        case .dxmt: "display"
        case .vkd3d: "square.stack.3d.up"
        case .kosmickrisp: "cube"
        case .moltenvk: "cube.transparent.fill"
        }
    }
    /// Relative path that proves the component is there.
    var probe: String {
        switch kind {
        case .wine: "wine/bin/wine"
        case .fex: "fex/libarm64ecfex.dll"
        case .dxmt: "dxmt/arm64ec/d3d11.dll"
        case .vkd3d: "vkd3d-proton/arm64ec/d3d12.dll"
        case .kosmickrisp: "kosmickrisp/kosmickrisp_icd.json"
        case .moltenvk: "moltenvk/MoltenVK_icd.json"
        }
    }
    var upstream: URL {
        switch kind {
        case .wine: URL(string: "https://gitlab.winehq.org/wine/wine")!
        case .fex: URL(string: "https://github.com/FEX-Emu/FEX")!
        case .dxmt: URL(string: "https://github.com/3Shain/dxmt")!
        case .vkd3d: URL(string: "https://github.com/HansKristian-Work/vkd3d-proton")!
        case .kosmickrisp: URL(string: "https://gitlab.freedesktop.org/mesa/mesa")!
        case .moltenvk: URL(string: "https://github.com/KhronosGroup/MoltenVK")!
        }
    }
}

struct RuntimeLayout {
    var root: URL = Paths.runtime
    var wine: URL { root.appending(path: "wine/bin/wine") }
    var wineserver: URL { root.appending(path: "wine/bin/wineserver") }
    /// FreeType, GnuTLS and their dependencies, bundled by ci/build-runtime.sh.
    var wineLibs: URL { root.appending(path: "wine/lib", directoryHint: .isDirectory) }

    /// PE DLLs that go into a bottle's system32: FEX (the WoW64/ARM64EC emulator) and the
    /// graphics layers. Wine looks for them there; the registry keys point at FEX by name.
    var systemDLLs: [URL] {
        let fm = FileManager.default
        return ["fex", "dxmt/arm64ec", "vkd3d-proton/arm64ec"].flatMap { dir in
            let folder = root.appending(path: dir, directoryHint: .isDirectory)
            return ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension.lowercased() == "dll" }
        }
    }

    func vulkanICD(_ driver: VulkanDriver) -> URL? {
        let url: URL
        switch driver {
        case .kosmickrisp: url = root.appending(path: "kosmickrisp/kosmickrisp_icd.json")
        case .moltenvk: url = root.appending(path: "moltenvk/MoltenVK_icd.json")
        case .auto: return nil
        }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func scan(chip: ChipInfo) -> [RuntimeComponent] {
        RuntimeComponent.Kind.allCases.map { kind in
            var c = RuntimeComponent(kind: kind, status: .missing)
            if kind == .kosmickrisp && !chip.supportsKosmicKrisp { c.status = .unsupported }
            let url = root.appending(path: c.probe)
            guard FileManager.default.fileExists(atPath: url.path) else { return c }
            c.location = url
            c.status = .installed
            if kind == .wine {
                // Hard rule 1: the Mach-O must be arm64-only.
                let archs = Shell.run("/usr/bin/lipo", ["-archs", url.path])?.trimmingCharacters(in: .whitespacesAndNewlines)
                c.archs = archs
                if let archs, archs.contains("x86_64") || !archs.contains("arm64") { c.status = .wrongArch }
                c.version = Shell.run(url.path, ["--version"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let v = try? String(contentsOf: url.deletingLastPathComponent().appending(path: "VERSION"), encoding: .utf8) {
                c.version = v.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return c
        }
    }
}

enum Shell {
    /// Runs a short command and returns stdout, or nil if it could not start or failed.
    static func run(_ path: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(filePath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let said = out.fileHandleForReading.readDataToEndOfFile()   // before waiting: a full pipe would stop the program for good
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(data: said, encoding: .utf8) : nil
    }
}
