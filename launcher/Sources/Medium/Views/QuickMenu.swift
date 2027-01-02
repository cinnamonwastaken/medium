import AppKit
import Carbon.HIToolbox
import GameController
import SwiftUI

/// A small menu over the running game: ⌥⌘G, or View and Menu held together on a controller.
@MainActor @Observable
final class QuickMenu {
    static let shared = QuickMenu()
    private(set) var isOpen = false
    /// "End" was pressed once: the next press ends the game.
    private(set) var ending = false
    @ObservationIgnored private var game: Game.ID?
    @ObservationIgnored private var panel: NSPanel?
    var window: NSWindow? { panel }
    /// ⌘Q belongs to Medium only while the game itself is in front.
    @ObservationIgnored private var quitKey: EventHotKeyRef?
    /// The game that was in front when ⌘Q was taken, and its process.
    @ObservationIgnored private var quits: (game: Game.ID, pid: pid_t)?
    @ObservationIgnored private var front: NSObjectProtocol?
    @ObservationIgnored private weak var store: LibraryStore?
    @ObservationIgnored private var hotKey: EventHotKeyRef?
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private var holding: Task<Void, Never>?

    /// Listens only while a game runs, so the keys are free the rest of the time.
    func update(_ store: LibraryStore) {
        self.store = store
        let on = store.anyGameRunning && store.usesRosetta && Preferences.quickMenu
        GCController.shouldMonitorBackgroundEvents = on || Couch.shared.on
        Couch.shared.played(store.anyGameRunning || !store.launching.isEmpty)
        if on { listen(); followFront() } else {
            if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
            if let front { NSWorkspace.shared.notificationCenter.removeObserver(front); self.front = nil }
            takeQuit(nil)
            if !store.anyGameRunning { close(backToGame: false) }
        }
    }

    private func listen() {
        guard hotKey == nil else { return }
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                let n = id.id
                MainActor.assumeIsolated { if n == 2 { QuickMenu.shared.end() } else { QuickMenu.shared.toggle() } }
                return noErr
            }, 1, &kind, nil, &handler)
        }
        RegisterEventHotKey(UInt32(kVK_ANSI_G), UInt32(cmdKey | optionKey), EventHotKeyID(signature: 0x4D44_4D51, id: 1), GetApplicationEventTarget(), 0, &hotKey)
    }

    private func followFront() {
        if front == nil {
            front = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
                // Named by the notification: `frontmostApplication` can still hold the one before.
                let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier
                MainActor.assumeIsolated { QuickMenu.shared.lookAtFront(pid, switched: true) }
            }
        }
        lookAtFront()
    }

    /// `switched`: another program came to the front just now.
    private func lookAtFront(_ pid: pid_t? = nil, switched: Bool = false) {
        let pid = pid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        // Given back at once: looking for the game takes a moment, and another program's ⌘Q is its own.
        if pid != quits?.pid { takeQuit(nil) }
        guard let store, let pid, pid != ProcessInfo.processInfo.processIdentifier else { return }
        // Back in the game with the question still open: one press alone must not end it.
        if switched { ending = false }
        Task {
            guard let game = await store.runningGame(with: pid), hotKey != nil,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            takeQuit((game, pid))
        }
    }

    private func takeQuit(_ game: (game: Game.ID, pid: pid_t)?) {
        quits = game
        if game != nil, quitKey == nil {
            RegisterEventHotKey(UInt32(kVK_ANSI_Q), UInt32(cmdKey), EventHotKeyID(signature: 0x4D44_4D51, id: 2), GetApplicationEventTarget(), 0, &quitKey)
        } else if game == nil, let k = quitKey { UnregisterEventHotKey(k); quitKey = nil }
    }

    /// ⌘Q, or the button: asks once, then ends the game.
    func end() {
        guard isOpen else {
            let front = quits?.game
            open(store?.games.first { $0.id == front }, preview: false)
            withAnimation(.smooth(duration: 0.2)) { ending = isOpen }
            return
        }
        guard ending, let game, let store else { withAnimation(.smooth(duration: 0.2)) { ending = true }; return }
        store.stop(game); close(backToGame: false)
    }

    /// Back to the game first, so the picture shows the game and not one that noticed the menu.
    func picture() {
        guard let store, let id = game, let g = store.games.first(where: { $0.id == id }) else { return }
        close()
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            if let file = await store.picture(of: g) { GameToast.show(L("Bild gesichert"), picture: file) }
            else if store.isRunning(id) { GameToast.show(L("Von diesem Spiel kann Medium kein Bild machen. ⇧⌘3 geht immer.")) }
        }
    }

    /// Both small buttons of a controller, held for a moment.
    func pad(both down: Bool) {
        holding?.cancel(); holding = nil
        guard down, hotKey != nil else { return }
        holding = Task { do { try await Task.sleep(for: .milliseconds(500)) } catch { return }; KeyInput.shared.used(); toggle() }
    }

    func toggle() { isOpen ? close() : open() }

    func open(_ chosen: Game? = nil, preview: Bool? = nil) {
        guard let store, !isOpen, let game = chosen ?? store.games.first(where: { store.isRunning($0.id) }) else { return }
        // A game handed in without saying more is the one a test copy shows.
        let preview = preview ?? (chosen != nil)
        isOpen = true; ending = false; self.game = game.id
        let p = QuickPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 400), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false   // panels vanish by default when their app is not in front
        p.level = preview ? .normal : .screenSaver   // the game's own full screen lies at 26
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.backgroundColor = .clear; p.isOpaque = false; p.hasShadow = true
        p.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: AccessibleRoot { QuickMenuView(id: game.id) }.environment(store).environment(self).font(.ui(.body)))
        host.sizingOptions = [.preferredContentSize]
        p.contentView = host
        let size = host.fittingSize
        p.setContentSize(size)
        p.settle()
        panel = p
        _ = PageKeys.of(p)
        p.alphaValue = 0
        // Medium in front makes the game let go of the mouse and of its place above everything.
        if preview { p.orderBack(nil) } else { NSApp.activate(ignoringOtherApps: true); p.makeKeyAndOrderFront(nil) }
        NSAnimationContext.runAnimationGroup { $0.duration = Accessible.lessMotion ? 0 : 0.18; p.animator().alphaValue = 1 }
    }

    /// `backToGame`: the game comes to the front again, and goes on if it was paused.
    func close(backToGame: Bool = true) {
        guard isOpen, let p = panel else { return }
        isOpen = false; panel = nil; game = nil
        NSAnimationContext.runAnimationGroup { $0.duration = Accessible.lessMotion ? 0 : 0.14; p.animator().alphaValue = 0 } completionHandler: { MainActor.assumeIsolated { p.orderOut(nil) } }
        guard backToGame, let store else { return }
        for g in store.games where store.isRunning(g.id) { store.resume(g.id); store.bringForward(g.id) }
    }
}

/// Without a title bar a panel would not take the keys.
private final class QuickPanel: NSPanel, NSWindowDelegate {
    override var canBecomeKey: Bool { true }
    private lazy var place = (NSScreen.main ?? NSScreen.screens[0]).frame
    /// In the middle, a little above it: clear of the camera and of the game's own bars at the bottom. Friends and volume
    /// come a moment later and make it grow, so it finds its middle again each time.
    func settle() {
        if delegate == nil { delegate = self }
        let y = place.midY - frame.height / 2 + place.height * 0.04
        setFrameOrigin(NSPoint(x: place.midX - frame.width / 2, y: max(min(y, place.maxY - frame.height - 40), place.minY + 8)))
    }
    func windowDidResize(_ notification: Notification) { settle() }
    override func cancelOperation(_ sender: Any?) { QuickMenu.shared.close() }
}

extension Preferences {
    static var quickMenu: Bool { UserDefaults.standard.object(forKey: Key.quickMenu) as? Bool ?? true }
}
extension Preferences.Key { static let quickMenu = "quickMenu" }

struct QuickMenuView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(QuickMenu.self) private var menu
    var id: Game.ID
    @State private var limit = 0
    @State private var volume: Double?
    @State private var tint: Color?

    var body: some View {
        if let game = store.games.first(where: { $0.id == id }) {
            let paused = store.paused.contains(id)
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 16) {
                    PosterArt(source: game.art, name: game.name) { tint = $0 }.frame(width: 60, height: 90).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(game.name).font(.ui(22, .bold)).lineLimit(2)
                        TimelineView(.everyMinute) { _ in Text(line).font(.ui(14)).monospacedDigit().foregroundStyle(QuietStyle()) }
                        if paused { Label("Angehalten", icon: "pause.fill").font(.ui(14, .semibold)) }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    Button(paused ? "Weiterspielen" : "Zurück ins Spiel", icon: "play.fill") { menu.close() }.buttonStyle(PrimaryCapsuleButtonStyle())
                    if !paused { Button("Anhalten", icon: "pause.fill") { store.pause(id) }.buttonStyle(SoftButtonStyle()).help("Friert das Spiel ein, bis du weiterspielst") }
                    Button(menu.ending ? "Wirklich beenden?" : "Beenden", icon: "stop.fill") { menu.end() }.buttonStyle(SoftButtonStyle())
                }
                if !paused, store.playsOnline(game) { Text("Online-Spiele trennen dich, wenn sie länger angehalten sind.").font(.ui(13)).foregroundStyle(QuietStyle()) }
                if let volume {
                    row(L("Lautstärke")) {
                        HStack(spacing: 12) {
                            ArtCircleButton(title: L("Leiser"), systemImage: "minus") { change(volume - 0.1) }.disabled(volume <= 0)
                            Slider(value: Binding { volume } set: { change($0) }, in: 0...1) { Text("Lautstärke") }.labelsHidden().tint(.white)
                                .accessibilityValue(volume.formatted(.percent.precision(.fractionLength(0))))
                            ArtCircleButton(title: L("Lauter"), systemImage: "plus") { change(volume + 0.1) }.disabled(volume >= 1)
                        }
                    }
                }
                if RosettaRuntime.hasLiveLimit, !game.isMacProgram {
                    row(L("Bildrate")) {
                        ChoiceChips(selection: Binding { limit } set: { limit = $0; store.care.userLimit($0, for: id) },
                                    choices: Preferences.fpsChoices().filter { game.profile.fpsLimit == 0 || $0 <= game.profile.fpsLimit }.map { ($0, "\($0)") })
                    }
                }
                if TrackpadHardware.isPresent {
                    row(L("Trackpad")) {
                        ChoiceChips(selection: Binding { store.trackpad(for: game).preset } set: { p in let old = store.trackpad(for: game); store.setTrackpad(TrackpadMode(preset: p, speed: old.speed, keys: old.keys), for: id) },
                                    choices: ([.off] + TrackpadMode.Preset.layouts).map { ($0, $0.title) })
                    }
                }
                let goals = game.steamAppID.map { app in (store.achievementLists[app] ?? []).filter { game.goals.contains($0.id) && !$0.isUnlocked } } ?? []
                if !goals.isEmpty { row(L("Deine Ziele")) { VStack(alignment: .leading, spacing: 12) { ForEach(goals) { AchievementRow(item: $0) } } } }
                if !store.family.isOn, store.shop.friends.contains(where: { $0.presence != .offline }) { QuickFriends(game: game) }
                if RosettaRuntime.hasShots, !game.isMacProgram {
                    Button("Bildschirmfoto", icon: "photo") { menu.picture() }.buttonStyle(SoftButtonStyle())
                }
            }
            .padding(28)
            .frame(width: 480, alignment: .leading)
            .fixedSize()
            .background { TintSurface(tint: tint) }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .preferredColorScheme(.dark)
            .startsWithKeys(id)
            .task {
                let on = store.care.limit(of: id)
                limit = on == 0 ? Preferences.fpsChoices().last ?? 60 : on
                volume = MacVolume.level
                await store.shop.refreshFriends(store)
            }
        }
    }

    private func change(_ v: Double) { let n = min(max(v, 0), 1); volume = n; MacVolume.set(n) }

    private var line: String {
        var parts = [L("\(playtimeText(max(store.minutesPlaying(id), 1))) gespielt"), Date.now.formatted(date: .omitted, time: .shortened)]
        if let b = PlayReminder.battery() { parts.append(L("\(b) % Akku")) }
        return parts.joined(separator: " · ")
    }

    private func row<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) { Text(title).font(.ui(14, .semibold)); content() }
    }
}

// MARK: - Pause

extension LibraryStore {
    func programs(of id: Game.ID) async -> [WindowsProcess] {
        guard let g = games.first(where: { $0.id == id }), let b = bottle(g.bottleID) else { return [] }
        let dir = g.steamAppID.flatMap { steamInstalled[$0]?.installDir } ?? URL(filePath: g.exePath).deletingLastPathComponent()
        let others = otherPrograms(than: g)
        return await Task.detached { WindowsProcess.belonging(to: dir, exe: g.exeName, others: others, in: WindowsProcess.all(in: b)) }.value
    }

    func runningGame(with pid: pid_t) async -> Game.ID? {
        for g in games where isRunning(g.id) && !g.isMacProgram { if await programs(of: g.id).contains(where: { $0.pid == pid }) { return g.id } }
        return nil
    }

    /// Keeps it for the recap too.
    func picture(of g: Game) async -> URL? {
        guard usesRosetta, isRunning(g.id), let b = bottle(g.bottleID) else { return nil }
        let exes = Set(await programs(of: g.id).map(\.exeName)).union([g.exeName])
        guard let file = await GameShots.take(exes, in: b, name: g.name) else { return nil }
        pictures[g.id, default: []].append(file)
        return file
    }

    /// Freezes the game's programs where they are: no work, no sound, no heat.
    func pause(_ id: Game.ID) {
        guard usesRosetta, isRunning(id), !paused.contains(id), games.first(where: { $0.id == id })?.isMacProgram != true else { return }
        withAnimation(.smooth(duration: 0.2)) { _ = paused.insert(id) }
        pauses[id, default: Pauses()].begin()
        playLog.update(self)   // from here on it does not count as played
        Task {
            // The game first has to notice that it is no longer in front, or its window would stay above everything.
            try? await Task.sleep(for: .milliseconds(400))
            let all = await programs(of: id)
            guard paused.contains(id) else { return }
            all.forEach { kill($0.pid, SIGSTOP) }
        }
    }

    func resume(_ id: Game.ID) {
        guard paused.contains(id) else { return }
        withAnimation(.smooth(duration: 0.2)) { _ = paused.remove(id) }
        pauses[id]?.end()
        playLog.update(self)
        Task { await programs(of: id).forEach { kill($0.pid, SIGCONT) } }
    }

    func bringForward(_ id: Game.ID) {
        if let g = games.first(where: { $0.id == id }), g.isMacProgram { MacPrograms.running(g).last?.activate(); return }
        Task {
            let pids = Set(await programs(of: id).map(\.pid))
            NSWorkspace.shared.runningApplications.first { pids.contains($0.processIdentifier) && $0.activationPolicy == .regular }?.activate()
        }
    }

    /// Nothing may stay frozen without Medium: at its end, and after it was ended by force.
    nonisolated static func wakeFrozen() {
        for p in WindowsProcess.all() {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            if proc_pidinfo(p.pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_status == UInt32(SSTOP) { kill(p.pid, SIGCONT) }
        }
    }

    /// Steam says it can be played with others over the internet.
    func playsOnline(_ g: Game) -> Bool {
        guard let id = g.steamAppID else { return g.analysis?.antiCheat.isEmpty == false }
        return !Set((shop.items[id]?.facts ?? ownFacts[id])?.players ?? []).isDisjoint(with: [1, 9, 20, 27, 36, 38, 49])
    }

    func minutesPlaying(_ id: Game.ID) -> Int { startedAt[id].map { Int(Date.now.timeIntervalSince($0) / 60) } ?? 0 }
}
