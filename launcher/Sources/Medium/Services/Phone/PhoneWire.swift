import CryptoKit
import Foundation

/// How the phone and Medium talk: android/PROTOCOL.md.
enum PhoneWire {
    static let port: UInt16 = 47630

    static func random(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255) }) }

    static func key(_ secret: Data, salt: Data, _ info: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: salt, info: Data(info.utf8), outputByteCount: 32)
    }

    static func nonce(_ n: UInt64) -> AES.GCM.Nonce {
        try! AES.GCM.Nonce(data: Data(count: 4) + withUnsafeBytes(of: n.bigEndian) { Data($0) })
    }

    static func seal(_ d: Data, _ key: SymmetricKey, _ n: UInt64) -> Data {
        let b = try! AES.GCM.seal(d, using: key, nonce: nonce(n))
        return b.ciphertext + b.tag
    }

    static func open(_ d: Data, _ key: SymmetricKey, _ n: UInt64) -> Data? {
        guard d.count >= 16, let b = try? AES.GCM.SealedBox(nonce: nonce(n), ciphertext: d.dropLast(16), tag: d.suffix(16)) else { return nil }
        return try? AES.GCM.open(b, using: key)
    }

    static func sign(_ secret: Data, _ word: String, _ d: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(word.utf8) + d, using: SymmetricKey(data: secret))).prefix(16)
    }

    static func url64(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// The link in the QR code.
    static func link(hosts: [String], name: String, id: String, key: Data) -> String {
        var c = URLComponents()
        c.scheme = "medium"; c.host = "pair"
        c.queryItems = [.init(name: "h", value: hosts.joined(separator: ",")), .init(name: "p", value: "\(port)"), .init(name: "n", value: name),
                        .init(name: "i", value: id), .init(name: "k", value: url64(key))]
        return c.string ?? ""
    }

    /// This Mac's addresses in the local network, Wi-Fi and cable.
    static var addresses: [String] {
        var out: [String] = [], first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let head = first else { return [] }
        defer { freeifaddrs(first) }
        for p in sequence(first: head, next: { $0.pointee.ifa_next }) {
            let i = p.pointee
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), i.ifa_flags & UInt32(IFF_UP) != 0, i.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  String(cString: i.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { out.append(String(cString: host)) }
        }
        return out
    }
}

/// The state of a controller as Windows' XInput has it.
struct PhonePad: Equatable, Sendable {
    var buttons: UInt16 = 0
    var lt: UInt8 = 0, rt: UInt8 = 0
    var lx: Int16 = 0, ly: Int16 = 0, rx: Int16 = 0, ry: Int16 = 0

    static let bits: [(UInt16, PadButton)] = [(0x1, .up), (0x2, .down), (0x4, .left), (0x8, .right), (0x10, .start), (0x20, .back), (0x40, .ls), (0x80, .rs),
                                              (0x100, .lb), (0x200, .rb), (0x1000, .a), (0x2000, .b), (0x4000, .x), (0x8000, .y)]
    static let guide: UInt16 = 0x400

    init() {}
    init?(_ d: Data) {
        let b = [UInt8](d)
        guard b.count >= 12 else { return nil }
        func word(_ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
        buttons = word(0); lt = b[2]; rt = b[3]
        lx = Int16(bitPattern: word(4)); ly = Int16(bitPattern: word(6)); rx = Int16(bitPattern: word(8)); ry = Int16(bitPattern: word(10))
    }

    var bytes: [UInt8] {
        [UInt8(buttons & 255), UInt8(buttons >> 8), lt, rt] + [lx, ly, rx, ry].flatMap { [UInt8(UInt16(bitPattern: $0) & 255), UInt8(UInt16(bitPattern: $0) >> 8)] }
    }
    var left: SIMD2<Float> { SIMD2(Float(lx), Float(ly)) / 32767 }
    var right: SIMD2<Float> { SIMD2(Float(rx), Float(ry)) / 32767 }

    /// For the question "press the button you mean".
    var pressed: PadButton? { lt > 100 ? .lt : rt > 100 ? .rt : Self.bits.first { buttons & $0.0 != 0 }?.1 }
}

/// The file the games' controller layer maps (rosetta/xinput/xinput.c, PHONE). Written in place: a new file would be another one to the game.
final class PhonePadFile: @unchecked Sendable {
    static let size = 40
    private let p: UnsafeMutableRawPointer
    private var seq: UInt32 = 0, beat: UInt32 = 0, packet: UInt32 = 0

    init?(_ prefix: URL) {
        let url = prefix.appending(path: "drive_c/medium/controllers/phone.state")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = Darwin.open(url.path, O_RDWR | O_CREAT, 0o644)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_size >= Self.size || ftruncate(fd, off_t(Self.size)) == 0,
              let m = mmap(nil, Self.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0), m != MAP_FAILED else { return nil }
        p = m
        beat = p.load(fromByteOffset: 8, as: UInt32.self); packet = p.load(fromByteOffset: 28, as: UInt32.self)
        p.storeBytes(of: 0, toByteOffset: 12, as: UInt32.self); p.storeBytes(of: 0, toByteOffset: 32, as: UInt32.self)
        p.storeBytes(of: 0x4441_504d, as: UInt32.self)
    }

    /// Medium goes: the game sees the controller leave at once.
    func off() { p.storeBytes(of: 0, toByteOffset: 4, as: UInt32.self) }
    deinit { off(); munmap(p, Self.size) }

    func write(_ pad: PhonePad, battery: UInt8) {
        packet &+= 1
        seq &+= 1; p.storeBytes(of: seq, toByteOffset: 12, as: UInt32.self); OSMemoryBarrier()
        pad.bytes.withUnsafeBytes { p.advanced(by: 16).copyMemory(from: $0.baseAddress!, byteCount: 12) }
        p.storeBytes(of: packet, toByteOffset: 28, as: UInt32.self); p.storeBytes(of: UInt32(battery), toByteOffset: 36, as: UInt32.self)
        OSMemoryBarrier(); seq &+= 1; p.storeBytes(of: seq, toByteOffset: 12, as: UInt32.self)
        p.storeBytes(of: 1, toByteOffset: 4, as: UInt32.self)
    }

    /// Tells the game that Medium is still there, and gives what the game wants to feel.
    func tick() -> (UInt16, UInt16) {
        beat &+= 1
        p.storeBytes(of: beat, toByteOffset: 8, as: UInt32.self)
        return (p.load(fromByteOffset: 32, as: UInt16.self), p.load(fromByteOffset: 34, as: UInt16.self))
    }
}
