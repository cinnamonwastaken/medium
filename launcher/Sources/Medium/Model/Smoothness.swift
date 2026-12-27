import Foundation

/// The settings a session ran with, as far as they change how a game feels.
struct SessionSettings: Codable, Hashable {
    var fpsLimit = 0
    var metalFX = false
    var retina = false
    /// Measured with frames in step with the display (since 1.6.0). Rounds without it say nothing about those with it.
    var inStep: Bool?

    /// "60 FPS · MetalFX".
    var title: String {
        var parts = [fpsLimit > 0 ? L("Max. \(fpsLimit) FPS") : L("Keine Grenze")]
        if metalFX { parts.append("MetalFX") }
        if retina { parts.append("Retina") }
        return parts.joined(separator: " · ")
    }
}

extension SessionSettings {
    init(_ p: GameProfile) { self.init(fpsLimit: p.fpsLimit, metalFX: p.metalFXUpscaling, retina: p.retina, inStep: Self.step(p)) }
    static func step(_ p: GameProfile) -> Bool? { RosettaRuntime.hasStep && p.outOfStep != true ? true : nil }
}

/// One stretch of play, measured from the times its frames reached the screen.
struct PlaySession: Codable, Hashable, Identifiable {
    var date: Date
    /// Seconds with frames in them; pauses and loading screens without frames do not count.
    var seconds: Double
    var averageFPS: Double
    /// Average rate of the slowest 1 % of frames.
    var onePercentLow: Double
    var stutters: Int
    /// Frames per second over time, at most 240 points.
    var curve: [Double]
    /// nil when Steam was already running with settings Medium does not know.
    var settings: SessionSettings?
    /// The game's build and the screen, noted at the start.
    var build: String?
    var screen: String?
    /// Played while saving energy: the battery's limit, not one the search tried.
    var saving: Bool?
    /// Stutters in the first minute: many there and few later points at pictures being prepared for the first time.
    var early: Int?
    /// The longest frame, in milliseconds.
    var longest: Double?

    var id: Date { date }
    var stuttersPerMinute: Double { seconds > 0 ? Double(stutters) / (seconds / 60) : 0 }

    enum Rating { case smooth, okay, rough }
    var rating: Rating {
        if stuttersPerMinute < 1, onePercentLow >= averageFPS * 0.6 { return .smooth }
        if stuttersPerMinute < 6, onePercentLow >= averageFPS * 0.35 { return .okay }
        return .rough
    }
}

/// Reads the frame times Medium's display driver writes (rosetta/winemac, patch 0003).
enum FrameLog {
    /// Nothing under half a minute is worth a result.
    static let minimumSeconds = 30.0
    /// A gap this long is a pause or a loading screen, not a slow frame.
    static let pause = 2.0

    static func times(from data: Data) -> [Double] {
        data.withUnsafeBytes { raw in
            (0..<raw.count / 8).map { Double(bitPattern: UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 8, as: UInt64.self))) }
        }
    }

    static func session(times: [Double], date: Date, settings: SessionSettings?) -> PlaySession? {
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }.filter { $0 > 0 && $0 < pause }
        let seconds = gaps.reduce(0, +)
        guard seconds >= minimumSeconds, gaps.count >= 300 else { return nil }
        let sorted = gaps.sorted()
        let slowest = sorted.suffix(max(1, sorted.count / 100))
        // A stutter is a frame the eye catches: well over the usual frame time, and over 1/30 s.
        let limit = max(sorted[sorted.count / 2] * 2.5, 1.0 / 30)

        var perSecond: [Double] = []
        var frames = 0, elapsed = 0.0
        for g in gaps {
            frames += 1; elapsed += g
            if elapsed >= 1 { perSecond.append(Double(frames) / elapsed); frames = 0; elapsed = 0 }
        }
        let step = max(1, Int((Double(perSecond.count) / 240).rounded(.up)))
        let curve = stride(from: 0, to: perSecond.count, by: step).map { i in
            let part = perSecond[i..<min(i + step, perSecond.count)]
            return (part.reduce(0, +) / Double(part.count)).rounded()
        }
        var early = 0, at = 0.0
        for g in gaps { at += g; if at > 60 { break }; if g > limit { early += 1 } }
        var s = PlaySession(date: date, seconds: seconds, averageFPS: Double(gaps.count) / seconds,
                           onePercentLow: Double(slowest.count) / slowest.reduce(0, +),
                           stutters: gaps.count { $0 > limit }, curve: curve, settings: settings)
        s.early = early; s.longest = sorted.last.map { ($0 * 1000).rounded() }
        return s
    }

    /// `<exe>-<unix time>-<pid>.frames`
    static func parse(name: String) -> (exe: String, date: Date)? {
        guard name.hasSuffix(".frames") else { return nil }
        let parts = name.dropLast(7).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count >= 3, let t = TimeInterval(parts[parts.count - 2]) else { return nil }
        return (parts.dropLast(2).joined(separator: "-"), Date(timeIntervalSince1970: t))
    }
}

/// Which settings ran smoother, once two of them have been played long enough.
struct SettingsComparison: Equatable {
    var best: SessionSettings
    var other: SessionSettings
    var bestStutters: Double
    var otherStutters: Double
    var bestLow: Double
    var otherLow: Double

    /// Two minutes per setting is the least that says anything.
    static let minimumSeconds = 120.0

    static func from(_ sessions: [PlaySession]) -> SettingsComparison? {
        struct Total { var seconds = 0.0, stutters = 0.0, low = 0.0 }
        var totals: [SessionSettings: Total] = [:]
        let way = sessions.last { $0.settings != nil }?.settings?.inStep
        for s in sessions {
            guard let k = s.settings, k.inStep == way else { continue }
            totals[k, default: Total()].seconds += s.seconds
            totals[k]!.stutters += Double(s.stutters)
            totals[k]!.low += s.onePercentLow * s.seconds
        }
        let rows = totals.filter { $0.value.seconds >= minimumSeconds }
            .map { (key: $0.key, stutters: $0.value.stutters / ($0.value.seconds / 60), low: $0.value.low / $0.value.seconds) }
            // Fewer stutters first; about the same (within one in two minutes) goes to the better lows.
            .sorted { abs($0.stutters - $1.stutters) >= 0.5 ? $0.stutters < $1.stutters : $0.low > $1.low }
        guard rows.count >= 2, let a = rows.first else { return nil }
        let b = rows[1]
        // Too close to call.
        guard abs(a.stutters - b.stutters) >= 0.5 || a.low > b.low * 1.05 else { return nil }
        return SettingsComparison(best: a.key, other: b.key, bestStutters: a.stutters, otherStutters: b.stutters,
                                  bestLow: a.low, otherLow: b.low)
    }
}

/// Collects finished frame logs from the bottles and keeps the results per game.
enum SessionStore {
    static let dir = Paths.support.appending(path: "Sessions", directoryHint: .isDirectory)
    private static let kept = 40
    /// One collector at a time: two would read the same log and count it twice.
    private static let collecting = NSLock()

    static func framesDir(_ bottle: Bottle) -> URL { bottle.prefixURL.appending(path: ".medium-frames", directoryHint: .isDirectory) }
    private static func file(_ id: Game.ID) -> URL { dir.appending(path: "\(id.uuidString).json") }

    static func load(_ id: Game.ID) -> [PlaySession] {
        (try? Data(contentsOf: file(id))).flatMap { try? JSONDecoder().decode([PlaySession].self, from: $0) } ?? []
    }

    /// Called before a launch: turns measuring on or off and notes what the game is about to run with.
    /// A running Steam client keeps the settings it was started with, and its games inherit them.
    static func prepare(_ game: Game, bottle: Bottle, enabled: Bool, settings: SessionSettings, steamRunning: Bool) {
        let fm = FileManager.default, frames = framesDir(bottle)
        guard enabled else {
            // The driver only writes while the folder exists; finished logs were collected before.
            try? fm.removeItem(at: frames)
            return
        }
        try? fm.createDirectory(at: frames, withIntermediateDirectories: true)
        let mine = frames.appending(path: "\(game.exeName).json"), steam = frames.appending(path: "steam.json")
        try? fm.removeItem(at: mine)
        if steamRunning {
            if var s = (try? Data(contentsOf: steam)).flatMap({ try? JSONDecoder().decode(SessionSettings.self, from: $0) }) {
                s.retina = settings.retina; s.fpsLimit = settings.fpsLimit; s.inStep = settings.inStep   // read from files by every new program
                try? JSONEncoder().encode(s).write(to: mine)
            }
            return
        }
        guard let d = try? JSONEncoder().encode(settings) else { return }
        try? d.write(to: mine)
        if game.steamAppID != nil { try? d.write(to: steam) }
    }

    /// Steam starts without a game: what its environment says counts for the games it starts later.
    static func steamStarted(with settings: SessionSettings, bottle: Bottle) {
        let dir = framesDir(bottle)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        try? JSONEncoder().encode(settings).write(to: dir.appending(path: "steam.json"))
    }

    struct About: Codable { var build: String?; var screen: String?; var game: Game.ID?; var saving: Bool? }

    static func note(_ about: About, for game: Game, bottle: Bottle) {
        try? JSONEncoder().encode(about).write(to: framesDir(bottle).appending(path: "\(game.exeName).about.json"))
    }

    /// The settings changed in the middle of a round.
    static func forget(_ game: Game, bottle: Bottle) { try? FileManager.default.removeItem(at: framesDir(bottle).appending(path: "\(game.exeName).json")) }

    /// Reads logs that have been quiet for a few seconds, adds them to their game's results and
    /// removes them. Logs of unknown programs go too. Returns the games with new results.
    static func collect(games: [Game], bottles: [Bottle], now: Date = .now) -> Set<Game.ID> {
        collecting.lock()
        defer { collecting.unlock() }
        let fm = FileManager.default
        var changed: Set<Game.ID> = []
        for bottle in bottles {
            let files = (try? fm.contentsOfDirectory(at: framesDir(bottle), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for f in files {
                guard let (exe, date) = FrameLog.parse(name: f.lastPathComponent),
                      let modified = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      now.timeIntervalSince(modified) > 2 else { continue }
                // A paused or hidden game writes nothing: while its process lives the log is not
                // finished. (Up to a day; after that the number belongs to someone else.)
                let pid = f.deletingPathExtension().lastPathComponent.split(separator: "-").last.flatMap { pid_t($0) }
                if let pid, kill(pid, 0) == 0, now.timeIntervalSince(modified) < 86_400 { continue }
                defer { try? fm.removeItem(at: f) }
                // "Game.exe" is common: the note says which of them was started last.
                let named = games.filter { $0.bottleID == bottle.id && $0.exeName.caseInsensitiveCompare(exe) == .orderedSame }
                let about = named.first.flatMap { try? Data(contentsOf: framesDir(bottle).appending(path: "\($0.exeName).about.json")) }.flatMap { try? JSONDecoder().decode(About.self, from: $0) }
                guard let game = named.first(where: { $0.id == about?.game }) ?? named.first,
                      let data = try? Data(contentsOf: f) else { continue }
                let settings = (try? Data(contentsOf: framesDir(bottle).appending(path: "\(game.exeName).json")))
                    .flatMap { try? JSONDecoder().decode(SessionSettings.self, from: $0) }
                guard var s = FrameLog.session(times: FrameLog.times(from: data), date: date, settings: settings) else { continue }
                if let about { s.build = about.build; s.screen = about.screen; s.saving = about.saving }
                var all = load(game.id)
                guard !all.contains(where: { $0.date == s.date }) else { continue }
                all.append(s)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                if let d = try? JSONEncoder().encode(Array(all.sorted { $0.date < $1.date }.suffix(kept))) {
                    try? d.write(to: file(game.id), options: .atomic)
                    changed.insert(game.id)
                }
            }
        }
        return changed
    }
}
