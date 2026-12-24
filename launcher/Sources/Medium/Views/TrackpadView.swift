import AppKit
import SwiftUI

/// Settings: what games do with the trackpad by default.
struct TrackpadSettings: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage(Preferences.Key.trackpad) private var standard = TrackpadMode.Preset.off
    @State private var confirmApply = false

    var body: some View {
        if !store.usesRosetta {
            Text("Das geht bisher nur, wenn Spiele über Rosetta laufen.").font(.ui(14)).foregroundStyle(QuietStyle())
        } else {
            SettingsCard {
                SettingsToggle(title: L("Trackpad an Spiele anpassen"), text: L("Medium wählt für jedes Spiel Gesten, die dazu passen. Gilt für neue Spiele."),
                               isOn: Binding { standard != .off } set: { standard = $0 ? .auto : .off })
                if !TrackpadHardware.isPresent {
                    Text("Medium findet gerade kein Trackpad an diesem Mac.").font(.ui(14)).foregroundStyle(QuietStyle())
                }
            }
            MoreOptions {
                SettingsRow(title: L("Für alle Spiele übernehmen"), text: L("Auch für die, die schon in deiner Mediathek sind.")) {
                    Button("Übernehmen …") { confirmApply = true }.buttonStyle(SoftButtonStyle()).disabled(store.games.isEmpty)
                }
                TrackpadTable()
            }
            .confirmationDialog("Diese Einstellung für alle Spiele übernehmen?", isPresented: $confirmApply) {
                Button("Übernehmen") { store.applyTrackpadToAllGames() }
            } message: {
                Text(standard == .off ? L("Alle Spiele nehmen das Trackpad dann wieder wie immer. Eigene Änderungen an einzelnen Spielen gehen verloren.")
                     : L("Medium wählt dann für jedes Spiel selbst. Eigene Änderungen an einzelnen Spielen gehen verloren."))
            }
        }
    }
}

/// What the gestures do in each layout, in a few words.
private struct TrackpadTable: View {
    private let layouts = TrackpadMode.Preset.layouts.map { (preset: $0, layout: TrackpadLayout($0)) }

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 10) {
            GridRow {
                Text(verbatim: "")
                ForEach(layouts, id: \.preset) { Text($0.preset.title).font(.ui(14, .semibold)) }
            }
            line
            row(L("Zwei Finger ziehen")) { $0.look == .off ? L("Mausrad") : L("Kamera") }
            row(L("Finger auf und zu")) { $0.pinchZoom ? L("Zoom") : nil }
            row(L("Drei Finger ziehen")) { $0.middleDrag ? L("Mittlere Taste") : nil }
            line
            row(L("Linke Maustaste")) { $0.keys[.left].map(KeyName.title) }
            row(L("Rechte Maustaste")) { $0.keys[.right].map(KeyName.title) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var line: some View { Hairline().gridCellUnsizedAxes(.horizontal) }

    private func row(_ title: String, _ value: @escaping (TrackpadLayout) -> String?) -> some View {
        GridRow {
            Text(title).font(.ui(14))
            ForEach(layouts, id: \.preset) { l in
                let text = value(l.layout)
                Text(text ?? "–").font(.ui(14)).foregroundStyle(QuietStyle())
                    .accessibilityLabel(l.preset.title + ": " + (text ?? L("Nichts")))
            }
        }
    }
}

/// A game's settings: its trackpad mode, with the suggested one. Empty where it could not work.
struct TrackpadGameSettings: View {
    @Environment(LibraryStore.self) private var store
    var gameID: Game.ID

    var body: some View {
        if store.usesRosetta, TrackpadHardware.isPresent, let game = store.games.first(where: { $0.id == gameID }) {
            TrackpadGameRows(game: game)
                // The suggestion is better with the store's text about the game.
                .task(id: game.trackpad.preset) {
                    if game.trackpad.preset == .auto, let app = game.steamAppID { _ = await store.details(for: app) }
                }
        }
    }
}

private struct TrackpadGameRows: View {
    @Environment(LibraryStore.self) private var store
    var game: Game

    private var mode: TrackpadMode { game.trackpad }

    var body: some View {
        SheetGroup(title: "Trackpad") {
            SettingsToggle(title: L("Trackpad anpassen"),
                           text: L("Andere Gesten, damit sich das Spiel ohne Maus besser spielt. Das ist neu, und wie gut es sich anfühlt, hängt vom Spiel ab."),
                           isOn: Binding { mode.isOn } set: { on in change { $0.preset = on ? .auto : .off } })
            if let layout = store.trackpad(for: game).layout {
                layoutChoice
                gestures(layout)
                if layout.look != .off { speed(layout) }
                keys(layout)
                MoreOptions { more(layout) }
                if mode != TrackpadMode(preset: .auto) {
                    SettingsRow(title: L("Trackpad zurücksetzen"), text: L("Medium wählt dann wieder selbst.")) {
                        Button("Zurücksetzen") { store.setTrackpad(TrackpadMode(preset: .auto), for: game.id) }.buttonStyle(SoftButtonStyle())
                    }
                }
            }
        }
    }

    private func change(_ edit: (inout TrackpadMode) -> Void) {
        var m = mode
        edit(&m)
        store.setTrackpad(m, for: game.id)
    }

    // MARK: Layout

    private var layoutChoice: some View {
        let suggested = TrackpadMode.suggestion(for: game, details: game.steamAppID.flatMap { store.steamDetails[$0] })
        let choices = [(value: TrackpadMode.Preset.auto, title: L("Automatisch (\(suggested.title))"))]
            + TrackpadMode.Preset.layouts.map { (value: $0, title: $0.title) }
        // Another layout starts clean; the speed and the keys of the user's hands stay.
        let choice = Binding { mode.preset } set: { new in
            store.setTrackpad(TrackpadMode(preset: new, speed: mode.speed, keys: mode.keys), for: game.id)
        }
        return VStack(alignment: .leading, spacing: 10) {
            SettingsRow(title: L("Belegung"), text: (mode.preset == .auto ? suggested : mode.preset).text) {}
            ViewThatFits(in: .horizontal) {
                ChoiceChips(selection: choice, choices: choices)
                Picker("Belegung", selection: choice) { ForEach(choices, id: \.value) { Text($0.title).tag($0.value) } }
                    .labelsHidden().fixedSize().menuStop()
            }
        }
    }

    // MARK: What the gestures do

    private func gestures(_ l: TrackpadLayout) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 8) {
            gesture(L("Ein Finger"), L("Bewegt den Zeiger oder den Blick, wie immer"))
            gesture(L("Zwei Finger ziehen"), twoFingers(l))
            gesture(L("Finger auf und zu"), l.pinchZoom ? L("Zoomt mit dem Mausrad") : L("Nichts"))
            gesture(L("Drei Finger ziehen"), l.middleDrag ? L("Zieht mit der mittleren Maustaste, meist die Karte") : L("Wie in macOS"))
        }
    }

    private func gesture(_ title: String, _ text: String) -> some View {
        GridRow {
            Text(title).font(.ui(14))
            Text(text).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func twoFingers(_ l: TrackpadLayout) -> String {
        switch (l.look, l.wheel) {
        case (.hold, _): L("Dreht die Kamera, mit rechter Maustaste, solange ein Zeiger zu sehen ist")
        case (.move, _): L("Dreht die Kamera")
        case (.off, .steps): L("Dreht das Mausrad, einen Schritt pro Wisch")
        case (.off, .normal): L("Dreht das Mausrad, wie immer")
        case (.off, .off): L("Nichts")
        }
    }

    // MARK: Speed

    /// Half and double are equally far from the middle.
    private func speed(_ l: TrackpadLayout) -> some View {
        SettingsRow(title: L("Tempo der Kamera"), text: L("Wie weit sie sich mit zwei Fingern dreht.")) {
            HStack(spacing: 10) {
                ArtCircleButton(title: L("Langsamer"), systemImage: "minus") { faster(l, -1) }.disabled(l.speed <= 0.25)
                Slider(value: Binding { log2(l.speed) } set: { v in
                    let new = (pow(2, v) * 100).rounded() / 100
                    if new != l.speed { change { $0.speed = new } }
                }, in: -2...2, step: 0.25) { Text("Tempo der Kamera") }
                    .labelsHidden().frame(width: 130)
                    .accessibilityValue(times(l.speed))
                ArtCircleButton(title: L("Schneller"), systemImage: "plus") { faster(l, 1) }.disabled(l.speed >= 4)
                Text(times(l.speed)).font(.ui(14)).monospacedDigit().foregroundStyle(QuietStyle()).frame(width: 48, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }

    private func faster(_ l: TrackpadLayout, _ n: Double) {
        let v = min(max((log2(l.speed) * 4).rounded() / 4 + n / 4, -2), 2)
        change { $0.speed = (pow(2, v) * 100).rounded() / 100 }
    }

    private func times(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2))) + "×" }

    // MARK: Keys

    private func keys(_ l: TrackpadLayout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsRow(title: L("Tasten statt Klicken"),
                        text: L("Halten wirkt wie eine gedrückte Maustaste, so bleibt der Finger frei zum Zielen. Das Spiel selbst bekommt diese Tasten dann nicht.")) {}
            key(.left, L("Linke Maustaste"), l)
            key(.right, L("Rechte Maustaste"), l)
        }
    }

    private func key(_ button: TrackpadMode.Button, _ title: String, _ l: TrackpadLayout) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.ui(14))
                if let code = l.keys[button], Self.busyKeys.contains(code) {
                    Text("Viele Spiele brauchen diese Taste selbst.").font(.ui(.callout)).foregroundStyle(QuietStyle())
                }
            }
            Spacer(minLength: 16)
            KeyRecorder(title: title, code: l.keys[button]) { code in change { $0.setKey(code, for: button) } }
        }
    }

    /// W A S D, Q E R F, Space, Shift, Control, Tab.
    private static let busyKeys: Set<Int> = [13, 0, 1, 2, 12, 14, 15, 3, 49, 56, 59, 48]

    // MARK: More

    @ViewBuilder private func more(_ l: TrackpadLayout) -> some View {
        SettingsRow(title: L("Zwei Finger ziehen"), text: L("Die rechte Maustaste hält Medium nur, solange das Spiel einen Zeiger zeigt.")) {
            Picker("Zwei Finger ziehen", selection: Binding { l.look } set: { v in change { $0.look = v } }) {
                Text("Mausrad").tag(TrackpadMode.Look.off)
                Text("Kamera").tag(TrackpadMode.Look.move)
                Text("Kamera mit rechter Maustaste").tag(TrackpadMode.Look.hold)
            }
            .labelsHidden().fixedSize().menuStop()
        }
        if l.look == .off {
            SettingsRow(title: L("Mausrad"), text: L("In Schritten springt das Spiel nicht über mehrere Waffen oder Einträge.")) {
                Picker("Mausrad", selection: Binding { l.wheel } set: { v in change { $0.wheel = v } }) {
                    Text("Ein Schritt pro Wisch").tag(TrackpadMode.Wheel.steps)
                    Text("Wie immer").tag(TrackpadMode.Wheel.normal)
                    Text("Aus").tag(TrackpadMode.Wheel.off)
                }
                .labelsHidden().fixedSize().menuStop()
            }
        }
        SettingsToggle(title: L("Mit zwei Fingern zoomen"), text: L("Finger auseinander und zusammen dreht das Mausrad."),
                       isOn: Binding { l.pinchZoom } set: { v in change { $0.pinchZoom = v } })
        SettingsToggle(title: L("Drei Finger für die mittlere Maustaste"), text: L("macOS nutzt drei Finger auch für Mission Control. Stört das, stelle dort auf vier Finger um."),
                       isOn: Binding { l.middleDrag } set: { v in change { $0.middleDrag = v } })
        SettingsToggle(title: L("Ruhige Bewegung"), text: L("Gleicht Zittern aus. Die Bewegung kommt dafür eine Spur später an."),
                       isOn: Binding { l.smooth } set: { v in change { $0.smooth = v } })
        key(.middle, L("Mittlere Maustaste"), l)
    }
}

// MARK: - Key recorder

/// Shows a key's name; a click waits for another one. Esc leaves it as it was.
private struct KeyRecorder: View {
    var title: String
    var code: Int?
    var onChange: (Int?) -> Void
    @State private var recording = false

    var body: some View {
        HStack(spacing: 8) {
            if code != nil, !recording {
                Button { onChange(nil) } label: {
                    Icon("xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Keine Taste").accessibilityLabel(L("\(title): keine Taste"))
            }
            Button { recording.toggle() } label: {
                Text(recording ? L("Taste drücken …") : code.map(KeyName.title) ?? L("Keine Taste"))
            }
            .buttonStyle(SoftButtonStyle())
            .accessibilityLabel(title)
            .accessibilityValue(recording ? L("Taste drücken …") : code.map(KeyName.title) ?? L("Keine Taste"))
            .background {
                if recording {
                    KeyCatcher { new in
                        recording = false
                        if let new, new != code { onChange(new) }
                    }
                }
            }
        }
    }
}

/// Takes the keyboard while a key is chosen. It counts as a text field, so nothing else in Medium
/// (WASD as arrow keys, Esc for back) reacts to the key.
private struct KeyCatcher: NSViewRepresentable {
    /// nil = cancelled.
    var done: (Int?) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let v = CatcherView(frame: .zero)
        v.done = done
        return v
    }
    func updateNSView(_ v: CatcherView, context: Context) { v.done = done }
    static func dismantleNSView(_ v: CatcherView, coordinator: ()) { v.finish(nil, tell: false) }

    final class CatcherView: NSTextView {
        var done: ((Int?) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, monitor == nil else { return }
            alphaValue = 0
            setAccessibilityElement(false)
            window.makeFirstResponder(self)
            KeyInput.shared.recording = true
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
                let code = Int(event.keyCode), flags = event.modifierFlags, isKey = event.type == .keyDown
                let handled = MainActor.assumeIsolated { self?.take(code, flags: flags, isKey: isKey) ?? false }
                return handled ? nil : event
            }
        }

        /// Command stays free for macOS, Caps Lock cannot be held, fn never reaches the game.
        private func take(_ code: Int, flags: NSEvent.ModifierFlags, isKey: Bool) -> Bool {
            if isKey {
                if flags.contains(.command) { finish(nil); return false }
                finish(code == 53 ? nil : code)
                return true
            }
            let pressed: Bool = switch code {
            case 56, 60: flags.contains(.shift)
            case 58, 61: flags.contains(.option)
            case 59, 62: flags.contains(.control)
            default: false
            }
            if pressed { finish(code) }
            return pressed
        }

        /// Clicking elsewhere cancels.
        override func resignFirstResponder() -> Bool {
            if monitor != nil { DispatchQueue.main.async { [weak self] in self?.finish(nil) } }
            return super.resignFirstResponder()
        }

        func finish(_ code: Int?, tell: Bool = true) {
            guard let m = monitor else { return }
            NSEvent.removeMonitor(m)
            monitor = nil
            KeyInput.shared.recording = false
            if tell { done?(code) }
        }
    }
}
