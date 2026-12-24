import Foundation

/// Where the Linux VM (Path B) and the host programs it needs live.
/// The VM's own files are under ~/Library/Application Support/Medium/VM. Host programs come from the
/// runtime folder (Runtime/vm), then from the app bundle, then, for development builds, from this
/// repository's build/ folder and Homebrew.
struct VMLayout {
    var dir: URL = Paths.support.appending(path: "VM", directoryHint: .isDirectory)
    var disk: URL { dir.appending(path: "disk.qcow2") }
    var seed: URL { dir.appending(path: "seed.iso") }
    var key: URL { dir.appending(path: "id_ed25519") }
    var socket: URL { dir.appending(path: "net.sock") }
    var console: URL { dir.appending(path: "console.log") }
    var log: URL { dir.appending(path: "medium-vm.log") }
    /// Written after the guest setup finished; holds the setup version.
    var setupDone: URL { dir.appending(path: "setup-done") }
    /// gvproxy forwards this host port to the guest's SSH.
    let sshPort = 2230
    /// Guest path of Paths.bottles (virtio-fs tag "bottles", see vm/guest/setup.sh).
    static let guestBottles = "/mnt/bottles"

    /// Bump when vm/guest/setup.sh changes in a way existing VMs need.
    static let setupVersion = "6"  // bump when vm/guest/setup.sh changes

    /// Fedora 45 Cloud Base (aarch64), checked against the SHA-256 from Fedora's CHECKSUM file.
    static let imageName = "Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2"
    static let imageURL = URL(string: "https://download.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/\(imageName)")!
    static let imageSHA256 = "1632acc8bc14d45b6c9596a0acc71b070d3748d1abdcf1a519be5c983bb0286c"
    static let imageSize: Int64 = 596_705_280

    /// Set up at all (by any Medium version); the guest scripts are refreshed on the next start.
    var isSetUp: Bool { FileManager.default.fileExists(atPath: setupDone.path) }
    /// Set up with the current guest scripts.
    var isCurrent: Bool {
        (try? String(contentsOf: setupDone, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == Self.setupVersion
            && FileManager.default.fileExists(atPath: disk.path)
    }

    // MARK: Host programs

    /// The repository root when the app runs from build/Medium.app (development builds).
    static let devRoot: URL? = {
        let root = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        return FileManager.default.fileExists(atPath: root.appending(path: "vm/guest/setup.sh").path) ? root : nil
    }()

    private static func first(_ candidates: [URL?]) -> URL? {
        candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private var runtimeVM: URL { Paths.runtime.appending(path: "vm", directoryHint: .isDirectory) }
    private var helpers: URL { Bundle.main.bundleURL.appending(path: "Contents/Helpers", directoryHint: .isDirectory) }

    var vmBinary: URL? {
        Self.first([runtimeVM.appending(path: "medium-vm"), helpers.appending(path: "medium-vm"),
                    Self.devRoot?.appending(path: "build/medium-vm/medium-vm")])
    }
    var firmware: URL? {
        Self.first([runtimeVM.appending(path: "KRUN_EFI.silent.fd"), URL(filePath: "/opt/homebrew/share/krunkit/KRUN_EFI.silent.fd")])
    }
    var gvproxy: URL? {
        Self.first([runtimeVM.appending(path: "gvproxy"), helpers.appending(path: "gvproxy"),
                    URL(filePath: "/opt/homebrew/opt/podman/libexec/podman/gvproxy"), URL(filePath: "/opt/homebrew/bin/gvproxy")])
    }
    var qemuImg: URL? {
        Self.first([runtimeVM.appending(path: "qemu-img"), URL(filePath: "/opt/homebrew/bin/qemu-img")])
    }
    /// Folder with libvulkan.1.dylib (libkrun's virglrenderer loads it at run time).
    var vulkanLoaderDir: URL? {
        Self.first([runtimeVM.appending(path: "lib/libvulkan.1.dylib"), URL(filePath: "/opt/homebrew/opt/vulkan-loader/lib/libvulkan.1.dylib")])?
            .deletingLastPathComponent()
    }
    /// KosmicKrisp from M3 on, MoltenVK below (CLAUDE.md, hardware floor).
    func vulkanICD(chip: ChipInfo) -> URL? {
        if chip.supportsKosmicKrisp {
            return Self.first([Paths.runtime.appending(path: "kosmickrisp/kosmickrisp_icd.json"),
                               Self.devRoot?.appending(path: "build/runtime/stage/kosmickrisp/kosmickrisp_icd.json")])
        }
        return Self.first([Paths.runtime.appending(path: "moltenvk/MoltenVK_icd.json"),
                           URL(filePath: "/opt/homebrew/etc/vulkan/icd.d/MoltenVK_icd.json")])
    }
    var guestSetupScript: URL? {
        Self.first([Bundle.main.url(forResource: "setup", withExtension: "sh", subdirectory: "vm"),
                    Self.devRoot?.appending(path: "vm/guest/setup.sh")])
    }
    /// Folders setup.sh needs besides itself, as (name in /tmp/medium-guest, bundle folder, repo folder):
    /// the Vulkan layer's source and Medium's Wine patches.
    private static let guestFolders = [("medium-vk-compat", "medium-vk-compat", "vm/guest/medium-vk-compat"),
                                       ("wine-patches", "wine-patches", "patches/wine")]

    /// The text Medium pipes into `bash -s` in the guest: the files of `guestFolders` written to
    /// /tmp/medium-guest/<name> (base64, so any content survives the shell), then setup.sh.
    func guestSetupInput() throws -> Data {
        guard let script = guestSetupScript else { throw CocoaError(.fileNoSuchFile) }
        var text = "rm -rf /tmp/medium-guest && mkdir -p /tmp/medium-guest\n"
        for (name, bundled, repo) in Self.guestFolders {
            guard let dir = Self.first([Bundle.main.url(forResource: bundled, withExtension: nil, subdirectory: "vm"),
                                        Self.devRoot?.appending(path: repo)]) else { continue }
            text += "mkdir -p /tmp/medium-guest/\(name)\n"
            let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
            for file in files where !file.hasPrefix(".") {
                let data = try Data(contentsOf: dir.appending(path: file))
                text += "base64 -d > /tmp/medium-guest/\(name)/\(file) <<'MEDIUM_B64'\n"
                text += data.base64EncodedString(options: [.lineLength76Characters, .endLineWithLineFeed])
                text += "\nMEDIUM_B64\n"
            }
        }
        var out = Data(text.utf8)
        out.append(try Data(contentsOf: script))
        return out
    }

    /// The host programs the VM needs, for the runtime list.
    func tools(chip: ChipInfo) -> [VMTool] {
        let kk = chip.supportsKosmicKrisp
        return [
            VMTool(id: "medium-vm", title: "medium-vm", role: L("VM-Fenster mit libkrun"), symbol: "macwindow", location: vmBinary),
            VMTool(id: "firmware", title: L("EFI-Firmware"), role: L("Startet Linux"), symbol: "memorychip", location: firmware),
            VMTool(id: "gvproxy", title: "gvproxy", role: L("Netzwerk für die VM"), symbol: "network", location: gvproxy),
            VMTool(id: "qemu-img", title: "qemu-img", role: L("Legt die VM-Platte an"), symbol: "internaldrive", location: qemuImg),
            VMTool(id: "vulkan", title: "Vulkan", role: L("Loader für die GPU der VM"), symbol: "cpu", location: vulkanLoaderDir),
            VMTool(id: "icd", title: kk ? "KosmicKrisp" : "MoltenVK", role: "Vulkan → Metal", symbol: "cube", location: vulkanICD(chip: chip)),
            VMTool(id: "setup", title: L("Einrichtung"), role: L("Installiert Wine und FEX in Linux"), symbol: "doc.text", location: guestSetupScript),
        ]
    }

    /// Host programs that are missing, by name, for the UI.
    func missingTools(chip: ChipInfo) -> [String] {
        tools(chip: chip).filter { $0.location == nil }.map(\.title)
    }

    // MARK: Paths between Mac and guest

    /// The guest path of a file inside the shared bottles folder, or nil for any other Mac path.
    static func guestPath(_ mac: URL) -> String? {
        let root = Paths.bottles.standardizedFileURL.path
        let p = mac.standardizedFileURL.path
        guard p == root || p.hasPrefix(root + "/") else { return nil }
        return guestBottles + p.dropFirst(root.count)
    }

    static func guestPrefix(_ bottle: Bottle) -> String { guestBottles + "/" + bottle.id.uuidString }
}

/// One host program the VM depends on.
struct VMTool: Identifiable, Hashable {
    var id: String
    var title: String
    var role: String
    var symbol: String
    var location: URL?
}
