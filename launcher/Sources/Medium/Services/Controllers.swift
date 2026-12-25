import Carbon.HIToolbox
import Foundation
import GameController
import IOKit
import Observation

/// The buttons of an XInput controller. Raw values are the names rosetta/xinput reads.
enum PadButton: String, CaseIterable, Identifiable, Codable {
    case a, b, x, y, lb, rb, lt, rt, ls, rs, up, down, left, right, start, back
    var id: String { rawValue }

    enum Style { case xbox, playStation }

    func title(_ style: Style = .xbox) -> String {
        switch (self, style) {
        case (.a, .playStation): L("Kreuz")
        case (.b, .playStation): L("Kreis")
        case (.x, .playStation): L("Quadrat")
        case (.y, .playStation): L("Dreieck")
        case (.lb, .playStation): "L1"
        case (.rb, .playStation): "R1"
        case (.lt, .playStation): "L2"
        case (.rt, .playStation): "R2"
        case (.ls, .playStation): "L3"
        case (.rs, .playStation): "R3"
        case (.start, .playStation): "Options"
        case (.back, .playStation): "Share"
        case (.ls, _): L("Linker Stick (drücken)")
        case (.rs, _): L("Rechter Stick (drücken)")
        case (.up, _): L("Steuerkreuz oben")
        case (.down, _): L("Steuerkreuz unten")
        case (.left, _): L("Steuerkreuz links")
        case (.right, _): L("Steuerkreuz rechts")
        case (.start, _): L("Menü")
        case (.back, _): L("Ansicht")
        default: rawValue.uppercased()
        }
    }
}

/// What a game's buttons do: physical button → the button the game sees. Only changes are kept.
struct PadMap: Codable, Hashable {
    var changes: [String: String] = [:]
    var isEmpty: Bool { changes.isEmpty }

    subscript(_ b: PadButton) -> PadButton {
        get { changes[b.rawValue].flatMap(PadButton.init) ?? b }
        set { changes[b.rawValue] = newValue == b ? nil : newValue.rawValue }
    }

    /// A/B and X/Y swapped, for controllers with Nintendo's layout.
    static let nintendo = PadMap(changes: ["a": "b", "b": "a", "x": "y", "y": "x"])

    /// The file the XInput layer reads.
    var text: String { changes.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)\n" }.joined() }

    static func file(for exeName: String, in bottle: Bottle) -> URL {
        bottle.prefixURL.appending(path: "drive_c/medium/controllers/\(exeName).map")
    }

    /// Takes effect within two seconds, also in a running game.
    func write(for exeName: String, in bottle: Bottle) {
        let fm = FileManager.default, url = Self.file(for: exeName, in: bottle)
        if isEmpty && !fm.fileExists(atPath: url.path) { return }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url, options: .atomic)
    }
}

/// Controllers connected to the Mac. Event-driven; the battery is read when a view asks.
@MainActor @Observable
final class ControllerMonitor {
    /// A real controller, or a phone that acts as one.
    static var hasPad: Bool { !shared.pads.isEmpty || !PhoneLink.shared.playing.isEmpty }
    struct Pad: Identifiable {
        var id: ObjectIdentifier
        var name: String
        var style: PadButton.Style
        /// 0…1, nil when the controller does not say.
        var battery: Double?
        var charging: Bool

        var symbol: String { style == .playStation ? "playstation.logo" : "gamecontroller.fill" }
        var batterySymbol: String {
            guard let battery else { return "battery.0percent" }
            if charging { return "battery.100percent.bolt" }
            return switch battery { case ..<0.13: "battery.0percent"; case ..<0.38: "battery.25percent"
                case ..<0.63: "battery.50percent"; case ..<0.88: "battery.75percent"; default: "battery.100percent" }
        }
    }

    static let shared = ControllerMonitor()
    private(set) var pads: [Pad] = []

    private init() {
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in ControllerMonitor.shared.refresh() }
            }
        }
        refresh()
    }

    func refresh() {
        pads = GCController.controllers().filter { $0.extendedGamepad != nil }.map { c in
            let sony = c.physicalInputProfile is GCDualShockGamepad || c.physicalInputProfile is GCDualSenseGamepad
            return Pad(id: ObjectIdentifier(c), name: c.vendorName ?? c.productCategory, style: sony ? .playStation : .xbox,
                       battery: c.battery.flatMap { $0.batteryState == .unknown ? nil : Double($0.batteryLevel) },
                       charging: c.battery?.batteryState == .charging)
        }
    }
}

// MARK: - Trackpad and keys

/// Whether this Mac has a trackpad: a MacBook's own or a Magic Trackpad.
enum TrackpadHardware {
    @MainActor private static var cached: (at: ContinuousClock.Instant, found: Bool)?

    /// For views, which ask again and again: at most ten seconds old.
    @MainActor static var isPresent: Bool {
        if let c = cached, c.at.duration(to: .now) < .seconds(10) { return c.found }
        let found = search()
        cached = (.now, found)
        return found
    }

    /// A Magic Mouse is listed as a touch surface too, but taller than wide.
    private static func search() -> Bool {
        var devices: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &devices) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(devices) }
        while case let d = IOIteratorNext(devices), d != 0 {
            defer { IOObjectRelease(d) }
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(d, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            if value("MT Built-In") as? Bool == true { return true }
            if let w = value("Sensor Surface Width") as? Int, let h = value("Sensor Surface Height") as? Int, w > h { return true }
        }
        return false
    }
}

/// Names of keys as they are printed on the user's keyboard.
@MainActor enum KeyName {
    static func title(_ code: Int) -> String {
        switch code {
        case 36: L("Eingabetaste")
        case 48: L("Tabulator")
        case 49: L("Leertaste")
        case 51: L("Rückschritt")
        case 53: "Esc"
        case 54: L("Befehl rechts")
        case 55: L("Befehl links")
        case 56: L("Umschalt links")
        case 57: L("Feststelltaste")
        case 58: L("Wahltaste links")
        case 59: L("Control links")
        case 60: L("Umschalt rechts")
        case 61: L("Wahltaste rechts")
        case 62: L("Control rechts")
        case 63: "fn"
        case 76: L("Enter")
        case 117: L("Entfernen")
        case 115: L("Pos 1")
        case 119: L("Ende")
        case 116: L("Bild auf")
        case 121: L("Bild ab")
        case 123: "←"
        case 124: "→"
        case 125: "↓"
        case 126: "↑"
        default: functionKeys[code] ?? printed(code) ?? L("Taste \(code)")
        }
    }

    private static let functionKeys: [Int: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19",
    ]

    /// What the key types on the current layout: Y and Z trade places between languages.
    private static func printed(_ code: Int) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { p -> OSStatus in
            guard let layout = p.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return OSStatus(paramErr) }
            return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).uppercased().nonEmpty
    }
}
