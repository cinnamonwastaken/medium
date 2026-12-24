import Foundation

/// "Will it run?": one honest answer from everything Medium knows, the surest source first: how it ran
/// here, whether there is a Mac version, Steam's own tests on SteamOS, the game's files, its shop page.
struct RunRating: Hashable, Sendable {
    enum Level: Int, Comparable, Sendable {
        case no, unsure, likely, good, proven, native
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    var level: Level
    var reasons: [String]

    struct Input: Sendable {
        var nativeMac = false
        var facts: GameFacts?
        var report: SteamShop.LinuxReport?
        var directX: Int?
        var vulkan = false
        var antiCheat: [String] = []
        /// Measured here, longest first.
        var sessions: [PlaySession] = []
        var chip: ChipInfo
    }

    static func rate(_ i: Input) -> RunRating {
        // Half an hour on this Mac says more than any list.
        let played = i.sessions.reduce(0) { $0 + $1.seconds }
        if played >= 1200, let last = i.sessions.last {
            let fps = Int(last.averageFPS.rounded())
            return last.rating == .rough
                ? RunRating(level: .likely, reasons: [L("Läuft bei dir, ruckelt aber: zuletzt \(fps) Bilder pro Sekunde.")])
                : RunRating(level: .proven, reasons: [L("Läuft bei dir: zuletzt \(fps) Bilder pro Sekunde.")])
        }
        if i.nativeMac { return RunRating(level: .native, reasons: [L("Gibt es direkt für den Mac, ganz ohne Medium.")]) }
        if !i.antiCheat.isEmpty {
            return RunRating(level: .no, reasons: [L("Nutzt \(i.antiCheat.formatted(.list(type: .and))). Dieser Schutz gegen Schummeln läuft hier nicht.")])
        }
        if i.report == .antiCheat {
            return RunRating(level: .no, reasons: [L("Der Schutz gegen Schummeln lässt nur echtes Windows zu. Das hat Steam getestet.")])
        }

        var points = 0, why: [String] = []
        switch i.report {
        case .works?: points += 3; why.append(L("Läuft in Steams Tests auch ohne Windows."))
        case .playable?: points += 2; why.append(L("Läuft in Steams Tests ohne Windows, mit kleinen Abstrichen."))
        case .fails?: points -= 3; why.append(L("Lief in Steams Tests ohne Windows nicht."))
        case .untested?, nil: why.append(L("Steam hat es ohne Windows noch nicht getestet."))
        case .antiCheat?: break
        }
        if i.report == nil || i.report == .untested, i.facts?.needsAntiCheat == true {
            points -= 2; why.append(L("Online gegen andere: Oft verhindert der Schutz gegen Schummeln den Start."))
        }
        switch i.directX {
        case 9?, 10?, 11?: points += 1; why.append(L("Nutzt DirectX \(i.directX ?? 11), das Medium gut übersetzt."))
        case 12?: points -= i.chip.supportsKosmicKrisp ? 1 : 2; why.append(L("Nutzt DirectX 12. Das klappt nicht bei jedem Spiel."))
        default: if i.vulkan { points -= 1; why.append(L("Nutzt Vulkan. Das klappt nicht bei jedem Spiel.")) }
        }
        let level: Level = points >= 3 ? .good : points >= 1 ? .likely : points <= -3 ? .no : .unsure
        return RunRating(level: level, reasons: why)
    }

    /// For a list of covers, from what came with the list alone.
    static func quick(_ item: ShopItem) -> Level {
        if item.nativeMac { return .native }
        if item.facts.failsOnLinux { return .no }
        if item.facts.needsAntiCheat { return .unsure }
        return item.facts.runsOnLinux == true ? .good : .unsure
    }
}

extension RunRating.Level {
    var title: String {
        switch self {
        case .native: L("Läuft direkt auf dem Mac")
        case .proven: L("Läuft auf deinem Mac")
        case .good: L("Sollte gut laufen")
        case .likely: L("Läuft wahrscheinlich")
        case .unsure: L("Ungewiss")
        case .no: L("Läuft voraussichtlich nicht")
        }
    }
    /// For a cover.
    var short: String {
        switch self {
        case .native: L("Mac-Version")
        case .proven, .good: L("Läuft gut")
        case .likely: L("Läuft wohl")
        case .unsure: L("Ungewiss")
        case .no: L("Läuft nicht")
        }
    }
    var symbol: String {
        switch self {
        case .native: "checkmark.circle"
        case .proven, .good: "checkmark.circle.fill"
        case .likely: "checkmark.circle"
        case .unsure: "questionmark.circle"
        case .no: "xmark.circle"
        }
    }
}
