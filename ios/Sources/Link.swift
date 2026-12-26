import CryptoKit
import Foundation
import Network
import Observation
import UIKit

/// One Medium this device belongs to.
nonisolated struct Host: Codable, Equatable, Sendable { var id: String, name: String, platform: String, hosts: [String], port: UInt16, key: Data }

/// What the QR code says.
nonisolated struct Offer: Equatable, Sendable {
    var home: Host

    init?(_ link: String) {
        guard let c = URLComponents(string: link), c.scheme?.lowercased() == "medium", c.host?.lowercased() == "pair" else { return nil }
        func q(_ k: String) -> String? { c.queryItems?.first { $0.name.lowercased() == k }?.value }
        // Only addresses of a home network: a link from elsewhere must not lead the device out into the internet.
        guard let key = q("k").flatMap(Wire.unurl64), key.count == 32, let id = q("i"), let name = q("n"), let port = q("p").flatMap(UInt16.init), port >= 1024 else { return nil }
        let hosts = (q("h") ?? "").split(separator: ",").map(String.init).filter(Self.isLocal).prefix(6)
        guard !hosts.isEmpty else { return nil }
        home = Host(id: String(id.prefix(64)), name: String(name.prefix(60)), platform: "", hosts: Array(hosts), port: port, key: key)
    }

    static func isLocal(_ h: String) -> Bool {
        let p = h.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? -1 }
        guard p.count == 4, p.allSatisfy({ 0...255 ~= $0 }) else { return false }
        #if targetEnvironment(simulator)
        if p == [127, 0, 0, 1] { return true }
        #endif
        return p[0] == 10 || p[0] == 192 && p[1] == 168 || p[0] == 172 && 16...31 ~= p[1] || p[0] == 169 && p[1] == 254 || p[0] == 100 && 64...127 ~= p[1]
    }
}

/// A line with frames: four bytes that say how long, then the content.
final class Pipe {
    let c: NWConnection
    let host: String

    init(_ host: String, _ port: UInt16) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        // A computer that sleeps says no goodbye: asked every few seconds, the line ends after about 20.
        tcp.enableKeepalive = true; tcp.keepaliveIdle = 8; tcp.keepaliveInterval = 4; tcp.keepaliveCount = 3
        let p = NWParameters(tls: nil, tcp: tcp)
        p.includePeerToPeer = false; p.prohibitedInterfaceTypes = [.cellular]
        self.host = host
        c = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: p)
    }

    private final class Once { var k: CheckedContinuation<Void, any Error>?; func end(_ r: Result<Void, any Error>) { k?.resume(with: r); k = nil } }

    func open(seconds: Double) async throws {
        let once = Once()
        let late = Task { try await Task.sleep(for: .seconds(seconds)); once.end(.failure(Wire.Trouble.late)); c.cancel() }
        defer { late.cancel() }
        try await withCheckedThrowingContinuation { k in
            once.k = k
            c.stateUpdateHandler = { [c] s in
                MainActor.assumeIsolated {
                    switch s {
                    case .ready: once.end(.success(()))
                    case .failed(let e): once.end(.failure(e)); c.cancel()
                    case .cancelled: once.end(.failure(Wire.Trouble.gone))
                    default: break
                    }
                }
            }
            c.start(queue: .main)
        }
    }

    private func take(_ n: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { k in
            c.receive(minimumIncompleteLength: n, maximumLength: n) { d, _, _, e in
                if let d, d.count == n { k.resume(returning: d) } else { k.resume(throwing: e ?? Wire.Trouble.gone) }
            }
        }
    }
    func read(most: Int = 8 << 20) async throws -> Data {
        let n = try await take(4).reduce(0) { $0 << 8 | Int($1) }
        guard 1...most ~= n else { throw Wire.Trouble.broken }
        return try await take(n)
    }
    func write(_ d: Data) { c.send(content: Wire.big(UInt32(d.count)) + d, completion: .contentProcessed { [c] e in if e != nil { c.cancel() } }) }
    func close() { c.cancel() }
}

/// The connection to Medium. It lives while the app is in front, looks for Medium again when the address changed, and passes
/// everything it hears to `Shelf`.
@Observable final class Link {
    static let shared = Link()
    enum State { case none, searching, connected }

    private(set) var state = State.none
    private(set) var home: Host?
    private(set) var pairing = false
    /// The code did not work: too old, or another network.
    private(set) var pairFailed = false

    private final class Session {
        let pipe: Pipe, c2s: SymmetricKey, s2c: SymmetricKey, udp: SymmetricKey
        var sent: UInt64 = 0, tag: Data?
        /// Never the same number twice under one key, also when the controller is opened again.
        var packets: UInt64 = 0
        init(_ p: Pipe, _ secret: Data, _ salt: Data) {
            pipe = p; c2s = Wire.key(secret, salt: salt, "medium c2s"); s2c = Wire.key(secret, salt: salt, "medium s2c"); udp = Wire.key(secret, salt: salt, "medium udp")
        }
    }
    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var pipe: Pipe?
    @ObservationIgnored private var offer: Offer?
    /// iOS and the computer may first have to ask whether Medium may connect: the app tries on meanwhile.
    @ObservationIgnored private var until = Date.distantPast
    @ObservationIgnored private var refused = 0
    @ObservationIgnored private var reached = false
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var nap: Task<Void, any Error>?

    func load() { home = Keep.home(); if home != nil { state = .searching } }
    func start() { if worker == nil { worker = Task { await run() } } else { nap?.cancel() } }
    func stop() { pad(on: false); worker?.cancel(); worker = nil; nap?.cancel(); drop(); if state == .connected { state = .searching }; Shelf.shared.away() }
    private func drop() { session = nil; pipe?.close(); pipe = nil }

    func cancel() { offer = nil; pairing = false; drop() }
    func pair(_ o: Offer) { offer = o; until = .now + 90; refused = 0; pairFailed = false; pairing = true; drop(); start() }
    func forget() { home = nil; offer = nil; pairing = false; Keep.home(nil); Shelf.shared.clear(); state = .none; drop() }

    private func rest(_ s: Double) async { let n = Task { try await Task.sleep(for: .seconds(s)) }; nap = n; _ = await n.result }

    private func run() async {
        var pause = 0.3
        while !Task.isCancelled {
            let o = offer
            guard let h = o?.home ?? home else { await rest(60); continue }
            if state != .connected { state = .searching }
            let was = Date.now; reached = false
            var ok = true
            do { try await talk(h, isNew: o != nil) } catch { ok = false }
            if Task.isCancelled { return }
            // While macOS asks its user about Medium, its firewall takes connections and drops them at once: only an answer from Medium itself counts.
            if let o, offer == o {
                if !ok {
                    if reached { refused += 1 }
                    if refused < 3, .now < until { await rest(0.7); continue }
                }
                offer = nil; pairing = false; pairFailed = !ok
                if pairFailed, home != nil { Shelf.shared.note = Self.failedText }
            }
            lost()
            state = home == nil ? .none : .searching; Shelf.shared.away()
            if was.timeIntervalSinceNow < -5 { pause = 0.3 }
            if offer == nil { await rest(pause); pause = min(pause * 2, 4) }
        }
    }
    static var failedText: String { t("That did not work. Show a new code and try again; both have to be in the same Wi-Fi, and iOS has to allow Medium the local network.",
                                      "Das hat nicht geklappt. Zeig einen neuen Code an und versuch es noch einmal; beide müssen im selben WLAN sein, und iOS muss Medium das lokale Netzwerk erlauben.") }

    private func connect(_ h: Host) async throws -> Pipe {
        for a in h.hosts {
            let p = Pipe(a, h.port)
            pipe = p
            do { try await p.open(seconds: 1.5); return p } catch { if Task.isCancelled { throw error } }
        }
        // Not where it was: ask around.
        guard let a = await Finder.look(for: h), !h.hosts.contains(a), !Task.isCancelled else { throw Wire.Trouble.gone }
        let p = Pipe(a, h.port); pipe = p
        try await p.open(seconds: 1.5)
        return p
    }

    private static func json(_ d: Data) throws -> [String: Any] {
        guard let m = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Wire.Trouble.broken }
        return m
    }

    private func talk(_ h: Host, isNew: Bool) async throws {
        let p = try await connect(h)
        // Meanwhile the app may have gone, or another code came.
        guard pipe === p, !Task.isCancelled else { p.close(); throw Wire.Trouble.gone }
        defer { p.close(); if session?.pipe === p { session = nil } }
        let late = Task { try await Task.sleep(for: .seconds(6)); p.close() }
        defer { late.cancel() }
        let mine = Wire.random(16)
        p.write(try JSONSerialization.data(withJSONObject: ["v": 1, "i": Keep.me, "n": mine.base64EncodedString(), "pair": isNew] as [String: Any]))
        guard let n = try Self.json(await p.read(most: 2048))["n"] as? String, let theirs = Data(base64Encoded: n) else { throw Wire.Trouble.broken }
        reached = true
        guard pipe === p else { throw Wire.Trouble.gone }
        let me = Session(p, h.key, mine + theirs)
        session = me
        say("hello", ["name": Keep.deviceName])
        var heard: UInt64 = 0
        while true {
            let f = try await p.read()
            let m = try Self.json(Wire.open(f, me.s2c, heard)); heard += 1
            guard pipe === p else { throw Wire.Trouble.gone }
            guard m["t"] as? String == "welcome" else { Shelf.shared.take(m); continue }
            late.cancel()
            me.tag = (m["tag"] as? String).flatMap { Data(base64Encoded: $0) }
            var now = h
            now.name = String((m["name"] as? String ?? h.name).prefix(60)); now.platform = m["platform"] as? String ?? ""
            now.hosts = Array(([p.host] + h.hosts.filter { $0 != p.host }).prefix(6))
            if let k = (m["key"] as? String).flatMap({ Data(base64Encoded: $0) }), k.count == 32 { now.key = k }
            if home?.id != now.id { Shelf.shared.clear() }
            Keep.home(now); home = now
            offer = nil; pairing = false; pairFailed = false; state = .connected
            say("library"); say("wishes"); say("friends")
            if padOn { say("pad", ["on": true]); openPad() }
        }
    }

    func say(_ type: String, _ more: [String: Any] = [:]) {
        guard let s = session, let d = try? JSONSerialization.data(withJSONObject: more.merging(["t": type]) { $1 }), let f = try? Wire.seal(d, s.c2s, s.sent) else { return }
        s.sent += 1; s.pipe.write(f)
    }

    // MARK: Controller

    @ObservationIgnored private var padOn = false
    @ObservationIgnored private var now = PadState()
    @ObservationIgnored private var line: NWConnection?
    @ObservationIgnored private var clock: DispatchSourceTimer?
    @ObservationIgnored private var last = Date.distantPast
    @ObservationIgnored var battery: UInt8 = 255
    /// What the game wants to be felt: 0…65535 each.
    @ObservationIgnored var rumble: ((Int, Int) -> Void)?

    func pad(on: Bool) {
        guard on != padOn else { return }
        padOn = on; now = PadState()
        if on { say("pad", ["on": true]); openPad() } else { send(); say("pad", ["on": false]); clock?.cancel(); clock = nil; line?.cancel(); line = nil }
    }
    private func openPad() {
        guard let p = session?.pipe, let h = home else { return }
        line?.cancel()
        let udp = NWParameters.udp; udp.serviceClass = .interactiveVideo; udp.prohibitedInterfaceTypes = [.cellular]
        let l = NWConnection(host: NWEndpoint.Host(p.host), port: NWEndpoint.Port(rawValue: h.port)!, using: udp)
        l.start(queue: .main); line = l
        guard clock == nil else { return }
        let c = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        c.schedule(deadline: .now(), repeating: .milliseconds(30), leeway: .milliseconds(3))
        c.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.beat() } }
        c.resume(); clock = c
    }
    /// At rest a packet every 100 ms is enough; Medium lets all buttons go after 500 ms of silence.
    private func beat() { if now != PadState() || last.timeIntervalSinceNow < -0.09 { send() } }
    /// A changed state goes twice, so that one lost packet does not cost the button.
    func pad(_ s: PadState) { if padOn, s != now { now = s; send(); send() } }
    private func send() {
        guard let s = session, let tag = s.tag, let line, let body = try? Wire.seal(now.bytes(battery: battery), s.udp, s.packets) else { return }
        line.send(content: Data([1]) + tag + Wire.big(s.packets) + body, completion: .idempotent)
        s.packets += 1; last = .now
    }
    private func lost() { rumble?(0, 0); clock?.cancel(); clock = nil; line?.cancel(); line = nil }
}

/// Finds Medium when its address changed. iOS lets only approved apps call out to the whole network, so every address of it is asked by itself;
/// only the right Medium can answer.
nonisolated enum Finder {
    @concurrent static func look(for h: Host) async -> String? {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let ask = Wire.random(16), d = Data([2]) + ask + Wire.sign(h.key, "find", ask), answer = Data([3]) + Wire.sign(h.key, "here", ask)
        var wait = timeval(tv_sec: 0, tv_usec: 60_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        func hear() -> String? {
            var b = [UInt8](repeating: 0, count: 64), from = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size)
            let got = withUnsafeMutablePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &b, 64, 0, $0, &n) } }
            guard got == 17, Data(b[0..<17]) == answer else { return nil }
            var s = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &from.sin_addr, &s, socklen_t(INET_ADDRSTRLEN))
            let a = String(decoding: s.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            return Offer.isLocal(a) ? a : nil
        }
        for (i, a) in addresses().enumerated() {
            var to = sockaddr_in()
            to.sin_len = 16; to.sin_family = sa_family_t(AF_INET); to.sin_port = h.port.bigEndian; to.sin_addr.s_addr = a.bigEndian
            _ = d.withUnsafeBytes { b in withUnsafePointer(to: &to) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, b.baseAddress!, b.count, 0, $0, 16) } } }
            if i % 32 == 31, let x = hear() { return x }
            if Task.isCancelled { return nil }
        }
        let end = Date.now + 0.7
        while .now < end { if let x = hear() { return x } }
        return nil
    }

    /// The other addresses of the Wi-Fi this device is in; of a very large one only the part around it.
    static func addresses() -> [UInt32] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [] }
        defer { freeifaddrs(first) }
        var out: [UInt32] = []
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let i = p.pointee
            guard let a = i.ifa_addr, let m = i.ifa_netmask, a.pointee.sa_family == UInt8(AF_INET), i.ifa_flags & UInt32(IFF_UP) != 0, String(cString: i.ifa_name).hasPrefix("en") else { continue }
            func number(_ s: UnsafeMutablePointer<sockaddr>) -> UInt32 { s.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) } }
            out += range(number(a), number(m))
        }
        return out
    }
    static func range(_ me: UInt32, _ mask: UInt32) -> [UInt32] {
        let m = max(mask, 0xFFFF_FC00), low = me & m, high = low | ~m
        guard high > low + 1 else { return [] }
        return (low + 1..<high).filter { $0 != me }
    }
}
