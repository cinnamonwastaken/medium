import SwiftUI

/// What the front of a case shines like.
enum CaseFinish: String, CaseIterable, Identifiable, Sendable {
    case natural, matte, gloss, foil
    var id: Self { self }
    var title: String {
        switch self {
        case .natural: L("Natürlich")
        case .matte: L("Matt")
        case .gloss: L("Glänzend")
        case .foil: L("Hologramm")
        }
    }
}

enum CaseSticker: String, CaseIterable, Identifiable, Sendable {
    case none, star, heart, bolt, leaf, pad
    var id: Self { self }
    var title: String {
        switch self {
        case .none: L("Keiner")
        case .star: L("Stern")
        case .heart: L("Herz")
        case .bolt: L("Blitz")
        case .leaf: L("Blatt")
        case .pad: L("Controller")
        }
    }
    /// A filled icon of Medium's set, and the sticker's colour.
    var look: (icon: String, color: UInt32)? {
        switch self {
        case .none: nil
        case .star: ("star.fill", 0xF5B82E)
        case .heart: ("heart.fill", 0xE8476A)
        case .bolt: ("sticker.bolt", 0x3E7BFA)
        case .leaf: ("sticker.leaf", 0x3FAE5A)
        case .pad: ("sticker.pad", 0x7A4FE0)
        }
    }
}

/// How a case and its disc are made: one for the whole shelf, and any game can have its own.
/// Its text form is also what people share; both editions read the same one (windows/Medium/Core/Design.cs).
struct CaseDesign: Hashable, Sendable {
    var style = CaseStyle.plain
    /// 0xRRGGBB; nil: from the game's art.
    var color: UInt32?
    var finish = CaseFinish.natural
    /// A back with the game's name on the left.
    var spine = false
    var sticker = CaseSticker.none
    var worn = false
    var disc = DiscStyle.printed

    static let colors: [UInt32] = [0x17181C, 0xF2F2F0, 0x8B8F98, 0xC9343A, 0xE8772E, 0xE9BD3C, 0x3FA35B, 0x1FA3A3, 0x2F6BDE, 0x5B45D6, 0x9A45C9, 0xDB5A9B]

    var code: String {
        ["M1", style.rawValue, color.map { String(format: "%06X", $0) } ?? "game", finish.rawValue, spine ? "spine" : "nospine", sticker.rawValue, worn ? "worn" : "new", disc.rawValue].joined(separator: "-")
    }
    init() {}
    init(style: CaseStyle, color: UInt32? = nil, finish: CaseFinish = .natural, spine: Bool = false, sticker: CaseSticker = .none, worn: Bool = false, disc: DiscStyle = .printed) {
        self.style = style; self.color = color; self.finish = finish; self.spine = spine; self.sticker = sticker; self.worn = worn; self.disc = disc
    }
    /// nil for anything that is not a whole code.
    init?(code: String) {
        let p = code.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 8, p[0].uppercased() == "M1" else { return nil }
        let w = p.map { $0.lowercased() }
        guard let style = CaseStyle(rawValue: w[1]), let finish = CaseFinish(rawValue: w[3]), ["spine", "nospine"].contains(w[4]),
              let sticker = CaseSticker(rawValue: w[5]), ["worn", "new"].contains(w[6]), let disc = DiscStyle(rawValue: w[7]) else { return nil }
        if w[2] != "game" {
            guard w[2].count == 6, w[2].allSatisfy(\.isHexDigit), let c = UInt32(w[2], radix: 16) else { return nil }
            color = c
        }
        self.style = style; self.finish = finish; spine = w[4] == "spine"; self.sticker = sticker; worn = w[6] == "worn"; self.disc = disc
    }

    /// Another one each time, but never an ugly pile of everything.
    static func surprise(other than: CaseDesign) -> CaseDesign {
        while true {
            let d = CaseDesign(style: .allCases.randomElement()!, color: Bool.random() ? nil : colors.randomElement(), finish: .allCases.randomElement()!, spine: Int.random(in: 0..<3) == 0,
                               sticker: Int.random(in: 0..<3) == 0 ? .allCases.randomElement()! : .none, worn: Int.random(in: 0..<4) == 0, disc: .allCases.randomElement()!)
            if d != than { return d }
        }
    }
}

/// How the cases stand: read by the covers for every frame, so kept as plain numbers.
struct Shelf: Equatable, Sendable {
    enum Floor: String, CaseIterable, Sendable {
        case off, soft, strong
        var title: String { switch self { case .off: L("Aus"); case .soft: L("Leicht"); case .strong: L("Stark") } }
        var strength: CGFloat { switch self { case .off: 0; case .soft: 0.62; case .strong: 1 } }
    }
    enum Spacing: String, CaseIterable, Sendable {
        case tight, normal, wide
        var title: String { switch self { case .tight: L("Eng"); case .normal: L("Normal"); case .wide: L("Weit") } }
        var pitch: CGFloat { switch self { case .tight: 0.3; case .normal: 0.42; case .wide: 0.6 } }
    }
    enum Lean: String, CaseIterable, Sendable {
        case flat, normal, steep
        var title: String { switch self { case .flat: L("Flach"); case .normal: L("Normal"); case .steep: L("Stark") } }
        var degrees: CGFloat { switch self { case .flat: 30; case .normal: 52; case .steep: 66 } }
    }
    enum Spin: String, CaseIterable, Sendable {
        case still, slow, normal, fast
        var title: String { switch self { case .still: L("Steht"); case .slow: L("Langsam"); case .normal: L("Normal"); case .fast: L("Schnell") } }
        /// Against the usual 40 degrees a second.
        var pace: Double { switch self { case .still: 0; case .slow: 0.45; case .normal: 1; case .fast: 2.6 } }
    }
    var floor = Floor.soft, spacing = Spacing.normal, lean = Lean.normal, spin = Spin.normal
    /// The disc looks out of its case.
    var showsDisc = true

    var code: String { [floor.rawValue, spacing.rawValue, lean.rawValue, spin.rawValue, showsDisc ? "disc" : "nodisc"].joined(separator: "-") }
    init(floor: Floor = .soft, spacing: Spacing = .normal, lean: Lean = .normal, spin: Spin = .normal, showsDisc: Bool = true) {
        self.floor = floor; self.spacing = spacing; self.lean = lean; self.spin = spin; self.showsDisc = showsDisc
    }
    init?(code: String) {
        let w = code.split(separator: "-").map(String.init)
        guard w.count == 5, let f = Floor(rawValue: w[0]), let s = Spacing(rawValue: w[1]), let l = Lean(rawValue: w[2]), let p = Spin(rawValue: w[3]), ["disc", "nodisc"].contains(w[4]) else { return nil }
        self.init(floor: f, spacing: s, lean: l, spin: p, showsDisc: w[4] == "disc")
    }
}

struct LookTheme: Identifiable, Equatable {
    var id: String
    var title: String
    var design: CaseDesign
    var shelf: Shelf
    /// What sticks on every case with it; nil: only what the design brings along.
    var stickers: [Sticker]?

    /// One saved by hand, as it is kept: design, shelf, name.
    var line: String { "\(design.code)|\(shelf.code)|\(title)" }
    init(id: String, title: String, design: CaseDesign, shelf: Shelf) { self.id = id; self.title = title; self.design = design; self.shelf = shelf }
    init?(line: String) {
        let w = line.split(separator: "|", maxSplits: 2).map(String.init)
        guard w.count == 3, let d = CaseDesign(code: w[0]), let s = Shelf(code: w[1]) else { return nil }
        self.init(id: "own " + line, title: w[2], design: d, shelf: s)
    }

    /// The name, or the same one with a number when somebody already has it.
    static func free(_ name: String, taken: (String) -> Bool) -> String {
        guard taken(name) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !taken($0) }!
    }

    @MainActor static var all: [LookTheme] { [
        LookTheme(id: "original", title: "Medium", design: CaseDesign(), shelf: Shelf()),
        LookTheme(id: "console", title: L("Konsole"), design: CaseDesign(style: .console, color: 0x2F6BDE, finish: .gloss), shelf: Shelf()),
        LookTheme(id: "retro", title: "Retro", design: CaseDesign(style: .cartridge, color: 0x8B8F98, worn: true), shelf: Shelf(spacing: .tight)),
        LookTheme(id: "records", title: L("Plattenladen"), design: CaseDesign(style: .box, spine: true, worn: true, disc: .vinyl), shelf: Shelf(spacing: .tight, lean: .steep, spin: .slow)),
        LookTheme(id: "collector", title: L("Sammler"), design: CaseDesign(style: .metal, color: 0x17181C, finish: .gloss, disc: .gold), shelf: Shelf(floor: .strong, spacing: .wide)),
        LookTheme(id: "hologram", title: L("Hologramm"), design: CaseDesign(style: .acrylic, finish: .foil, disc: .holo), shelf: Shelf(floor: .strong)),
    ] }
}

/// The designs people chose. Whoever draws asks here; a change makes the pictures anew.
@MainActor @Observable
final class Designs {
    static let shared = Designs()
    private(set) var common: CaseDesign
    private(set) var own: [String: CaseDesign]
    /// What the user has put on single cases. An empty list: there is nothing on this one, not even the sticker all others have.
    private(set) var stickers: [String: [Sticker]]
    /// What sticks on all cases without stickers of their own. nil: only what the design brings along.
    private(set) var commonStickers: [Sticker]?
    private(set) var shelf: Shelf
    /// Themes the user has saved.
    private(set) var saved: [LookTheme]
    /// The saved theme used last: what is changed afterwards can go back into it.
    private(set) var base: String?
    @ObservationIgnored private let store: UserDefaults

    init(_ store: UserDefaults = .standard) {
        self.store = store
        if let d = store.string(forKey: "caseDesign").flatMap(CaseDesign.init(code:)) { common = d } else {
            // Chosen before there were designs.
            common = CaseDesign(style: store.string(forKey: "caseStyle").flatMap(CaseStyle.init) ?? .plain, disc: store.string(forKey: "discStyle").flatMap(DiscStyle.init) ?? .printed)
        }
        own = (store.dictionary(forKey: "caseDesigns") as? [String: String] ?? [:]).compactMapValues(CaseDesign.init(code:))
        stickers = (store.dictionary(forKey: "caseStickers") as? [String: String] ?? [:]).mapValues { Sticker.read($0) }
        commonStickers = store.string(forKey: "commonStickers").map { Sticker.read($0) }
        let on = store.dictionary(forKey: "lookStickers") as? [String: String] ?? [:]
        saved = (store.stringArray(forKey: "lookThemes") ?? []).compactMap(LookTheme.init(line:)).map { var t = $0; t.stickers = on[t.title].map { Sticker.read($0) }; return t }
        base = store.string(forKey: "lookBase")
        func read<T: RawRepresentable>(_ k: String, _ other: T) -> T where T.RawValue == String { store.string(forKey: k).flatMap(T.init) ?? other }
        let s = Shelf()
        shelf = Shelf(floor: read("shelfFloor", s.floor), spacing: read("shelfSpacing", s.spacing), lean: read("shelfLean", s.lean), spin: read("shelfSpin", s.spin), showsDisc: store.object(forKey: "shelfDisc") as? Bool ?? true)
    }

    static func key(_ appID: Int?, _ name: String) -> String { appID.map { "steam:\($0)" } ?? "name:\(name)" }
    func of(_ e: CatalogEntry) -> CaseDesign { own[Self.key(e.appID, e.name)] ?? common }

    /// nil: none of its own.
    func stickers(of e: CatalogEntry) -> [Sticker]? { stickers[Self.key(e.appID, e.name)] }
    /// What is seen on this case: its own, else those for all games.
    func shown(on e: CatalogEntry) -> [Sticker]? {
        let key = Self.key(e.appID, e.name)
        if let mine = stickers[key] { return mine }
        return own[key].map { $0.sticker != .none } == true ? nil : commonStickers
    }
    func set(common all: [Sticker]?) {
        guard commonStickers != all else { return }
        commonStickers = all; store.set(all.map(Sticker.text), forKey: "commonStickers"); CoverPictures.shared.clear()
    }
    func set(stickers all: [Sticker]?, for key: String) {
        guard stickers[key] != all else { return }
        stickers[key] = all; store.set(stickers.mapValues(Sticker.text), forKey: "caseStickers"); CoverPictures.shared.clear()
    }
    /// The user has thrown one of the own pictures away: it comes off every case.
    func peel(_ kind: String) {
        stickers = stickers.mapValues { $0.filter { $0.kind != kind } }
        store.set(stickers.mapValues(Sticker.text), forKey: "caseStickers"); CoverPictures.shared.clear()
        if let all = commonStickers { set(common: all.filter { $0.kind != kind }) }
        for i in saved.indices { saved[i].stickers?.removeAll { $0.kind == kind } }
        keep()
    }

    func set(_ d: CaseDesign) { guard d != common else { return }; common = d; store.set(d.code, forKey: "caseDesign"); CoverPictures.shared.clear() }
    /// nil: like all others again.
    func set(_ d: CaseDesign?, for key: String) {
        guard own[key] != d else { return }
        own[key] = d; store.set(own.mapValues(\.code), forKey: "caseDesigns"); CoverPictures.shared.clear()
    }
    func forgetOwn() { own = [:]; stickers = [:]; store.removeObject(forKey: "caseDesigns"); store.removeObject(forKey: "caseStickers"); CoverPictures.shared.clear() }
    func set(_ s: Shelf) {
        guard s != shelf else { return }
        shelf = s
        store.set(s.floor.rawValue, forKey: "shelfFloor"); store.set(s.spacing.rawValue, forKey: "shelfSpacing"); store.set(s.lean.rawValue, forKey: "shelfLean")
        store.set(s.spin.rawValue, forKey: "shelfSpin"); store.set(s.showsDisc, forKey: "shelfDisc")
    }
    /// Saves what stands on the shelf now. The same name replaces the older one.
    func save(as name: String) {
        guard var t = LookTheme(line: LookTheme(id: "", title: name, design: common, shelf: shelf).line) else { return }
        t.stickers = commonStickers
        saved.removeAll { $0.title == name }; saved.append(t); keep(); stand(on: t)
    }
    /// Puts what stands on the shelf now into a saved theme, or gives it another name. It keeps its place.
    func change(_ t: LookTheme, to name: String? = nil) {
        guard let i = saved.firstIndex(where: { $0.id == t.id }) else { return }
        let free = LookTheme.free(name ?? t.title) { n in saved.contains { $0.id != t.id && $0.title == n } }
        guard var new = LookTheme(line: LookTheme(id: "", title: free, design: common, shelf: shelf).line) else { return }
        new.stickers = commonStickers
        saved[i] = new; keep(); stand(on: new)
    }
    /// One from somebody else. It never replaces an own one.
    @discardableResult func add(_ name: String, _ design: CaseDesign, _ s: Shelf) -> LookTheme? {
        if let t = (LookTheme.all + saved).first(where: { $0.design == design && $0.shelf == s && $0.stickers == nil }) { return t }
        guard let t = LookTheme(line: LookTheme(id: "", title: LookTheme.free(name) { n in (LookTheme.all + saved).contains { $0.title == n } }, design: design, shelf: s).line) else { return nil }
        saved.append(t); keep()
        return t
    }
    func drop(_ t: LookTheme) { saved.removeAll { $0.id == t.id }; keep(); if base == t.title { stand(on: nil) } }
    private func stand(on t: LookTheme?) { base = t.flatMap { t in saved.contains { $0.id == t.id } ? t.title : nil }; store.set(base, forKey: "lookBase") }
    private func keep() {
        store.set(saved.map(\.line), forKey: "lookThemes")
        store.set(Dictionary(saved.compactMap { t in t.stickers.map { (t.title, Sticker.text($0)) } }) { a, _ in a }, forKey: "lookStickers")
    }
    func use(_ t: LookTheme) { set(t.design); set(common: t.stickers); set(t.shelf); stand(on: t) }
}
