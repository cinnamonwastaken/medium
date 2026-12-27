import AppKit
import Observation

/// Medium's companion app on a phone: it shows the library, starts games and is a controller, in the local network only.
@MainActor @Observable
final class PhoneLink {
    static let shared = PhoneLink()

    private(set) var phones: [Phone] = []
    /// Connected right now, by id.
    private(set) var connected: Set<String> = []
    /// Acting as a controller right now.
    private(set) var playing: Set<String> = []
    /// The link in the QR code, while it is on the screen.
    private(set) var offer: String?
    private(set) var justPaired: Phone?
    private(set) var failed = false
    /// Asked to pair, but the Mac is in no network.
    private(set) var offline = false

    @ObservationIgnored private weak var store: LibraryStore?
    @ObservationIgnored private let server = PhoneServer()
    @ObservationIgnored private var links: [String: PhoneServer.Link] = [:]
    @ObservationIgnored private var offered: Data?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var told: [String: Data] = [:]
    @ObservationIgnored private let pads = PhonePads()
    @ObservationIgnored private var awake: NSObjectProtocol?

    /// Not in the Keychain: with every new build of Medium macOS would ask for the password. The file is readable by the user only.
    private static let file = Paths.support.appending(path: "phones.json")
    private static let me: String = {
        let k = "phoneServerID"
        if let s = UserDefaults.standard.string(forKey: k) { return s }
        let s = UUID().uuidString
        UserDefaults.standard.set(s, forKey: k)
        return s
    }()

    func start(_ store: LibraryStore) {
        guard self.store == nil else { return }
        self.store = store
        if let d = try? Data(contentsOf: Self.file), let p = try? JSONDecoder().decode([Phone].self, from: d) { phones = p }
        server.onMessage = { l, m in
            guard let d = try? JSONSerialization.data(withJSONObject: m) else { return }
            Task { @MainActor in PhoneLink.shared.take(d, l) }
        }
        server.onClosed = { l in Task { @MainActor in PhoneLink.shared.closed(l) } }
        server.onPaired = { p in Task { @MainActor in PhoneLink.shared.paired(p) } }
        server.onFailed = { _ in Task { @MainActor in PhoneLink.shared.failed = true } }
        server.onReady = { Task { @MainActor in PhoneLink.shared.failed = false } }
        server.onPad = { [pads] l, p, battery in pads.take(l, p, battery) }
        pads.rumble = { [server] l, a, b in server.post(Data(#"{"t":"rumble","l":\#(a),"r":\#(b)}"#.utf8), to: l) }
        pads.moved = { old, new in Task { @MainActor in PadInput.shared.phone(old, new) } }
        pads.start(on: server.queue)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [pads] _ in pads.quit() }
        renew()
    }

    /// Listens only while there is a phone to listen for.
    private func renew() {
        server.know(phones, offer: offered)
        if phones.isEmpty && offered == nil { server.stop() } else { failed = false; server.start() }
    }

    private func save() {
        let list = phones
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        guard let d = try? JSONEncoder().encode(list) else { return }
        try? d.write(to: Self.file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
    }

    // MARK: Pairing

    func beginPairing() {
        let k = PhoneWire.random(32)
        offered = k; justPaired = nil
        renew()
        // The network may come or change while the code is on the screen.
        looking = Task { [weak self] in
            while !Task.isCancelled, let self, offered == k {
                let hosts = PhoneWire.addresses
                let link = hosts.isEmpty ? nil : PhoneWire.link(hosts: hosts, name: PhoneServer.macName, id: Self.me, key: k)
                if offline != hosts.isEmpty { offline = hosts.isEmpty }
                if offer != link { offer = link }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func endPairing() { looking?.cancel(); looking = nil; offered = nil; offer = nil; offline = false; renew() }

    func forget(_ id: String) {
        phones.removeAll { $0.id == id }
        save(); renew()
    }

    private func paired(_ p: Phone) {
        phones.removeAll { $0.id == p.id }
        phones.append(p)
        offered = nil; offer = nil; justPaired = p
        save(); renew()
        Haptics.thump()
    }

    // MARK: Messages

    private func closed(_ l: PhoneServer.Link) {
        guard let id = l.phone?.id, links[id] === l else { return }
        links[id] = nil; connected.remove(id); told[id] = nil
        setPad(false, l)
        if links.isEmpty { watch?.cancel(); watch = nil }
    }

    private func send(_ m: [String: Any], _ l: PhoneServer.Link) {
        guard let d = try? JSONSerialization.data(withJSONObject: m) else { return }
        server.post(d, to: l)
    }

    private func take(_ d: Data, _ l: PhoneServer.Link) {
        guard let store, let id = l.phone?.id, let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let t = m["t"] as? String else { return }
        switch t {
        case "hello":
            // Back on a new connection: the old one must not keep the controller, or its last buttons stay pressed.
            if let old = links[id], old !== l { setPad(false, old) }
            links[id] = l; connected.insert(id); told[id] = nil
            if let i = phones.firstIndex(where: { $0.id == id }) { phones[i].seen = .now; save() }
            follow()
        case "library": send(library(store), l)
        case "wishes": send(["t": "wishes", "apps": store.shop.wished.map(\.appID)], l)
        case "friends":
            Task { await store.shop.refreshFriends(store); send(friends(store), l) }
        case "achievements":
            guard let app = m["app"] as? Int else { return }
            Task {
                let list = await store.achievementList(for: app) ?? []
                send(["t": "achievements", "app": app, "list": list.map { a -> [String: Any] in
                    ["name": a.name, "detail": a.hidden && !a.isUnlocked ? "" : a.detail, "icon": ((a.isUnlocked ? a.icon : a.iconGray ?? a.icon)?.absoluteString ?? ""),
                     "share": a.share, "done": a.isUnlocked, "at": a.unlocked?.timeIntervalSince1970 ?? 0] }], l)
            }
        case "play":
            guard let e = entry(m, store) else { return }
            if store.playLock(e) != nil { return send(note("parents"), l) }
            guard store.canRunWindows || store.games.first(where: { $0.id == e.gameID })?.isMacProgram == true else { return send(note(RosettaError.notInstalled.localizedDescription), l) }
            store.play(e)
        case "install":
            guard let e = entry(m, store), let app = e.appID else { return }
            guard let b = store.steamHome?.id else { return send(note(RosettaError.noSteam.localizedDescription), l) }
            if store.lock(e) != nil { return send(note("parents"), l) }
            guard store.canRunWindows else { return send(note(RosettaError.notInstalled.localizedDescription), l) }
            if !Couch.shared.on { send(note("confirm"), l) }   // Steam asks on the Mac, except from the sofa
            Task { await store.installSteamGame(app, in: b) }
        case "files":
            guard let e = entry(m, store) else { return }
            if store.lock(e) != nil { return send(note("parents"), l) }
            // The phone counts no time and knows no bedtime.
            let rules = store.family.rules
            if store.family.isOn, rules.weekday > 0 || rules.weekend > 0 || rules.bedtime {
                return send(note(L("Medium Mini kann die Spielzeit auf dem Telefon nicht begrenzen. Deshalb kommen gerade keine Spiele aufs Telefon.")), l)
            }
            let game = store.games.first { $0.id == e.gameID } ?? store.games.first { $0.steamAppID != nil && $0.steamAppID == e.appID }
            let steam = e.appID.flatMap { store.steamInstalled[$0] }
            let exe = game.map { URL(filePath: $0.exePath) }.flatMap { $0.pathExtension.lowercased() == "exe" ? $0 : nil }
            guard let root = steam?.installDir ?? exe.flatMap({ PhoneFiles.root(of: $0) }) else { return send(note("files"), l) }
            let args = game?.arguments ?? "", server = server
            Task.detached(priority: .userInitiated) {
                guard let f = PhoneFiles.read(root, exe: exe),
                      let d = try? JSONSerialization.data(withJSONObject: ["t": "files", "exe": f.exe, "args": args, "list": f.list.map { [$0.path, $0.size, $0.date] as [Any] }] as [String: Any]) else {
                    server.post(Data(#"{"t":"note","text":"files"}"#.utf8), to: l); return
                }
                server.allow(f, l); server.post(d, to: l)
            }
        case "stop": for g in running(store) { store.stop(g.id) }
        case "pause": for g in running(store) where !store.paused.contains(g.id) { store.pause(g.id) }
        case "resume": for g in running(store) where store.paused.contains(g.id) { store.resume(g.id) }
        case "pad": setPad(m["on"] as? Bool == true, l)
        default: break
        }
    }

    private func entry(_ m: [String: Any], _ store: LibraryStore) -> CatalogEntry? {
        (m["id"] as? String).flatMap { id in store.allEntries.first { $0.id == id } }
    }
    private func running(_ store: LibraryStore) -> [Game] { store.games.filter { store.isRunning($0.id) } }
    private func note(_ s: String) -> [String: Any] { ["t": "note", "text": s] }

    // MARK: Lists

    private func library(_ store: LibraryStore) -> [String: Any] {
        let own = store.countedMinutes
        return ["t": "library", "games": store.allEntries.map { e -> [String: Any] in
            var g: [String: Any] = ["id": e.id, "name": e.name, "min": max(e.appID.flatMap(store.steamPlaytime) ?? 0, own[e.playKey] ?? 0),
                                    "inst": e.installed, "fav": store.isFavorite(e), "lock": store.lock(e) != nil]
            if let a = e.appID { g["app"] = a }
            if let d = store.lastPlayed(e) { g["last"] = d.timeIntervalSince1970 }
            return g
        }]
    }

    private func friends(_ store: LibraryStore) -> [String: Any] {
        ["t": "friends", "note": store.hasSteamSignIn ? store.shop.friendsNote ?? "" : "signin",
         "list": store.shop.friends.map { f -> [String: Any] in
            var o: [String: Any] = ["id": f.id, "name": f.name, "state": f.presence.rawValue]
            if let a = f.avatar { o["avatar"] = a.absoluteString }
            if let g = f.game { o["game"] = g }
            if let g = f.gameID { o["app"] = g }
            if let s = f.lastSeen { o["seen"] = s.timeIntervalSince1970 }
            return o
        }]
    }

    private func state(_ store: LibraryStore) -> [String: Any] {
        var m: [String: Any] = ["t": "state", "downloads": store.steamDownloads.map { d -> [String: Any] in
            ["app": d.appID, "name": d.name, "title": d.title, "part": d.fraction ?? -1, "speed": d.speed, "paused": d.stage == .paused]
        }, "setup": store.steamSettingUp]
        if let g = running(store).first ?? store.games.first(where: { store.launching.contains($0.id) }) {
            var r: [String: Any] = ["id": store.entry(g).id, "name": g.name, "paused": store.paused.contains(g.id), "starting": !store.isRunning(g.id)]
            if let a = g.steamAppID { r["app"] = a }
            m["running"] = r
        }
        return m
    }

    /// Tells the phones what changed, once a second at most.
    private func follow() {
        guard watch == nil else { return }
        watch = Task { [weak self] in
            var round = 0
            while !Task.isCancelled, let self, let store = self.store {
                let s = try? JSONSerialization.data(withJSONObject: state(store), options: .sortedKeys)
                for (id, l) in links where s != nil && told[id] != s { told[id] = s; server.post(s!, to: l) }
                if round % 5 == 0 {
                    let lib = try? JSONSerialization.data(withJSONObject: library(store), options: .sortedKeys)
                    for (id, l) in links where lib != nil && told["lib" + id] != lib {
                        if told["lib" + id] != nil || round > 0 { server.post(lib!, to: l) }
                        told["lib" + id] = lib
                    }
                }
                round += 1
                pads.bottles(store.bottles.filter { b in store.games.contains { $0.bottleID == b.id && (store.isRunning($0.id) || store.launching.contains($0.id)) } }.map(\.prefixURL))
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    // MARK: Controller

    private func setPad(_ on: Bool, _ l: PhoneServer.Link) {
        guard let id = l.phone?.id else { return }
        if on { playing.insert(id) } else { playing.remove(id) }
        pads.use(playing.isEmpty ? nil : on ? l : links[playing.first!])
        // Medium lies behind the game: macOS must not let it doze while it passes the controller on.
        if !playing.isEmpty, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Phone as a controller")
        } else if playing.isEmpty, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
    }
}

/// Passes the phone's buttons on: to the running game through a shared file, and to Medium's own pages. Runs on the server's queue.
final class PhonePads: @unchecked Sendable {
    var rumble: ((PhoneServer.Link, UInt16, UInt16) -> Void)?
    var moved: (@Sendable (PhonePad, PhonePad) -> Void)?
    private var queue: DispatchQueue?
    private var timer: DispatchSourceTimer?
    private var link: PhoneServer.Link?
    private var files: [URL: PhonePadFile] = [:]
    private var wanted: [URL] = []
    private var now = PhonePad(), battery: UInt8 = 255, felt: (UInt16, UInt16) = (0, 0)

    func start(on q: DispatchQueue) { queue = q }

    func use(_ l: PhoneServer.Link?) {
        queue?.async { [self] in
            guard l !== link else { return }
            letGo(); link = l; felt = (0, 0)
            if l == nil { timer?.cancel(); timer = nil; files = [:]; return }
            open()
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            t.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(2))
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume(); timer = t
        }
    }

    /// The bottles with a running game.
    func bottles(_ list: [URL]) { queue?.async { [self] in if list != wanted { wanted = list; open() } } }

    private func open() {
        guard link != nil else { return }
        files = files.filter { wanted.contains($0.key) }
        for u in wanted where files[u] == nil { files[u] = PhonePadFile(u); files[u]?.write(now, battery: battery) }
    }

    func take(_ l: PhoneServer.Link, _ p: PhonePad, _ b: UInt8) {
        guard l === link else { return }
        battery = b
        set(p)
    }

    private func set(_ p: PhonePad) {
        guard p != now else { return }
        let old = now
        now = p
        for f in files.values { f.write(p, battery: battery) }
        moved?(old, p)
    }

    /// Medium ends: games see the controller leave at once, not two seconds later.
    func quit() { queue?.sync { for f in files.values { f.off() } } }

    private func letGo() { set(PhonePad()) }

    private func tick() {
        guard let link else { return }
        if now != PhonePad(), link.heard.timeIntervalSinceNow < -0.5 { letGo() }   // the phone fell silent with a button down
        var l: UInt16 = 0, r: UInt16 = 0
        for f in files.values { let v = f.tick(); l = max(l, v.0); r = max(r, v.1) }
        if (l, r) != felt { felt = (l, r); rumble?(link, l, r) }
    }
}
