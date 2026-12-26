import AppKit
import GameController
import SwiftUI

/// A controller as the couch welcome sees it; screenshots hand in a made-up one.
struct CouchPad: Equatable {
    private let id = UUID()   // the same controller comes back as a new one
    var name: String
    var style: PadButton.Style
    var sticks: @MainActor () -> (left: SIMD2<Float>, right: SIMD2<Float>)
    static func == (a: CouchPad, b: CouchPad) -> Bool { a.id == b.id }

    @MainActor init?(_ pad: ControllerMonitor.Pad) {
        guard let c = GCController.controllers().first(where: { ObjectIdentifier($0) == pad.id }) else { return nil }
        self.init(name: pad.name, style: pad.style) { [weak c] in
            guard let g = c?.extendedGamepad else { return (.zero, .zero) }
            return (SIMD2(g.leftThumbstick.xAxis.value, g.leftThumbstick.yAxis.value), SIMD2(g.rightThumbstick.xAxis.value, g.rightThumbstick.yAxis.value))
        }
    }

    init(name: String, style: PadButton.Style, sticks: @escaping @MainActor () -> (left: SIMD2<Float>, right: SIMD2<Float>)) {
        self.name = name; self.style = style; self.sticks = sticks
    }
}

@MainActor @Observable
final class Couch {
    static let shared = Couch()
    /// The welcome is open for this controller.
    var welcome: CouchPad?
    /// Big Picture was opened by a controller, so it may close with it.
    @ObservationIgnored var opened = false
    /// Big Picture is open, wherever Medium's window is.
    private(set) var on = false
    /// A game runs or starts: the controller is its own.
    @ObservationIgnored private(set) var isPlaying = false
    /// Steam needs an answer in its own window; it may stay in front.
    @ObservationIgnored var steamAsks = false
    @ObservationIgnored weak var nav: Navigation?
    @ObservationIgnored private var watcher: (any NSObjectProtocol)?

    func set(_ on: Bool, _ nav: Navigation) {
        self.on = on; self.nav = nav; steamAsks = false
        GCController.shouldMonitorBackgroundEvents = on || isPlaying
        guard watcher == nil else { return }
        watcher = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let path = app?.executableURL?.path ?? ""
            MainActor.assumeIsolated { Couch.shared.cameForward(path) }
        }
    }

    func played(_ now: Bool) {
        let ended = isPlaying && !now
        isPlaying = now
        if ended, on { Task { try? await Task.sleep(for: .seconds(1.2)); if !isPlaying, !NSApp.isActive { bringBack() } } }
    }

    /// Steam opens windows of its own. From the sofa nobody can put them away.
    private func cameForward(_ path: String) {
        guard on, !isPlaying, !steamAsks, ControllerMonitor.hasPad, path.hasPrefix(Paths.support.path),
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) > 2 else { return }
        Task { try? await Task.sleep(for: .milliseconds(300)); if on, !isPlaying, !NSApp.isActive { bringBack() } }
    }

    func bringBack() {
        steamAsks = false
        NSApp.activate(ignoringOtherApps: true)
        FullScreen.shared.window?.makeKeyAndOrderFront(nil)
    }

    static var startsItself: Bool { UserDefaults.standard.object(forKey: Preferences.Key.couch) as? Bool ?? true }
}

extension Preferences.Key {
    static let couch = "couchStartsItself"
}

/// Starts couch mode when a controller connects: the first time with a welcome, later straight into Big Picture.
struct CouchMode: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var known: Set<ObjectIdentifier> = []
    /// Connected while another app was in front: waits until Medium is.
    @State private var waiting: (pad: ObjectIdentifier, since: Date)?
    private let couch = Couch.shared

    var body: some View {
        let ids = ControllerMonitor.shared.pads.map(\.id)
        ZStack {
            if let pad = couch.welcome {
                CouchWelcome(pad: pad) { finish(pad, $0) }.transition(.opacity)
            }
        }
        .onChange(of: ids, initial: true) { _, now in
            let new = now.first { !known.contains($0) }
            known = Set(now)
            if let new { connected(new) }
        }
        .task(id: ControllerMonitor.hasPad) {   // a phone counts too
            guard !ControllerMonitor.hasPad, couch.opened || couch.welcome != nil else { return }
            // An empty battery or a short dropout: the controller often comes back.
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            withAnimation(.smooth(duration: 0.4)) { couch.welcome = nil }
            if couch.opened, nav.bigPicture, !store.anyGameRunning { nav.leaveBigPicture() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard let w = waiting else { return }
            waiting = nil
            if w.since.timeIntervalSinceNow > -300, known.contains(w.pad) { connected(w.pad) }
        }
        .onChange(of: nav.bigPicture, initial: true) {
            couch.set(nav.bigPicture, nav)
            if !nav.bigPicture { couch.opened = false; CouchSound.restore() }
        }
    }

    private func connected(_ id: ObjectIdentifier) {
        // Back after a short dropout, in the middle of the calibration: the new one goes on where the old one was.
        if let w = couch.welcome, let p = ControllerMonitor.shared.pads.first(where: { $0.id == id }), p.name == w.name, let new = CouchPad(p) { couch.welcome = new; return }
        guard Couch.startsItself, !store.anyGameRunning, store.launching.isEmpty, couch.welcome == nil,
              let pad = ControllerMonitor.shared.pads.first(where: { $0.id == id }) else { return }
        guard NSApp.isActive else { waiting = (id, .now); return }
        // Never over something half typed.
        guard NSApp.windows.allSatisfy({ $0.attachedSheet == nil }) else { return }
        let first = PadTune.all[pad.name] == nil
        if !nav.bigPicture {
            if let tv = CouchSound.television() { FullScreen.shared.move(to: tv.screen); CouchSound.toTelevision(tv.device) }
            nav.enterBigPicture()
            couch.opened = true
        }
        if first { withAnimation(.smooth(duration: 0.4)) { couch.welcome = CouchPad(pad) } }
    }

    private func finish(_ pad: CouchPad, _ tune: PadTune?) {
        PadTune.all[pad.name] = tune ?? PadTune.all[pad.name] ?? PadTune()
        PadInput.shared.retune()
        store.writeSticks()
        withAnimation(.smooth(duration: 0.5)) { couch.welcome = nil }
    }
}

extension LibraryStore {
    /// Also reaches a game that runs: rosetta/xinput looks at the file every two seconds.
    func writeSticks() {
        guard usesRosetta else { return }
        let names = ControllerMonitor.shared.pads.map(\.name), all = bottles
        Task.detached(priority: .utility) { for b in all { PadTune.write(for: names, in: b) } }
    }
}

/// Hello, two moves to calibrate the sticks, and what the buttons do.
struct CouchWelcome: View {
    @Environment(\.lessMotion) private var lessMotion
    var pad: CouchPad
    /// nil = skipped, nothing measured.
    var done: (PadTune?) -> Void

    enum Step: Int { case hello, rest, turn, tour }
    @State private var step = Step.hello
    @State private var tune = PadTune()
    @State private var left = StickTest()
    @State private var right = StickTest()
    @State private var at: (left: SIMD2<Float>, right: SIMD2<Float>) = (.zero, .zero)
    @State private var held = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 14) {
                Text(title).font(.ui(46, .bold)).accessibilityAddTraits(.isHeader)
                Text(text).font(.ui(20)).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: 760)
            }
            .multilineTextAlignment(.center)
            middle.frame(minHeight: 300).padding(.top, 30)
            Spacer(minLength: 0)
            HStack(spacing: 30) {
                if step != .hello { Button { next() } label: { PadHint(key: .confirm, text: step == .tour ? L("Los geht’s") : L("Weiter"), swapped: tune.swapped, style: pad.style) }.buttonStyle(.plain) }
                if step != .tour { Button { done(nil) } label: { PadHint(key: .menu, text: L("Überspringen"), style: pad.style) }.buttonStyle(.plain) }
            }
            .frame(height: 34)
        }
        .id(step)
        .transition(lessMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: 48)), removal: .opacity.animation(.smooth(duration: 0.12))))
        .padding(.horizontal, 40).padding(.top, max(40, FullScreen.shared.strip + 20)).padding(.bottom, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ZStack { Color.black; HomeScene(image: nil, tint: [.indigo, .teal, .purple, .blue][step.rawValue], moving: !lessMotion, alone: true) }.ignoresSafeArea() }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onAppear { PadInput.shared.probe = { press($0) } }
        .onDisappear { PadInput.shared.probe = nil }
        .onExitCommand { done(nil) }
        .task(id: step) { await watch() }
        .accessibilityAddTraits(.isModal)
    }

    private var title: String {
        switch step {
        case .hello: L("Willkommen auf der Couch")
        case .rest: L("Lass beide Sticks los")
        case .turn: L("Mal beide Discs aus")
        case .tour: L("So steuerst du Medium")
        }
    }

    private var text: String {
        switch step {
        case .hello: L("\(pad.name) ist verbunden. Drück die Taste, mit der du bestätigen willst.")
        case .rest: held ? L("Da bewegt sich noch etwas. Leg den Controller kurz hin.") : L("Medium merkt sich, wo sie stehen.")
        case .turn: L("Dreh jeden Stick einmal langsam ganz außen herum.")
        case .tour: L("Medium startet ab jetzt von selbst so, sobald du den Controller verbindest.")
        }
    }

    @ViewBuilder private var middle: some View {
        switch step {
        case .hello:
            HStack(spacing: 26) {
                face(.confirm); face(.back)
            }
        case .rest, .turn:
            HStack(spacing: 70) {
                StickDisc(test: left, at: at.left, painted: step == .turn).accessibilityLabel(L("Linker Stick"))
                StickDisc(test: right, at: at.right, painted: step == .turn).accessibilityLabel(L("Rechter Stick"))
            }
        case .tour:
            VStack(alignment: .leading, spacing: 20) {
                tip(.stick, L("Spiele wählen")); tip(.confirm, L("Spielen")); tip(.extra, L("Seite des Spiels öffnen"))
                tip(.shoulders, L("Zu Shop, Freunden und mehr")); tip(.both, L("Im Spiel kurz halten: Schnellmenü mit Pause")); tip(.menu, L("Zurück zum normalen Medium"))
            }
        }
    }

    private func face(_ key: PadHint.Key) -> some View {
        Button { press(key == .confirm ? .a : .b) } label: {
            Text(PadHint.word(key, style: pad.style)).font(.system(size: 50, weight: .bold)).foregroundStyle(.black)
                .frame(width: 120, height: 120).background(.white, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func tip(_ key: PadHint.Key, _ text: String) -> some View {
        HStack(spacing: 20) {
            Text(PadHint.word(key, style: pad.style, swapped: tune.swapped)).font(.system(size: 17, weight: .bold)).foregroundStyle(.black)
                .padding(.horizontal, 14).frame(minWidth: 40, minHeight: 40).lineLimit(1).fixedSize().background(.white.opacity(0.92), in: Capsule())
                .frame(width: 160, alignment: .trailing)
            Text(text).font(.ui(20, .medium))
        }
        .accessibilityElement(children: .combine)
    }

    private func press(_ b: PadInput.Face) {
        switch (step, b) {
        case (_, .menu): step == .tour ? done(tune) : done(nil)
        case (.hello, .a): tune.swapped = false; go(.rest)
        case (.hello, .b): tune.swapped = true; go(.rest)
        case (.hello, _): break
        case (_, .a) where !tune.swapped, (_, .b) where tune.swapped: next()
        default: break
        }
    }

    private func next() {
        switch step {
        case .hello: break
        case .rest: go(.turn)
        case .turn: tune.left = left.result; tune.right = right.result; go(.tour)
        case .tour: done(tune)
        }
    }

    private func go(_ s: Step) {
        Haptics.thump()
        withAnimation(.smooth(duration: 0.4)) { step = s }
    }

    /// The sticks are read, not waited for: at rest a controller sends nothing.
    private func watch() async {
        guard step == .rest || step == .turn else { return }
        do {
            try await Task.sleep(for: .milliseconds(step == .rest ? 900 : 200))   // the thumb leaves first
            var calm = 0
            while true {
                let now = (Couch.shared.welcome ?? pad).sticks()   // another one after a dropout
                if now != at { at = now }
                if step == .rest {
                    let l = left.resting(now.left), r = right.resting(now.right)
                    calm = l && r ? calm + 1 : 0
                    if held == (calm > 0) { withAnimation(.smooth(duration: 0.25)) { held = calm == 0 } }
                    if calm >= 75 { next(); return }
                } else {
                    var l = left, r = right
                    l.turning(now.left); r.turning(now.right)
                    if l != left { left = l }
                    if r != right { right = r }
                    if l.isRound, r.isRound { try await Task.sleep(for: .milliseconds(500)); next(); return }
                }
                try await Task.sleep(for: .milliseconds(16))
            }
        } catch {}
    }
}

/// A disc that the stick paints as it goes round, with a dot where the stick stands.
private struct StickDisc: View {
    var test: StickTest
    var at: SIMD2<Float>
    var painted: Bool
    private let size: CGFloat = 220

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.08))
            if painted {
                // One picture, uncovered part by part: separate slices would show seams.
                Circle().fill(AngularGradient(colors: [.pink, .orange, .yellow, .green, .cyan, .blue, .purple, .pink], center: .center)).opacity(0.85)
                    .mask {
                        ZStack {
                            ForEach(0..<StickTest.parts, id: \.self) { i in
                                Wedge(part: i, of: StickTest.parts).opacity(test.rim[i] > 0 ? 1 : 0).animation(.smooth(duration: 0.25), value: test.rim[i] > 0)
                            }
                        }
                    }
                Circle().fill(.black.opacity(0.45)).frame(width: size * 0.3)
            }
            Circle().fill(.white).frame(width: 26).shadow(color: .black.opacity(0.4), radius: 6)
                .offset(x: CGFloat(at.x) * (size / 2 - 22), y: -CGFloat(at.y) * (size / 2 - 22))
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(painted ? (Double(test.rim.count { $0 > 0 }) / Double(StickTest.parts)).formatted(.percent.precision(.fractionLength(0))) : "")
    }
}

/// 0 = up, clockwise, as `StickTest` counts.
private struct Wedge: Shape {
    var part: Int, of: Int

    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), step = 360 / Double(of), from = Double(part) * step - 90 - step / 2
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: r.width / 2, startAngle: .degrees(from), endAngle: .degrees(from + step + 0.6), clockwise: false)
        p.closeSubpath()
        return p
    }
}
