import CryptoKit
import Foundation

/// How the phone and Medium talk: android/PROTOCOL.md.
nonisolated enum Wire {
    static let port: UInt16 = 47630

    static func random(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255) }) }
    static func key(_ secret: Data, salt: Data, _ info: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: salt, info: Data(info.utf8), outputByteCount: 32)
    }
    static func big<T: FixedWidthInteger>(_ n: T) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }
    private static func nonce(_ n: UInt64) throws -> AES.GCM.Nonce { try AES.GCM.Nonce(data: Data(count: 4) + big(n)) }
    static func seal(_ d: Data, _ key: SymmetricKey, _ n: UInt64) throws -> Data {
        let b = try AES.GCM.seal(d, using: key, nonce: nonce(n))
        return b.ciphertext + b.tag
    }
    static func open(_ d: Data, _ key: SymmetricKey, _ n: UInt64) throws -> Data {
        guard d.count >= 16 else { throw Trouble.broken }
        return try AES.GCM.open(AES.GCM.SealedBox(nonce: nonce(n), ciphertext: d.dropLast(16), tag: d.suffix(16)), using: key)
    }
    static func sign(_ secret: Data, _ word: String, _ d: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(word.utf8) + d, using: SymmetricKey(data: secret))).prefix(16)
    }
    static func unurl64(_ s: String) -> Data? {
        let b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: b + String(repeating: "=", count: (4 - b.count % 4) % 4))
    }
    enum Trouble: Error { case broken, late, gone }
}

/// The buttons as Windows' XInput numbers them.
nonisolated enum Btn {
    static let up = 0x1, down = 0x2, left = 0x4, right = 0x8, start = 0x10, back = 0x20, ls = 0x40, rs = 0x80, lb = 0x100, rb = 0x200, guide = 0x400
    static let a = 0x1000, b = 0x2000, x = 0x4000, y = 0x8000
}

nonisolated struct PadState: Equatable, Sendable {
    var buttons = 0, lt = 0, rt = 0
    var lx: Float = 0, ly: Float = 0, rx: Float = 0, ry: Float = 0

    func bytes(battery: UInt8) -> Data {
        func stick(_ v: Float) -> [UInt8] { let n = UInt16(bitPattern: Int16(min(max(v, -1), 1) * 32767)); return [UInt8(n & 255), UInt8(n >> 8)] }
        return Data([UInt8(buttons & 255), UInt8(buttons >> 8 & 255), UInt8(lt), UInt8(rt)] + stick(lx) + stick(ly) + stick(rx) + stick(ry) + [battery, 0])
    }
    /// The screen and a real controller together.
    func with(_ o: PadState) -> PadState {
        PadState(buttons: buttons | o.buttons, lt: max(lt, o.lt), rt: max(rt, o.rt), lx: lx + o.lx, ly: ly + o.ly, rx: rx + o.rx, ry: ry + o.ry)
    }
}
