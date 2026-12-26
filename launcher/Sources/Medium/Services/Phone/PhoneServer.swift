import CryptoKit
import Foundation
import Network
import os

/// A paired phone.
struct Phone: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var key: Data
    var seen: Date
}

/// Listens in the local network for paired phones. Everything here runs on `queue`; what concerns the app goes to `PhoneLink`.
final class PhoneServer: @unchecked Sendable {
    /// One connected phone.
    final class Link: @unchecked Sendable {
        let connection: NWConnection
        let tag = PhoneWire.random(4)
        /// Set on the server's queue, read by the app too.
        var phone: Phone? { get { known.withLock { $0 } } set { known.withLock { $0 = newValue } } }
        private let known = OSAllocatedUnfairLock<Phone?>(initialState: nil)
        var c2s: SymmetricKey?, s2c: SymmetricKey?, udp: SymmetricKey?
        var received: UInt64 = 0, sent: UInt64 = 0, lastPacket: UInt64?
        /// The first frame opened, so it is really that phone.
        var proven = false
        /// Answered with the code on the screen instead of a key of its own.
        var pairing = false
        let born = ContinuousClock.now
        var heard = Date.distantPast
        /// The game this line fetches, once Medium has allowed it.
        var files: PhoneFiles?
        init(_ c: NWConnection) { connection = c }
    }

    let queue = DispatchQueue(label: "medium.phone", qos: .userInteractive)
    private var listener: NWListener?
    private var wanted = false
    private var socket: Int32 = -1
    private var reader: DispatchSourceRead?
    private var links: [ObjectIdentifier: Link] = [:]
    /// Phones by id, and the key a QR code on the screen offers.
    private var phones: [String: Phone] = [:]
    private var offer: Data?

    var onMessage: (@Sendable (Link, [String: Any]) -> Void)?
    var onClosed: (@Sendable (Link) -> Void)?
    /// The phone was paired with the QR code and now has a key of its own.
    var onPaired: (@Sendable (Phone) -> Void)?
    var onPad: ((Link, PhonePad, UInt8) -> Void)?
    var onFailed: (@Sendable (String) -> Void)?
    var onReady: (@Sendable () -> Void)?

    func know(_ list: [Phone], offer: Data?) {
        queue.async {
            self.phones = Dictionary(list.map { ($0.id, $0) }) { $1 }
            self.offer = offer
            for l in self.links.values { if let p = l.phone, self.phones[p.id] == nil, l.proven, p.key != offer { l.connection.cancel() } }
        }
    }

    func start() {
        queue.async {
            self.wanted = true
            self.openSocket()
            guard self.listener == nil else { return }
            let tcp = NWProtocolTCP.Options()
            tcp.noDelay = true; tcp.enableKeepalive = true; tcp.keepaliveIdle = 5; tcp.keepaliveInterval = 3; tcp.keepaliveCount = 3
            let par = NWParameters(tls: nil, tcp: tcp)
            par.allowLocalEndpointReuse = true
            guard let l = try? NWListener(using: par, on: NWEndpoint.Port(rawValue: PhoneWire.port)!) else { self.again(); return }
            self.listener = l
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self] s in 
                switch s {
                case .ready: self?.listening = true; self?.ready()
                case .failed: self?.listening = false; self?.listener?.cancel(); self?.listener = nil; self?.again()
                default: break
                }
            }
            l.start(queue: self.queue)
        }
    }

    /// The port may still be busy for a moment, e.g. after a quick restart of Medium: it tries on.
    private func again() {
        onFailed?("port")
        guard !retrying else { return }
        retrying = true
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.retrying = false; if let self, self.wanted { self.start() } }
    }
    private var listening = false, retrying = false
    private func ready() { if listening, socket >= 0 { onReady?() } }

    func stop() {
        queue.async {
            self.wanted = false
            self.listener?.cancel(); self.listener = nil; self.listening = false
            self.links.values.forEach { $0.connection.cancel() }
            self.reader?.cancel(); self.reader = nil; self.socket = -1
        }
    }

    // MARK: Commands

    private func accept(_ c: NWConnection) {
        guard links.values.count(where: \.proven) < 8 else { c.cancel(); return }
        // Lines that say nothing must not keep a phone out: the oldest one makes room.
        let open = links.filter { !$0.value.proven }
        if open.count >= 8, let old = open.min(by: { $0.value.born < $1.value.born }) { links[old.key] = nil; old.value.connection.cancel() }
        let l = Link(c), id = ObjectIdentifier(l)
        links[id] = l
        c.stateUpdateHandler = { [weak self, weak l, weak c] s in
            guard let self, let l else { return }
            switch s {
            case .failed, .cancelled: if self.links.removeValue(forKey: id) != nil { if l.proven { self.onClosed?(l) } }; if case .failed = s { c?.cancel() }
            default: break
            }
        }
        c.start(queue: queue)
        read(l)
        // Whoever only holds the line open is no phone.
        queue.asyncAfter(deadline: .now() + 8) { [weak l] in if let l, !l.proven { l.connection.cancel() } }
    }

    private func read(_ l: Link) {
        l.connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] d, _, _, _ in
            guard let self, let d, d.count == 4 else { l.connection.cancel(); return }
            let n = d.reduce(0) { $0 << 8 | Int($1) }
            guard n > 0, n <= (l.proven ? 262_144 : 2_048) else { l.connection.cancel(); return }
            l.connection.receive(minimumIncompleteLength: n, maximumLength: n) { body, _, _, _ in
                guard let body, body.count == n, self.take(body, l) else { l.connection.cancel(); return }
                self.read(l)
            }
        }
    }

    private func take(_ d: Data, _ l: Link) -> Bool {
        guard let c2s = l.c2s else { return greet(d, l) }
        guard let plain = PhoneWire.open(d, c2s, l.received), let m = try? JSONSerialization.jsonObject(with: plain) as? [String: Any], let p = l.phone else { return false }
        l.received += 1
        if !l.proven {
            guard !l.pairing || p.key == offer else { return false }   // the code was closed meanwhile
            l.proven = true
            var welcome: [String: Any] = ["t": "welcome", "name": Self.macName, "platform": "mac", "tag": l.tag.base64EncodedString()]
            if p.key == offer {   // the picture has done its work
                offer = nil
                let new = Phone(id: p.id, name: String((m["name"] as? String ?? "Android").prefix(60)), key: PhoneWire.random(32), seen: .now)
                phones[new.id] = new; l.phone = new
                welcome["key"] = new.key.base64EncodedString()
                onPaired?(new)
            }
            send(welcome, to: l)
        }
        if m["t"] as? String == "file" { return piece(m, l) }
        onMessage?(l, m)
        return true
    }

    private let disk = DispatchQueue(label: "medium.phone.files", qos: .userInitiated)

    /// A piece of a file: a zero byte, then the content. Read and sealed beside the controller's queue, sent in the order it was asked for.
    private func piece(_ m: [String: Any], _ l: Link) -> Bool {
        guard let files = l.files, let n = m["n"] as? Int, let at = m["at"] as? Int64, let size = m["size"] as? Int else { return false }
        disk.async { self.post(Data([0]) + (files.piece(n, at: at, size: size) ?? Data()), to: l) }
        return true
    }

    /// From here on this line may ask for the files on the list.
    func allow(_ files: PhoneFiles, _ l: Link) { queue.async { l.files = files } }

    private func greet(_ d: Data, _ l: Link) -> Bool {
        guard let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any], m["v"] as? Int == 1, let id = m["i"] as? String, (8...64).contains(id.count),
              let n = (m["n"] as? String).flatMap({ Data(base64Encoded: $0) }), n.count == 16 else { return false }
        // A code on the screen goes first: the phone may have forgotten its old key.
        let pairing = m["pair"] as? Bool == true
        guard let secret = pairing ? offer : phones[id]?.key else { return false }
        l.pairing = pairing
        l.phone = pairing ? Phone(id: id, name: "", key: secret, seen: .now) : phones[id]
        let mine = PhoneWire.random(16), salt = n + mine
        l.c2s = PhoneWire.key(secret, salt: salt, "medium c2s"); l.s2c = PhoneWire.key(secret, salt: salt, "medium s2c"); l.udp = PhoneWire.key(secret, salt: salt, "medium udp")
        guard let answer = try? JSONSerialization.data(withJSONObject: ["v": 1, "n": mine.base64EncodedString()] as [String: Any]) else { return false }
        write(answer, l)
        return true
    }

    private func write(_ d: Data, _ l: Link) {
        l.connection.send(content: withUnsafeBytes(of: UInt32(d.count).bigEndian) { Data($0) } + d, completion: .contentProcessed { _ in })
    }

    private func send(_ m: [String: Any], to l: Link) {
        guard let s2c = l.s2c, let d = try? JSONSerialization.data(withJSONObject: m) else { return }
        write(PhoneWire.seal(d, s2c, l.sent), l)
        l.sent += 1
    }

    /// `json`: a finished message, so that nothing but bytes crosses threads.
    func post(_ json: Data, to l: Link) {
        queue.async {
            guard l.proven, let s2c = l.s2c else { return }
            self.write(PhoneWire.seal(json, s2c, l.sent), l)
            l.sent += 1
        }
    }

    static let macName = Host.current().localizedName ?? "Mac"

    // MARK: Controller packets and being found

    private func openSocket() {
        guard socket < 0 else { return }
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, 4)
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = PhoneWire.port.bigEndian; a.sin_addr.s_addr = INADDR_ANY
        let bound = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard bound == 0 else { close(fd); again(); return }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        socket = fd
        let r = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        r.setEventHandler { [weak self] in self?.packets(fd) }
        r.setCancelHandler { close(fd) }
        r.resume()
        reader = r
        ready()
    }

    private func packets(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 256)
        while true {
            var from = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, 256, 0, $0, &length) } }
            guard n > 0 else { return }
            let d = Data(buffer[0..<n])
            if d[0] == 1, n > 29 { pad(d) }
            if d[0] == 2, n == 33 {
                let ask = d[1..<17]
                guard let p = phones.values.first(where: { PhoneWire.sign($0.key, "find", ask) == d[17..<33] }) else { continue }
                let answer = [UInt8]([3] + PhoneWire.sign(p.key, "here", ask))
                _ = withUnsafePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, answer, answer.count, 0, $0, length) } }
            }
        }
    }

    private func pad(_ d: Data) {
        let n = d[5..<13].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard let l = links.values.first(where: { $0.proven && $0.tag == d[1..<5] }), l.lastPacket.map({ n > $0 }) ?? true,
              let key = l.udp, let plain = PhoneWire.open(Data(d[13...]), key, n), plain.count >= 13, let p = PhonePad(plain) else { return }
        l.lastPacket = n
        l.heard = .now
        onPad?(l, p, [UInt8](plain)[12])
    }
}
