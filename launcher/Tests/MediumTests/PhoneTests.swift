import CryptoKit
import Foundation
import Testing
@testable import Medium

/// A phone made of blocking sockets, written after android/PROTOCOL.md.
private final class FakePhone {
    let fd: Int32, id = "test-phone-1"
    var c2s: SymmetricKey!, s2c: SymmetricKey!, udp: SymmetricKey!, out: UInt64 = 0, seen: UInt64 = 0

    static func address() -> sockaddr_in {
        var a = sockaddr_in()
        a.sin_len = 16; a.sin_family = sa_family_t(AF_INET); a.sin_port = PhoneWire.port.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
        return a
    }
    init?() {
        fd = socket(AF_INET, SOCK_STREAM, 0)
        var a = Self.address(), t = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
        guard withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, 16) } }) == 0 else { return nil }
    }
    deinit { close(fd) }
    func raw(_ d: Data) { let f = withUnsafeBytes(of: UInt32(d.count).bigEndian) { Data($0) } + d; f.withUnsafeBytes { _ = send(fd, $0.baseAddress!, f.count, 0) } }
    func read(_ n: Int) -> Data? {
        var b = [UInt8](repeating: 0, count: n), got = 0
        while got < n { let r = recv(fd, &b[got], n - got, 0); if r <= 0 { return nil }; got += r }
        return Data(b)
    }
    func frame() -> Data? { read(4).flatMap { read($0.reduce(0) { $0 << 8 | Int($1) }) } }
    func greet(_ key: Data, pairing: Bool) -> Bool {
        let n = PhoneWire.random(16)
        raw(try! JSONSerialization.data(withJSONObject: ["v": 1, "i": id, "n": n.base64EncodedString(), "pair": pairing] as [String: Any]))
        guard let a = frame(), let m = try? JSONSerialization.jsonObject(with: a) as? [String: Any], let s = (m["n"] as? String).flatMap({ Data(base64Encoded: $0) }) else { return false }
        c2s = PhoneWire.key(key, salt: n + s, "medium c2s"); s2c = PhoneWire.key(key, salt: n + s, "medium s2c"); udp = PhoneWire.key(key, salt: n + s, "medium udp")
        return true
    }
    func say(_ m: [String: Any]) { raw(PhoneWire.seal(try! JSONSerialization.data(withJSONObject: m), c2s, out)); out += 1 }
    func hear() -> [String: Any]? {
        guard let f = frame(), let p = PhoneWire.open(f, s2c, seen) else { return nil }
        seen += 1
        return try? JSONSerialization.jsonObject(with: p) as? [String: Any]
    }
}

private final class Box<T>: @unchecked Sendable {
    private let lock = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
}

@Suite(.serialized) struct PhoneTests {
    @Test func padLayout() throws {
        let d = Data([0x00, 0x14, 7, 255, 0xff, 0x7f, 0x01, 0x80, 0, 0, 0x34, 0x12])
        let p = try #require(PhonePad(d))
        #expect(p.buttons == 0x1400 && p.lt == 7 && p.rt == 255 && p.lx == 32767 && p.ly == -32767 && p.ry == 0x1234)
        #expect(Data(p.bytes) == d)
        #expect(PhonePad(Data(count: 5)) == nil)
    }

    /// The same numbers stand in the tests of the Android app and of the Windows edition.
    @Test func sameKeysEverywhere() {
        let secret = Data(0..<32), salt = Data(100..<132)
        let k = PhoneWire.key(secret, salt: salt, "medium c2s")
        #expect(PhoneWire.seal(Data("hello".utf8), k, 258).map { String(format: "%02x", $0) }.joined() == PhoneTests.sealed)
        #expect(PhoneWire.sign(secret, "find", Data(0..<16)).map { String(format: "%02x", $0) }.joined() == PhoneTests.signed)
    }
    static let sealed = "0d9b76c99dac35b0044a40a2a13e7749e6ec77a3da", signed = "b0d8d332d42b175dba3c2326faf5a209"

    @Test func sharedFile() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "phone-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "drive_c/medium/controllers/phone.state")
        var p = PhonePad(); p.buttons = 0x1000; p.rx = -5
        do {
            let f = try #require(PhonePadFile(dir))
            f.write(p, battery: 80)
            #expect(f.tick() == (0, 0))
            let d = [UInt8](try Data(contentsOf: url))
            #expect(d.count == PhonePadFile.size && d[4] == 1 && d[8] == 1 && d[12] == 2 && Array(d[16..<28]) == p.bytes && d[36] == 80)
            // The game asks for a buzz.
            let h = try FileHandle(forWritingTo: url); try h.seek(toOffset: 32); h.write(Data([1, 2, 3, 4])); try h.close()
            #expect(f.tick() == (0x201, 0x403))
        }
        #expect(try Data(contentsOf: url)[4] == 0)
    }

    @Test func givesOnlyTheGamesFolder() throws {
        let home = URL(filePath: "/Users/x")
        func root(_ s: String) -> String? { PhoneFiles.root(of: URL(filePath: s), home: home)?.path }
        #expect(root("/Users/x/Downloads/setup.exe") == nil && root("/Users/x/a.exe") == nil && root("/Users/x/Games/a.exe") == nil && root("/Volumes/Stick/a.exe") == nil)
        #expect(root("/Users/x/B/drive_c/a.exe") == nil && root("/Users/x/Games/Hero/Hero.exe") == "/Users/x/Games/Hero")
        #expect(root("/Users/x/Games/Hero/Hero/Binaries/Win64/Hero-Win64-Shipping.exe") == "/Users/x/Games/Hero/Hero")
        let dir = FileManager.default.temporaryDirectory.appending(path: "files-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appending(path: "Data"), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: dir.appending(path: "Data/a.txt")); try Data("MZ".utf8).write(to: dir.appending(path: "g.exe"))
        try FileManager.default.createSymbolicLink(at: dir.appending(path: "out"), withDestinationURL: URL(filePath: "/etc/hosts"))
        let f = try #require(PhoneFiles.read(dir, exe: dir.appending(path: "g.exe")))
        #expect(f.exe == "g.exe" && f.list.map(\.path).sorted() == ["Data/a.txt", "g.exe"])
        let n = try #require(f.list.firstIndex { $0.path == "Data/a.txt" })
        #expect(f.piece(n, at: 1, size: 3) == Data("ell".utf8) && f.piece(n, at: 4, size: 100) == Data("o".utf8) && f.piece(9, at: 0, size: 1) == nil && f.piece(n, at: 0, size: 2 << 20) == nil)
    }

    @Test func pairsTalksAndSteers() async throws {
        let server = PhoneServer(), secret = PhoneWire.random(32)
        let paired = Box<Phone?>(nil), heard = Box<[String]>([]), pads = Box<[PhonePad]>([])
        server.onPaired = { paired.value = $0 }
        server.onMessage = { l, m in heard.value.append(m["t"] as? String ?? ""); if m["t"] as? String == "echo" { server.post(Data(#"{"t":"yes"}"#.utf8), to: l) } }
        server.onPad = { _, p, _ in pads.value.append(p) }
        server.know([], offer: secret); server.start()
        defer { server.stop() }
        try await Task.sleep(for: .milliseconds(300))

        // Someone with a wrong key gets nothing.
        let stranger = try #require(FakePhone())
        #expect(stranger.greet(PhoneWire.random(32), pairing: true))
        stranger.say(["t": "hello"])
        #expect(stranger.hear() == nil && heard.value.isEmpty)

        let first = try #require(FakePhone())
        #expect(first.greet(secret, pairing: true))
        first.say(["t": "hello", "name": "Test"])
        let welcome = try #require(first.hear())
        let key = try #require((welcome["key"] as? String).flatMap { Data(base64Encoded: $0) })
        #expect(paired.value?.key == key && paired.value?.name == "Test")

        // The picture works once; from now on the phone's own key counts.
        let again = try #require(FakePhone())
        #expect(!again.greet(secret, pairing: true))
        let phone = try #require(FakePhone())
        #expect(phone.greet(key, pairing: false))
        phone.say(["t": "hello"])
        let tag = try #require((phone.hear()?["tag"] as? String).flatMap { Data(base64Encoded: $0) })
        phone.say(["t": "echo"])
        #expect(phone.hear()?["t"] as? String == "yes")

        // Controller packets: an old one that comes again is dropped, so is a changed one.
        let u = socket(AF_INET, SOCK_DGRAM, 0); defer { close(u) }
        func packet(_ n: UInt64, _ buttons: UInt16) -> Data {
            var p = PhonePad(); p.buttons = buttons
            return Data([1]) + tag + withUnsafeBytes(of: n.bigEndian) { Data($0) } + PhoneWire.seal(Data(p.bytes + [50, 0]), phone.udp, n)
        }
        var broken = packet(3, 0x8000); broken[15] ^= 1
        for d in [packet(1, 0x1000), packet(2, 0x2000), packet(1, 0x1000), broken] {
            var a = FakePhone.address()
            _ = d.withUnsafeBytes { b in withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(u, b.baseAddress!, d.count, 0, $0, 16) } } }
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(pads.value.map(\.buttons) == [0x1000, 0x2000])
    }
}
