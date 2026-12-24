import Foundation
import simd

/// What calibration found out about one controller: where its sticks rest, how far they reach, and which button confirms.
struct PadTune: Codable, Hashable {
    struct Stick: Codable, Hashable {
        var x: Float = 0, y: Float = 0
        /// Around the resting place nothing counts.
        var dead: Float = 0.1
        var reach: Float = 1

        func fix(_ v: SIMD2<Float>) -> SIMD2<Float> {
            let d = v - SIMD2(x, y), n = simd_length(d)
            guard n > dead else { return .zero }
            return simd_clamp(d / n * ((n - dead) / max(reach - dead, 0.3)), SIMD2(repeating: -1), SIMD2(repeating: 1))
        }
    }
    var left = Stick(), right = Stick()
    /// B (or circle) confirms and A goes back.
    var swapped = false

    /// For rosetta/xinput: rest, quiet zone and reach of both sticks in XInput's units.
    var text: String { [left, right].flatMap { [$0.x, $0.y, $0.dead, $0.reach] }.map { String(Int($0 * 32767)) }.joined(separator: " ") }

    // MARK: Kept per kind of controller

    private static let key = "padTunes"
    static var all: [String: PadTune] {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: PadTune].self, from: $0) } ?? [:] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    /// Games see the calibration of the one controller; with several nobody could tell them apart.
    static func write(for names: [String], in bottle: Bottle) {
        let url = bottle.prefixURL.appending(path: "drive_c/medium/controllers/sticks.cal"), fm = FileManager.default
        guard names.count == 1, let t = all[names[0]], t.left != Stick() || t.right != Stick() else { try? fm.removeItem(at: url); return }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(t.text.utf8).write(to: url, options: .atomic)
    }
}

/// Watches one stick: first at rest, then once around.
struct StickTest: Equatable {
    static let parts = 16
    private(set) var rest: [SIMD2<Float>] = []
    private(set) var rim = [Float](repeating: 0, count: parts)

    /// False when the stick is being held: then resting starts over.
    mutating func resting(_ v: SIMD2<Float>) -> Bool {
        if simd_length(v) > 0.3 || rest.first.map({ simd_distance($0, v) > 0.12 }) == true { rest = []; return false }
        rest.append(v)
        return true
    }

    mutating func turning(_ v: SIMD2<Float>) {
        let d = v - middle, n = simd_length(d)
        guard n > 0.55 else { return }
        let i = Self.part(d)
        rim[i] = max(rim[i], n)
    }

    /// 0 = up, clockwise.
    static func part(_ d: SIMD2<Float>) -> Int {
        let turn = (atan2(d.x, d.y) / (2 * .pi) + 1 + 0.5 / Float(parts)).truncatingRemainder(dividingBy: 1)
        return min(Int(turn * Float(parts)), parts - 1)
    }

    var middle: SIMD2<Float> { rest.isEmpty ? .zero : rest.reduce(.zero, +) / Float(rest.count) }
    var isRound: Bool { !rim.contains(0) }

    var result: PadTune.Stick {
        let m = middle, noise = rest.map { simd_distance($0, m) }.max() ?? 0
        let seen = rim.filter { $0 > 0 }.sorted()
        // A stick that was not turned keeps its full way.
        let reach = seen.count < Self.parts / 2 ? 1 : min(max(seen[seen.count / 2] * 0.97, 0.7), 1)
        return .init(x: m.x, y: m.y, dead: min(max(noise * 2 + 0.04, 0.06), 0.25), reach: reach)
    }
}
