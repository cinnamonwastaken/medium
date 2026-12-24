import Darwin
import Foundation

struct ChipInfo: Hashable {
    var brand: String          // "Apple M5"
    var generation: Int?       // 5
    /// KosmicKrisp needs M3+ (CLAUDE.md V5, unverified).
    var supportsKosmicKrisp: Bool { (generation ?? 0) >= 3 }
}

enum SystemInfo {
    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func sysctlInt(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return size == 4 ? Int(Int32(truncatingIfNeeded: value)) : Int(value)
    }

    static var chip: ChipInfo {
        let brand = sysctlString("machdep.cpu.brand_string") ?? L("Unbekannt")
        let gen = brand.split(separator: " ").first { $0.hasPrefix("M") }
            .flatMap { Int($0.dropFirst()) }
        return ChipInfo(brand: brand, generation: gen)
    }

    /// 1 if this process runs under Rosetta. Hard rule: must be 0.
    static var selfTranslated: Bool { (sysctlInt("sysctl.proc_translated") ?? 0) == 1 }

    /// Whether another process runs under Rosetta (P_TRANSLATED in kinfo_proc).
    static func isTranslated(pid: pid_t) -> Bool? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let P_TRANSLATED: Int32 = 0x0002_0000
        return info.kp_proc.p_flag & P_TRANSLATED != 0
    }

    static var osVersion: OperatingSystemVersion { ProcessInfo.processInfo.operatingSystemVersion }
    static var osVersionString: String {
        let v = osVersion
        return "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
    }
}

// MARK: - System check

struct SystemCheck: Identifiable, Hashable {
    enum State: Hashable { case pass, warn, fail }
    var id: String
    var title: String
    var value: String
    var state: State
    var detail: String

    static func all() -> [SystemCheck] {
        let os = SystemInfo.osVersion
        let chip = SystemInfo.chip
        let page = SystemInfo.sysctlInt("hw.pagesize") ?? 0
        let lrcpc = SystemInfo.sysctlInt("hw.optional.arm.FEAT_LRCPC") == 1
        let lrcpc2 = SystemInfo.sysctlInt("hw.optional.arm.FEAT_LRCPC2") == 1
        let hv = SystemInfo.sysctlInt("kern.hv_support") == 1
        let isARM = SystemInfo.sysctlInt("hw.optional.arm64") == 1

        return [
            SystemCheck(id: "os", title: "macOS-Version", value: SystemInfo.osVersionString,
                        state: os.majorVersion >= 27 ? .pass : .fail,
                        detail: L("Native arm64-Wine und der x18-ABI-Modus brauchen macOS 27 oder neuer.")),
            SystemCheck(id: "chip", title: L("Chip"), value: chip.brand,
                        state: isARM ? .pass : .fail,
                        detail: L("Medium läuft nur auf Apple Silicon. Intel-Macs werden nicht unterstützt.")),
            SystemCheck(id: "rosetta", title: "Rosetta", value: SystemInfo.selfTranslated ? L("Aktiv") : L("Nicht verwendet"),
                        state: SystemInfo.selfTranslated ? .fail : .pass,
                        detail: L("Medium und jeder gestartete Prozess müssen nativ arm64 laufen. Medium prüft das bei jedem Start eines Spiels.")),
            SystemCheck(id: "d3d12", title: L("D3D12- und Vulkan-Treiber"),
                        value: chip.supportsKosmicKrisp ? "KosmicKrisp" : "MoltenVK",
                        state: chip.supportsKosmicKrisp ? .pass : .warn,
                        detail: L("Ab M3 wird KosmicKrisp verwendet. M1 und M2 nutzen MoltenVK, dem einige Funktionen fehlen.")),
            SystemCheck(id: "lrcpc", title: "LRCPC / LRCPC2", value: lrcpc && lrcpc2 ? L("Vorhanden") : L("Fehlt"),
                        state: lrcpc && lrcpc2 ? .pass : .warn,
                        detail: L("FEX nutzt diese Befehle, um die x86-Speicherordnung (TSO) ohne teure Speicherbarrieren nachzubilden.")),
            SystemCheck(id: "page", title: L("Seitengröße"), value: page > 0 ? "\(page / 1024) KB" : L("Unbekannt"),
                        state: page == 16384 ? .warn : .pass,
                        detail: L("Windows erwartet 4-KB-Seiten. Mit 16 KB können einzelne Spiele oder Kopierschutz-Systeme Probleme haben.")),
            SystemCheck(id: "hv", title: "Hypervisor", value: hv ? L("Verfügbar") : L("Nicht verfügbar"),
                        state: hv ? .pass : .warn,
                        detail: L("Nur für den Forschungspfad D (Hardware-TSO in einer vCPU) nötig, nicht für normales Spielen.")),
        ]
    }
}
