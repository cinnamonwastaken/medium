import CryptoKit
import Foundation

/// Medium's additions to the installed x86-64 Wine: marks it as a game for macOS and puts the
/// controller layer in front of its XInput DLLs. Both keep Wine's originals and are safe to repeat.
extension RosettaRuntime {

    // MARK: Game Mode

    /// The program every Windows process runs in; its embedded Info.plist is what macOS reads.
    nonisolated static var loader: URL { root.appending(path: "wine/lib/wine/x86_64-unix/wine") }

    /// macOS only looks for games in app bundles: with the marks inside a bare program it logged none
    /// (gamepolicyd), the same program inside a bundle was found. So the marked loader moves into
    /// Wine.app next to its old place, which becomes a link to it. Wine's own copy stays as wine.orig.
    @discardableResult
    nonisolated static func bundleLoader(_ url: URL = loader) -> Bool {
        let fm = FileManager.default, dir = url.deletingLastPathComponent()
        let contents = dir.appending(path: "Wine.app/Contents", directoryHint: .isDirectory)
        let bundled = contents.appending(path: "MacOS/wine")
        if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil { return fm.isExecutableFile(atPath: bundled.path) }
        guard markAsGame(url) else { return false }
        do {
            try? fm.removeItem(at: dir.appending(path: "Wine.app"))
            try fm.createDirectory(at: bundled.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: url, to: bundled)
            // The loader looks for ntdll.so next to itself.
            try fm.createSymbolicLink(atPath: contents.appending(path: "MacOS/ntdll.so").path, withDestinationPath: "../../../ntdll.so")
            guard let plist = LoaderPatch.embeddedInfo(in: try Data(contentsOf: bundled)) else { return false }
            try plist.write(to: contents.appending(path: "Info.plist"))   // the same bytes, or the signature does not match
            // rename() swaps in one step: there is never a moment without a loader.
            let link = url.appendingPathExtension("link")
            try? fm.removeItem(at: link)
            try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "Wine.app/Contents/MacOS/wine")
            return rename(link.path, url.path) == 0
        } catch { return false }
    }

    /// Lets macOS treat Windows games as games, so Game Mode can turn on in full screen. A new file
    /// takes the old one's place, so running programs keep theirs.
    @discardableResult
    nonisolated static func markAsGame(_ url: URL = loader) -> Bool {
        guard let old = try? Data(contentsOf: url) else { return false }
        if old.range(of: Data("LSSupportsGameMode".utf8)) != nil { return true }
        guard let new = LoaderPatch.addingGameKeys(to: old) else { return false }
        let fm = FileManager.default
        let orig = url.appendingPathExtension("orig"), part = url.appendingPathExtension("part")
        do {
            if !fm.fileExists(atPath: orig.path) { try fm.copyItem(at: url, to: orig) }
            try new.write(to: part)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: part.path)
            _ = try fm.replaceItemAt(url, withItemAt: part)
            return true
        } catch { return false }
    }

    // MARK: Controller layer

    nonisolated static var controllerLayer: URL? {
        [Bundle.main.resourceURL?.appending(path: "rosetta/xinput"), VMLayout.devRoot?.appending(path: "build/rosetta/xinput")]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Puts rosetta/xinput's DLLs in place of Wine's xinput1_3 and xinput1_4. Wine's own stay next to
    /// them as xinput1_x_wine.dll, without the builtin mark (see xinput.c).
    @discardableResult
    nonisolated static func installControllerLayer(from layer: URL? = controllerLayer,
                                                   into lib: URL = root.appending(path: "wine/lib/wine")) -> Bool {
        guard let layer else { return false }
        var done = true
        for arch in ["x86_64-windows", "i386-windows"] {
            for name in ["xinput1_3", "xinput1_4"] {
                let target = lib.appending(path: "\(arch)/\(name).dll")
                let copy = lib.appending(path: "\(arch)/\(name)_wine.dll")
                guard let ours = try? Data(contentsOf: layer.appending(path: "\(arch)/\(name).dll")),
                      let current = try? Data(contentsOf: target) else { done = false; continue }
                if ours == current { continue }
                do {
                    // Medium's own layer names its map folder; anything else is Wine's file.
                    if !isControllerLayer(current) {
                        var wine = current
                        wine.replaceSubrange(0x40..<0x50, with: Data(count: 16))
                        try wine.write(to: copy, options: .atomic)
                    }
                    guard FileManager.default.fileExists(atPath: copy.path) else { done = false; continue }
                    try ours.write(to: target, options: .atomic)
                } catch { done = false }
            }
        }
        return done
    }

    private nonisolated static func isControllerLayer(_ dll: Data) -> Bool {
        dll.range(of: "\\medium\\controllers\\".data(using: .utf16LittleEndian)!) != nil
    }
}

/// Rewrites the Info.plist embedded in Wine's loader and renews the hashes of its ad-hoc signature,
/// so no developer tools are needed on the user's Mac.
enum LoaderPatch {
    private static let infoPlist = """
    <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>\
    <key>CFBundleExecutable</key><string>wine</string>\
    <key>CFBundleIdentifier</key><string>org.winehq.wine</string>\
    <key>CFBundleName</key><string>Wine</string>\
    <key>CFBundlePackageType</key><string>APPL</string>\
    <key>CFBundleVersion</key><string>11.23</string>\
    <key>CFBundleShortVersionString</key><string>11.23</string>\
    <key>NSPrincipalClass</key><string>WineApplication</string>\
    <key>LSUIElement</key><string>1</string>\
    <key>LSApplicationCategoryType</key><string>public.app-category.games</string>\
    <key>LSSupportsGameMode</key><true/><key>GCSupportsGameMode</key><true/>\
    </dict></plist>
    """

    /// The Info.plist section as it stands in the file.
    static func embeddedInfo(in d: Data) -> Data? {
        guard let start = d.range(of: Data(#"<?xml version="1.0" encoding="UTF-8"?><plist"#.utf8)),
              let end = d.range(of: Data("</plist>".utf8), in: start.lowerBound..<d.endIndex) else { return nil }
        var stop = end.upperBound
        while stop < d.endIndex, d[stop] == 0x20 { stop += 1 }   // addingGameKeys pads with spaces
        return d[start.lowerBound..<stop]
    }

    static func addingGameKeys(to file: Data) -> Data? {
        var d = Data(file)
        func le(_ o: Int) -> Int? { o >= 0 && o + 4 <= d.count ? (0..<4).reduce(0) { $0 | Int(d[o + $1]) << (8 * $1) } : nil }
        func be(_ o: Int) -> Int? { o >= 0 && o + 4 <= d.count ? (0..<4).reduce(0) { $0 << 8 | Int(d[o + $1]) } : nil }
        func name(_ o: Int) -> String { String(decoding: d[o..<o + 16].prefix { $0 != 0 }, as: UTF8.self) }
        guard le(0) == 0xFEED_FACF, let commands = le(16) else { return nil }

        var plist: Range<Int>?, signature: Int?
        var p = 32
        for _ in 0..<commands {
            guard let cmd = le(p), let size = le(p + 4), size >= 8, p + size <= d.count else { return nil }
            if cmd == 0x19, let sections = le(p + 64) {
                for i in 0..<sections where p + 72 + 80 * (i + 1) <= p + size {
                    let s = p + 72 + 80 * i
                    if name(s) == "__info_plist", let len = le(s + 40), let off = le(s + 48), off + len <= d.count { plist = off..<off + len }
                }
            } else if cmd == 0x1D { signature = le(p + 8) }
            p += size
        }
        let text = Data(infoPlist.utf8)
        guard let plist, let signature, text.count <= plist.count else { return nil }
        d.replaceSubrange(plist, with: text + Data(repeating: 0x20, count: plist.count - text.count))

        // The code directory: SHA-256 per page, and one for the Info.plist (special slot 1).
        guard be(signature) == 0xFADE_0CC0, let blobs = be(signature + 8) else { return nil }
        var renewed = false
        for i in 0..<blobs {
            guard let off = be(signature + 16 + 8 * i) else { return nil }
            let cd = signature + off
            guard be(cd) == 0xFADE_0C02 else { continue }
            guard let hashes = be(cd + 16), let special = be(cd + 24), let pages = be(cd + 28), let limit = be(cd + 32),
                  cd + 40 <= d.count, d[cd + 36] == 32, d[cd + 37] == 2, d[cd + 39] == 12, special >= 1,
                  limit <= d.count, cd + hashes + 32 * pages <= d.count else { return nil }
            for page in 0..<pages {
                let range = page * 4096..<min((page + 1) * 4096, limit)
                d.replaceSubrange(cd + hashes + 32 * page..<cd + hashes + 32 * (page + 1), with: Data(SHA256.hash(data: d[range])))
            }
            d.replaceSubrange(cd + hashes - 32..<cd + hashes, with: Data(SHA256.hash(data: d[plist])))
            renewed = true
        }
        return renewed ? d : nil
    }
}
