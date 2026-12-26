import Foundation

/// What a disc for a friend is packed in: paper, a pattern, a ribbon and stickers. Its text is the same in both editions
/// (windows/Medium/Core/Wrapping.cs) and on the web page (docs/open): change all three together, and never use a word for something else.
struct Wrapping: Equatable, Sendable {
    enum Pattern: String, CaseIterable, Identifiable, Sendable {
        case plain, play, dots, stripes, hearts, sparkles, checks
        var id: String { rawValue }
        var title: String {
            switch self {
            case .plain: L("Ohne Muster"); case .play: L("Play-Zeichen"); case .dots: L("Punkte"); case .stripes: L("Streifen")
            case .hearts: L("Herzen"); case .sparkles: L("Funken"); case .checks: L("Karos")
            }
        }
        /// One tile of the pattern on a sleeve that is 1000 wide.
        var tile: (wide: Int, high: Int, path: String) {
            switch self {
            case .plain: (1000, 1000, "")
            case .play: (125, 200, "M11.1,36.6L48.8,44.3L22.9,72.7ZM73.6,136.6L111.3,144.3L85.4,172.7Z")
            case .dots: (100, 100, "M37,25A12,12 0 1 1 13,25A12,12 0 1 1 37,25ZM87,75A12,12 0 1 1 63,75A12,12 0 1 1 87,75Z")
            case .stripes: (100, 100, "M0,50L50,0L100,0L0,100ZM100,50L100,100L50,100Z")
            case .hearts: (125, 200, "M31,70C-3,45 11,22 31,38C51,22 65,45 31,70ZM94,170C60,145 74,122 94,138C114,122 128,145 94,170Z")
            case .sparkles: (125, 200, "M31,24Q35,46 57,50Q35,54 31,76Q27,54 5,50Q27,46 31,24ZM94,136Q96,148 108,150Q96,152 94,164Q92,152 80,150Q92,148 94,136Z")
            case .checks: (100, 100, "M0,0L50,0L50,50L0,50ZM50,50L100,50L100,100L50,100Z")
            }
        }
        /// Large areas are quieter than small signs.
        var strength: Double { self == .stripes || self == .checks ? 0.09 : 0.18 }
    }

    static let colors: [UInt32] = [0x5B45D6, 0x2F6BDE, 0x1FA3A3, 0x3FA35B, 0xE9BD3C, 0xE8772E, 0xC9343A, 0xDB5A9B, 0x9A45C9, 0xF2F2F0, 0x3B3B45]
    var color: UInt32
    var pattern = Pattern.plain
    var bow = false
    var stickers: [Sticker] = []

    var code: String { "W1-\(String(format: "%06X", color))-\(pattern.rawValue)-\(bow ? "bow" : "nobow")" }
    init(color: UInt32, pattern: Pattern = .plain, bow: Bool = false, stickers: [Sticker] = []) { (self.color, self.pattern, self.bow, self.stickers) = (color, pattern, bow, stickers) }
    init?(code: String, stickers: String = "") {
        let w = code.split(separator: "-").map(String.init)
        guard w.count == 4, w[0] == "W1", w[1].count == 6, w[1].allSatisfy(\.isHexDigit), let c = UInt32(w[1], radix: 16), let p = Pattern(rawValue: w[2]), ["bow", "nobow"].contains(w[3]) else { return nil }
        self.init(color: c, pattern: p, bow: w[3] == "bow", stickers: Sticker.read(stickers, own: false))
    }

    /// Light paper gets dark signs, golden paper no golden ribbon.
    var isLight: Bool { let r = Double(color >> 16 & 255), g = Double(color >> 8 & 255), b = Double(color & 255); return r * 0.3 + g * 0.59 + b * 0.11 > 200 }
    var ribbon: UInt32 { [0xE9BD3C, 0xF2F2F0, 0xE8772E].contains(color) ? 0xC9343A : 0xE9BD3C }

    static func surprise() -> Wrapping {
        let kinds = (StickerBook.all.isEmpty ? ["star", "heart"] : StickerBook.all.map(\.id)).shuffled()
        return Wrapping(color: colors.randomElement()!, pattern: .allCases.randomElement()!, bow: Bool.random(), stickers: corners(Array(kinds.prefix(Int.random(in: 2...4)))))
    }
    /// Around the window, a little askew.
    static func corners(_ kinds: [String]) -> [Sticker] {
        let at = [(155, 835, 230, -12), (850, 820, 200, 10), (860, 330, 150, 14), (130, 560, 130, -8)]
        return zip(kinds, at).map { Sticker($0, x: $1.0, y: $1.1, size: $1.2, turn: $1.3) }
    }

    // MARK: The last one stays for the next disc

    private static let key = "wrapping", keyOn = "wrappingStickers"
    func keep(in store: UserDefaults = .standard) { store.set(code, forKey: Self.key); store.set(Sticker.text(stickers), forKey: Self.keyOn) }
    static func kept(in store: UserDefaults = .standard) -> Wrapping? { store.string(forKey: key).flatMap { Wrapping(code: $0, stickers: store.string(forKey: keyOn) ?? "") } }
}

extension Parcel {
    /// How it arrives. Discs from before 1.3 say nothing about it: their paper follows from the case or the name, a gift has its bow.
    var paper: Wrapping { wrapping ?? Wrapping(color: wrap, pattern: kind == .gift ? .play : .plain, bow: kind == .gift) }
    /// The first proposal for a new one.
    static func proposal(_ p: Parcel) -> Wrapping {
        if let last = Wrapping.kept() { return last }
        var w = p.paper; w.stickers = Wrapping.corners(p.kind == .gift ? ["heart", "star"] : ["pad", "star"]); return w
    }
}
