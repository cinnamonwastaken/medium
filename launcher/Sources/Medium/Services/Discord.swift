import Foundation

/// Tells Discord which game runs, if the person wants that. Medium talks to the Discord app on this Mac through its socket;
/// no sign-in, no network of its own. The same words and rules stand in windows/Medium/Core/Discord.cs.
enum Discord {
    /// Medium's number in Discord's developer portal. It is public; empty: nothing about Discord is shown or done.
    static let app = ProcessInfo.processInfo.environment["MEDIUM_DISCORD_APP"] ?? ""
    static let key = "discordStatus"
    static var isOn: Bool { !app.isEmpty && UserDefaults.standard.bool(forKey: key) }

    struct Status: Equatable, Sendable {
        var name: String
        var since: Date
        var picture: String?
    }

    enum Code: UInt32 { case hello = 0, frame, close, ping, pong }

    /// Two little-endian numbers, what it is and how long, then JSON.
    static func pack(_ code: Code, _ body: Data) -> Data {
        var d = Data()
        for n in [code.rawValue, UInt32(body.count)] { withUnsafeBytes(of: n.littleEndian) { d.append(contentsOf: $0) } }
        return d + body
    }

    static let most = 64 * 1024
    /// Takes one whole message off the front. `broken`: this is not Discord's language.
    static func unpack(_ data: inout Data) -> (code: Code, body: Data)? {
        guard data.count >= 8 else { return nil }
        let b = [UInt8](data.prefix(8))
        func number(_ i: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(b[i + $1]) << (8 * UInt32($1)) } }
        let size = Int(number(4))
        guard let code = Code(rawValue: number(0)), size <= most else { data = Data(); return (.close, Data()) }
        guard data.count >= 8 + size else { return nil }
        let body = data.dropFirst(8).prefix(size)
        data = Data(data.dropFirst(8 + size))
        return (code, Data(body))
    }

    static func hello(_ app: String) -> Data { json(["v": 1, "client_id": app]) }

    /// Discord wants 2 to 128 characters.
    static func line(_ s: String) -> String { s.count > 128 ? s.prefix(127) + "…" : s.count < 2 ? s + "\u{2800}" : s }

    static func message(_ s: Status, pid: Int32, nonce: String = UUID().uuidString) -> Data {
        var activity: [String: Any] = [
            "type": 0,
            "status_display_type": 2,   // the game's name stands beside the person's name, not "Medium"
            "details": line(s.name),
            "timestamps": ["start": Int(s.since.timeIntervalSince1970 * 1000)],
            "instance": false,
        ]
        if let p = s.picture { activity["assets"] = ["large_image": p, "large_text": line(s.name)] }
        return json(["cmd": "SET_ACTIVITY", "nonce": nonce, "args": ["pid": Int(pid), "activity": activity] as [String: Any]])
    }

    private static func json(_ o: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data() }

    static var places: [String] {
        let e = ProcessInfo.processInfo.environment
        var folders: [String] = []
        for f in [e["XDG_RUNTIME_DIR"], NSTemporaryDirectory(), e["TMP"], e["TEMP"], "/tmp"].compactMap({ $0 }) where !folders.contains(f) { folders.append(f) }
        return folders.flatMap { f in (0..<10).map { (f as NSString).appendingPathComponent("discord-ipc-\($0)") } }
    }
}

/// The line to Discord. It stays open while a game runs: closing it is what takes the status away again.
final class DiscordLine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.medium.discord", qos: .utility)
    private let app: String, places: () -> [String], again: TimeInterval
    // Only touched on the queue.
    private var file: Int32 = -1
    private var source: DispatchSourceRead?
    private var data = Data()
    private var ready = false, refused = false, waits = false
    private var wanted: Discord.Status?

    init(app: String = Discord.app, places: @escaping () -> [String] = { Discord.places }, again: TimeInterval = 30) {
        self.app = app; self.places = places; self.again = again
    }

    func show(_ s: Discord.Status?) {
        queue.async { [self] in
            guard s != wanted else { return }
            if s == nil { refused = false }
            wanted = s
            if s == nil { hangUp() } else if ready { tell() } else { call() }
        }
    }

    /// Before Medium ends.
    func end() { queue.sync { wanted = nil; hangUp() } }

    private func call() {
        guard wanted != nil, file < 0, !refused else { return }
        for p in places() {
            guard let f = Self.open(p) else { continue }
            file = f; data = Data()
            let s = DispatchSource.makeReadSource(fileDescriptor: f, queue: queue)
            s.setEventHandler { [weak self] in self?.hear() }
            s.setCancelHandler { Darwin.close(f) }
            source = s
            s.resume()
            send(.hello, Discord.hello(app))
            return
        }
        later()   // Discord is not open
    }

    private func later() {
        guard wanted != nil, !waits, !refused else { return }
        waits = true
        queue.asyncAfter(deadline: .now() + again) { [weak self] in self?.waits = false; self?.call() }
    }

    private func hangUp() {
        source?.cancel(); source = nil
        file = -1; ready = false; data = Data()
    }

    private func tell() { if let w = wanted { send(.frame, Discord.message(w, pid: getpid())) } }

    private func send(_ code: Discord.Code, _ body: Data) {
        guard file >= 0 else { return }
        let d = Discord.pack(code, body)
        // Small enough to go out in one piece; if not, the line is dead.
        if d.withUnsafeBytes({ Darwin.write(file, $0.baseAddress, d.count) }) != d.count { hangUp(); later() }
    }

    private func hear() {
        var b = [UInt8](repeating: 0, count: 16 * 1024)
        let n = Darwin.read(file, &b, b.count)
        guard n > 0 else {
            if n < 0, errno == EAGAIN || errno == EINTR { return }
            hangUp(); return later()
        }
        data.append(contentsOf: b.prefix(n))
        while let m = Discord.unpack(&data) {
            switch m.code {
            case .ping: send(.pong, m.body)
            case .close: refused = !ready; hangUp(); return later()   // before the greeting it is a no: not asked again for this game
            case .frame:
                let o = try? JSONSerialization.jsonObject(with: m.body) as? [String: Any]
                if o?["evt"] as? String == "READY" { ready = true; tell() }
                else if o?["evt"] as? String == "ERROR" {
                    let e = o?["data"] as? [String: Any]
                    NSLog("Discord: %@ %@", "\(e?["code"] ?? "")", "\(e?["message"] ?? "")")
                    refused = true; hangUp(); return
                }
            case .hello, .pong: break
            }
        }
    }

    private static func open(_ path: String) -> Int32? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        // Only a socket of this user: /tmp belongs to everybody.
        var st = stat()
        guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFSOCK, st.st_uid == getuid() else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
        let f = socket(AF_UNIX, SOCK_STREAM, 0)
        guard f >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(f, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(f, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } } == 0
        guard ok else { Darwin.close(f); return nil }
        _ = fcntl(f, F_SETFL, O_NONBLOCK)
        return f
    }
}

/// Follows what runs in Medium.
@MainActor final class DiscordStatus {
    static let shared = DiscordStatus()
    private let line = DiscordLine()
    private weak var store: LibraryStore?
    private var shown: (id: String, since: Date)?
    private var round = 0

    func follow(_ store: LibraryStore) {
        guard !Discord.app.isEmpty else { return }
        self.store = store
        look()
    }
    /// The switch was turned.
    func changed() { look() }
    func end() { if store != nil { line.end() } }

    private func look() {
        guard let store else { return }
        round += 1
        let mine = round
        let now = withObservationTracking { Self.current(store) } onChange: { Task { @MainActor in if self.round == mine { self.look() } } }
        guard Discord.isOn, let now else { shown = nil; line.show(nil); return }
        if shown?.id != now.id { shown = (now.id, now.since ?? .now) }
        let since = shown?.since ?? .now
        Task {
            var picture: String?
            if let app = now.app { picture = await SteamArt.shared.assets(for: app).portrait.first?.absoluteString }
            guard Discord.isOn, shown?.id == now.id else { return }
            line.show(.init(name: now.name, since: since, picture: picture))
        }
    }

    /// A game Medium started goes before one that Steam for Mac runs. Nothing about a child.
    private static func current(_ store: LibraryStore) -> (id: String, name: String, app: Int?, since: Date?)? {
        let mac = MacGames.shared.running
        guard !store.family.isOn else { return nil }
        if let g = store.games.first(where: { store.isRunning($0.id) }) { return ("\(g.id)", g.name, g.steamAppID, store.startedAt[g.id]) }
        guard let id = mac.keys.sorted().first, let a = store.steamApp(id) else { return nil }
        return ("mac\(id)", a.name, id, nil)
    }
}
