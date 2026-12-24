import Foundation

/// How a game takes the trackpad. Medium's display driver for Wine reads it from
/// C:\medium\trackpad\<exe>.conf (rosetta/winemac, patch 0004), one `key=value` per line.
struct TrackpadMode: Codable, Hashable {
    enum Preset: String, Codable, CaseIterable, Identifiable {
        /// Medium picks one of the others from what it knows about the game.
        case auto, off, camera, shooter, strategy, pointer
        var id: String { rawValue }

        /// The ones with a layout of their own.
        static let layouts: [Preset] = [.camera, .shooter, .strategy, .pointer]

        var title: String {
            switch self {
            case .auto: L("Automatisch")
            case .off: L("Aus")
            case .camera: L("Kamera")
            case .shooter: L("Shooter")
            case .strategy: L("Strategie")
            case .pointer: L("Zeiger")
            }
        }

        /// The kind of game it is meant for.
        var text: String {
            switch self {
            case .auto: L("Medium wählt selbst, was zum Spiel passt.")
            case .off: L("Das Trackpad verhält sich wie immer.")
            case .camera: L("Für Rollenspiele und Spiele, in denen du deine Figur von hinten siehst.")
            case .shooter: L("Für Spiele aus der Ich-Perspektive.")
            case .strategy: L("Für Strategie, Aufbau und Simulation.")
            case .pointer: L("Für Karten, Rätsel, Menüs und alles zum Anklicken.")
            }
        }
    }

    enum Look: String, Codable, CaseIterable { case off, hold, move }
    enum Wheel: String, Codable, CaseIterable { case normal, steps, off }
    enum Button: String, Codable, CaseIterable, Identifiable { case left, right, middle; var id: String { rawValue } }

    var preset: Preset = .off

    // The user's own changes. nil = as the layout has it.
    var look: Look?
    var speed: Double?
    var smooth: Bool?
    var wheel: Wheel?
    var pinchZoom: Bool?
    var middleDrag: Bool?
    /// Button → macOS key code, `noKey` = none on purpose.
    var keys: [String: Int] = [:]

    static let noKey = -1
    static let speeds = 0.2...4.0

    var isOn: Bool { preset != .off }
    var isChanged: Bool { self != TrackpadMode(preset: preset) }

    /// What new games start with (Settings → Trackpad, or the welcome screen). Only the layout is kept.
    static var standard: TrackpadMode {
        get { TrackpadMode(preset: UserDefaults.standard.string(forKey: Preferences.Key.trackpad).flatMap(Preset.init) ?? .off) }
        set { UserDefaults.standard.set(newValue.preset.rawValue, forKey: Preferences.Key.trackpad) }
    }
}

extension Preferences.Key {
    static let trackpad = "defaultTrackpad"
}

extension TrackpadMode {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        preset = c.value(.preset, or: preset)
        look = c.value(.look, or: nil)
        speed = c.value(.speed, or: nil)
        smooth = c.value(.smooth, or: nil)
        wheel = c.value(.wheel, or: nil)
        pinchZoom = c.value(.pinchZoom, or: nil)
        middleDrag = c.value(.middleDrag, or: nil)
        keys = c.value(.keys, or: keys)
    }
}

// MARK: - Layouts

/// Every value of the driver's file: a layout with the user's changes on top.
struct TrackpadLayout: Hashable {
    /// Two-finger drag: nothing special, right button held, or pointer motion without a button.
    var look = TrackpadMode.Look.off
    var speed = 1.0
    var smooth = false
    var wheel = TrackpadMode.Wheel.steps
    var pinchZoom = false
    /// Three fingers drag with the middle button.
    var middleDrag = false
    var keys: [TrackpadMode.Button: Int] = [:]

    /// The keys that act as mouse buttons. Holding the pad down and moving on it at once is the hard part,
    /// so they sit under the left hand while it is on WASD:
    /// - left Option (58), under the thumb. Windows games do not know it, and unlike Command it starts no
    ///   macOS shortcut together with W or Q.
    /// - T (17), one key from the index finger. Mostly chat in online games; F, G, R, V and the digits are
    ///   taken far more often.
    static let buttonKeys: [TrackpadMode.Button: Int] = [.left: 58, .right: 17]

    init(_ preset: TrackpadMode.Preset) {
        switch preset {
        case .camera: look = .hold; smooth = true; pinchZoom = true; keys = Self.buttonKeys
        // One finger already turns the view there. What is hard is shooting and aiming meanwhile.
        case .shooter: keys = Self.buttonKeys
        case .strategy: pinchZoom = true; middleDrag = true
        case .pointer: smooth = true
        case .auto, .off: wheel = .normal
        }
    }

    /// The file for the driver.
    var text: String {
        let key = { (b: TrackpadMode.Button) in "\(b.rawValue)key=\(keys[b].map(String.init) ?? "")" }
        return ([
            "look=\(look.rawValue)",
            "speed=" + String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), speed),
            "smooth=\(smooth ? 1 : 0)",
            "wheel=\(wheel.rawValue)",
            "pinch=\(pinchZoom ? "wheel" : "off")",
            "threefinger=\(middleDrag ? "middle" : "off")",
        ] + TrackpadMode.Button.allCases.map(key)).joined(separator: "\n") + "\n"
    }
}

extension TrackpadMode {
    /// The values in force. nil = off, the driver leaves everything as Wine has it.
    /// `auto` has to be resolved first and counts as `pointer`, the mildest one, otherwise.
    var layout: TrackpadLayout? {
        guard isOn else { return nil }
        var l = TrackpadLayout(preset == .auto ? .pointer : preset)
        if let look { l.look = look }
        if let speed { l.speed = min(max(speed, Self.speeds.lowerBound), Self.speeds.upperBound) }
        if let smooth { l.smooth = smooth }
        if let wheel { l.wheel = wheel }
        if let pinchZoom { l.pinchZoom = pinchZoom }
        if let middleDrag { l.middleDrag = middleDrag }
        for b in Button.allCases {
            guard let code = keys[b.rawValue] else { continue }
            l.keys[b] = (0...127).contains(code) ? code : nil
        }
        return l
    }

    /// Gives a button a key (nil = none). A key does one thing only, so another button loses it.
    mutating func setKey(_ code: Int?, for button: Button) {
        let now = layout?.keys ?? [:]
        for b in Button.allCases where b != button && code != nil && now[b] == code { keys[b.rawValue] = Self.noKey }
        keys[button.rawValue] = code ?? Self.noKey
    }

    // MARK: Automatic

    /// `auto` turned into a layout from what is known about the game; the user's changes stay.
    func resolved(for game: Game, details: SteamStoreDetails?) -> TrackpadMode {
        guard preset == .auto else { return self }
        var m = self
        m.preset = Self.suggestion(for: game, details: details)
        return m
    }

    /// Steam's genres are coarse ("Action") and have no first person, so the store text and the title go first.
    /// They come in Medium's language, German or English.
    static func suggestion(for game: Game, details: SteamStoreDetails?) -> Preset {
        let text = " " + (game.name + " " + (details?.shortDescription ?? "")).lowercased() + " "
        let genres = (details?.genres ?? []).map { $0.lowercased() }
        func says(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        func genre(_ words: String...) -> Bool { genres.contains { g in words.contains { g.contains($0) } } }

        // Shooters seen from above or from the side aim with the pointer.
        let flat = says("top-down", "top down", "twin-stick", "twin stick", "shoot 'em up", "shoot ’em up", "shmup", "bullet hell", "bullet-hell",
                        "side-scroll", "sidescroll", "2d", "pixel", "platformer", "plattformer", "metroidvania", "von oben", "isometri")
        if says("point-and-click", "point and click", "point & click", "visual novel", "deckbuild", "deck-build", "deck build", "card game",
                "kartenspiel", "solitaire", "solitär", "hidden object", "wimmelbild", "puzzle", "rätselspiel") , !says("first-person", "first person", "ego-perspektive", "egoperspektive") {
            return .pointer
        }
        let behind = says("third-person", "third person", "over-the-shoulder", "verfolgerperspektive", "schulterperspektive", "dritten person")
        if !flat, !behind, says("first-person", "first person", "ego-shooter", "egoshooter", "ego-perspektive", "egoperspektive",
                                "ich-perspektive", " fps", "shooter") { return .shooter }
        if behind { return .camera }
        // Simulations of one's own hands (cleaning, driving) are told apart above by their text.
        if genre("strateg", "simulation") || says("turn-based", "rundenbasiert", "real-time strategy", "echtzeitstrategie", "city builder",
                                                  "city-builder", "städtebau", "aufbauspiel", "tower defense", "colony sim") { return .strategy }
        if flat { return .pointer }
        if game.analysis?.engine == .source { return .shooter }
        if game.analysis?.graphics.isSubset(of: [.ddraw]) == true, game.analysis?.graphics.isEmpty == false { return .pointer }
        if says("open world", "open-world", "offene welt", "offenen welt", "action rpg", "action-rpg", "action-rollenspiel", "soulslike", "souls-like") { return .camera }
        // Small studios' action games are mostly flat, the large ones' mostly behind a figure.
        if !genre("indie"), genre("rpg", "rollenspiel") || genre("action") && genre("adventure", "abenteuer") { return .camera }
        if game.analysis?.engine == .unreal, !genre("casual", "gelegenheit", "racing", "renn", "sport") { return .camera }
        return .pointer
    }

    // MARK: The driver's file

    static func file(for exeName: String, in bottle: Bottle) -> URL {
        bottle.prefixURL.appending(path: "drive_c/medium/trackpad/\(exeName.lowercased()).conf")
    }

    private static let writer = DispatchQueue(label: "app.medium.trackpad", qos: .utility)

    /// Writes the file, or takes it away when off. In order and off the main thread; a running game picks it up.
    /// `auto` must be resolved.
    func write(for exeName: String, in bottle: Bottle) {
        let url = Self.file(for: exeName, in: bottle), text = layout?.text
        Self.writer.async { Self.put(text, at: url) }
    }

    /// The same, finished when it returns.
    func writeAndWait(for exeName: String, in bottle: Bottle) async {
        write(for: exeName, in: bottle)
        await withCheckedContinuation { c in Self.writer.async { c.resume() } }
    }

    private static func put(_ text: String?, at url: URL) {
        let fm = FileManager.default
        guard let text else { try? fm.removeItem(at: url); return }
        if let old = try? String(contentsOf: url, encoding: .utf8), old == text { return }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url, options: .atomic)
    }
}
