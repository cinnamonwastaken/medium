import AppKit

/// Finds the frame limit a game runs most evenly with, one round of play after the other: measure, try the
/// next lower limit, keep the best. Only the limit is touched, because it applies at every start and changes
/// nothing about the picture.
struct AutoTune: Codable, Hashable {
    enum State: String, Codable { case searching, done, off }
    var state = State.searching
    /// Only rounds of this build count (after an update that made things worse).
    var build: String?
    /// The second search, for the picture: what it was before, while something else is tried.
    var sharpBefore: SessionSettings?
    var sharpDone: Bool?

    enum Step: Equatable {
        /// Not enough played with the present limit.
        case wait
        case tryNext(Int)
        case keep(Int)
    }

    /// The rate of the screen whose rounds are judged; of Medium's own when that is unknown or gone.
    static func rate(of screen: String?, among screens: [(name: String, hz: Int)], else main: Int) -> Int {
        screens.first { $0.name == screen }?.hz ?? main
    }

    /// `limits`: whole fractions of the display's rate, 0 = none.
    static func next(limit: Int, metalFX: Bool = false, retina: Bool = false, sessions: [PlaySession], limits: [Int]) -> Step {
        struct Total { var seconds = 0.0, stutters = 0.0, low = 0.0, average = 0.0 }
        var totals: [Int: Total] = [:]
        for s in sessions {
            // Upscaling and Retina change the load: rounds with them say nothing about the limit alone.
            guard let k = s.settings, k.metalFX == metalFX, k.retina == retina else { continue }
            var t = totals[k.fpsLimit, default: Total()]
            t.seconds += s.seconds; t.stutters += Double(s.stutters)
            t.low += s.onePercentLow * s.seconds; t.average += s.averageFPS * s.seconds
            totals[k.fpsLimit] = t
        }
        let known = totals.filter { $0.value.seconds >= SettingsComparison.minimumSeconds }
        guard let now = known[limit] else { return .wait }
        let rate = now.average / now.seconds, low = now.low / now.seconds, stutters = now.stutters / (now.seconds / 60)
        // Even enough already.
        if stutters < 1, low >= rate * 0.8 { return .keep(limit) }
        // Never far below what the game reaches: 30 even frames are no gain for a game that makes 55.
        let free = max(rate, known.values.map { $0.average / $0.seconds }.max() ?? rate)
        // The next limit the game can hold; the display's own rate changes nothing.
        let lower = limits.filter { Double($0) >= free * 0.75 }.filter { $0 > 0 && known[$0] == nil && $0 < (limits.max() ?? 60) && Double($0) <= rate * 1.02 && (limit == 0 || $0 < limit) }
        if let next = lower.max() { return .tryNext(next) }
        let best = known.min { a, b in
            let x = a.value.stutters / (a.value.seconds / 60), y = b.value.stutters / (b.value.seconds / 60)
            return abs(x - y) >= 0.5 ? x < y : a.value.low / a.value.seconds > b.value.low / b.value.seconds
        }
        return .keep(best?.key ?? limit)
    }

    enum Picture: Equatable {
        case wait
        /// Try these settings next, or keep what is there.
        case tryNext(SessionSettings), done, back(SessionSettings)
    }

    /// Once the limit is found. MetalFX draws the picture larger than the game does: instead of Retina it saves
    /// work, without Retina it only makes the picture sharper and costs a little.
    static func picture(now: SessionSettings, before: SessionSettings?, wants: Preferences.Sharpness, sessions: [PlaySession]) -> Picture {
        func total(_ k: SessionSettings) -> (stutters: Double, low: Double, rate: Double)? {
            let all = sessions.filter { $0.settings == k }, seconds = all.reduce(0) { $0 + $1.seconds }
            guard seconds >= SettingsComparison.minimumSeconds else { return nil }
            return (Double(all.reduce(0) { $0 + $1.stutters }) / (seconds / 60), all.reduce(0) { $0 + $1.onePercentLow * $1.seconds } / seconds,
                    all.reduce(0) { $0 + $1.averageFPS * $1.seconds } / seconds)
        }
        guard wants != .off else { return before.map(Picture.back) ?? .done }
        guard let t = total(now) else { return .wait }
        let smooth = t.stutters < 1 && t.low >= t.rate * 0.8
        if let before {
            guard let b = total(before) else { return .back(before) }   // nothing to compare with: no proof, no change
            // Sharper must stay as even as it was; instead of Retina it must run better than before.
            let better = before.retina ? t.stutters <= b.stutters - 0.5 || t.low > b.low * 1.05 : smooth
            return better ? .done : .back(before)
        }
        if now.retina, !now.metalFX, !smooth { return .tryNext(SessionSettings(fpsLimit: now.fpsLimit, metalFX: true, retina: false, inStep: now.inStep)) }
        if !now.retina, !now.metalFX, smooth, wants == .sharp { return .tryNext(SessionSettings(fpsLimit: now.fpsLimit, metalFX: true, retina: false, inStep: now.inStep)) }
        return .done
    }
}

extension Preferences {
    static var tunesGames: Bool { UserDefaults.standard.object(forKey: Key.autoTune) as? Bool ?? true }
}

extension Preferences.Key {
    static let autoTune = "autoTune"
}

extension LibraryStore {
    /// After a round has been read. A limit chosen by hand ends the search for that game.
    func tune(_ id: Game.ID) {
        guard usesRosetta, Preferences.tunesGames, Preferences.measuresSmoothness, let g = games.first(where: { $0.id == id }) else { return }
        // Games that were already set up by hand before this existed stay as they are.
        if g.tuning == nil, g.profile.fpsLimit != UserDefaults.standard.integer(forKey: Preferences.Key.fpsLimit) || g.profile.metalFXUpscaling || g.profile.retina { return }
        var t = g.tuning ?? AutoTune()
        let rounds = (sessions[id] ?? []).filter { $0.saving != true && $0.settings?.inStep == SessionSettings.step(g.profile) && (t.build == nil || $0.build == t.build) && (g.screen == nil || $0.screen == nil || $0.screen == g.screen) }
        let now = SessionSettings(g.profile)
        if t.state == .searching {
            // Of the game's own screen: a limit that is even at 120 Hz need not be at 60.
            let hz = AutoTune.rate(of: g.screen, among: NSScreen.screens.map { ($0.localizedName, $0.maximumFramesPerSecond) },
                                   else: NSScreen.main?.maximumFramesPerSecond ?? 60)
            switch AutoTune.next(limit: now.fpsLimit, metalFX: now.metalFX, retina: now.retina, sessions: rounds, limits: Preferences.fpsChoices(hz: hz)) {
            case .wait: return
            case .tryNext(let n): t.state = .searching; modify(id) { $0.profile.fpsLimit = n; $0.tuning = t }
            case .keep(let n): t.state = .done; modify(id) { $0.profile.fpsLimit = n; $0.tuning = t }
            }
        } else if t.state == .done, t.sharpDone != true {
            func use(_ s: SessionSettings) { modify(id) { $0.profile.fpsLimit = s.fpsLimit; $0.profile.metalFXUpscaling = s.metalFX; $0.profile.retina = s.retina; $0.tuning = t } }
            switch AutoTune.picture(now: now, before: t.sharpBefore, wants: Preferences.sharpness, sessions: rounds) {
            case .wait: return
            case .tryNext(let s): t.sharpBefore = now; use(s)
            case .back(let s): t.sharpBefore = nil; t.sharpDone = true; use(s)
            case .done: t.sharpBefore = nil; t.sharpDone = Preferences.sharpness == .off ? nil : true; if t != g.tuning { modify(id) { $0.tuning = t } }
            }
        }
    }
}
