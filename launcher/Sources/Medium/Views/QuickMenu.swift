import AppKit
import Carbon.HIToolbox
import GameController
import SwiftUI

/// A small menu over the running game: ⌥⌘G, or View and Menu held together on a controller.
@MainActor @Observable
final class QuickMenu {
    static let shared = QuickMenu()
    private(set) var isOpen = false
    @ObservationIgnored private var panel: NSPanel?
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
        if on { listen() } else {
            if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
            if !store.anyGameRunning { close(backToGame: false) }
        }
    }

    private func listen() {
        guard hotKey == nil else { return }
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { QuickMenu.shared.toggle() }
                return noErr
            }, 1, &kind, nil, &handler)
        }
        RegisterEventHotKey(UInt32(kVK_ANSI_G), UInt32(cmdKey | optionKey), EventHotKeyID(signature: 0x4D44_4D51, id: 1), GetApplicationEventTarget(), 0, &hotKey)
    }

    /// Both small buttons of a controller, held for a moment.
    func pad(both down: Bool) {
        holding?.cancel(); holding = nil
        guard down, hotKey != nil else { return }
        holding = Task { do { try await Task.sleep(for: .milliseconds(500)) } catch { return }; KeyInput.shared.used(); toggle() }
    }

    func toggle() { isOpen ? close() : open() }

    func open(_ preview: Game? = nil) {
        guard let store, !isOpen, let game = preview ?? store.games.first(where: { store.isRunning($0.id) }) else { return }
        isOpen = true
        let p = QuickPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 400), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false   // panels vanish by default when their app is not in front
        p.level = preview == nil ? .screenSaver : .normal   // the game's own full screen lies at 26
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.backgroundColor = .clear; p.isOpaque = false; p.hasShadow = true
        p.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: AccessibleRoot { QuickMenuView(id: game.id) }.environment(store).environment(self).font(.ui(.body)))
        host.sizingOptions = [.preferredContentSize]
        p.contentView = host
        let size = host.fittingSize, screen = (NSScreen.main ?? NSScreen.screens[0]).frame
        // In the middle, a little above it: clear of the camera and of the game's own bars at the bottom.
        p.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2 + screen.height * 0.04, width: size.width, height: size.height), display: true)
        panel = p
        _ = PageKeys.of(p)
        p.alphaValue = 0
        // Medium in front makes the game let go of the mouse and of its place above everything.
        if preview == nil { NSApp.activate(ignoringOtherApps: true) }
        if preview == nil { p.makeKeyAndOrderFront(nil) } else { p.orderBack(nil) }
        NSAnimationContext.runAnimationGroup { $0.duration = Accessible.lessMotion ? 0 : 0.18; p.animator().alphaValue = 1 }
    }

    /// `backToGame`: the game comes to the front again, and goes on if it was paused.
    func close(backToGame: Bool = true) {
        guard isOpen, let p = panel else { return }
        isOpen = false; panel = nil
        NSAnimationContext.runAnimationGroup { $0.duration = Accessible.lessMotion ? 0 : 0.14; p.animator().alphaValue = 0 } completionHandler: { MainActor.assumeIsolated { p.orderOut(nil) } }
        guard backToGame, let store else { return }
        for g in store.games where store.isRunning(g.id) { store.resume(g.id); store.bringForward(g.id) }
    }
}

/// Without a title bar a panel would not take the keys.
private final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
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
    @State private var ending = false
    @State private var limit = 0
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
                    Button(ending ? "Wirklich beenden?" : "Beenden", icon: "stop.fill") {
                        if ending { store.stop(id); menu.close(backToGame: false) } else { withAnimation(.smooth(duration: 0.2)) { ending = true } }
                    }
                    .buttonStyle(SoftButtonStyle())
                }
                if !paused, store.playsOnline(game) { Text("Online-Spiele trennen dich, wenn sie länger angehalten sind.").font(.ui(13)).foregroundStyle(QuietStyle()) }
                if RosettaRuntime.hasLiveLimit {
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
                let friends = store.shop.friends.filter { $0.presence != .offline }
                if !friends.isEmpty, !store.family.isOn {
                    row(L("Freunde online")) {
                        HStack(spacing: 14) {
                            ForEach(friends.prefix(5)) { f in
                                VStack(spacing: 5) { FriendPicture(friend: f, size: 40); Text(f.name).font(.ui(12)).lineLimit(1) }
                                    .frame(width: 66).help(f.note).accessibilityElement(children: .combine)
                            }
                        }
                    }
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
                await store.shop.refreshFriends(store)
            }
        }
    }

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
    private func programs(of id: Game.ID) async -> [WindowsProcess] {
        guard let g = games.first(where: { $0.id == id }), let b = bottle(g.bottleID) else { return [] }
        let dir = g.steamAppID.flatMap { steamInstalled[$0]?.installDir } ?? URL(filePath: g.exePath).deletingLastPathComponent()
        let others = otherPrograms(than: g)
        return await Task.detached { WindowsProcess.belonging(to: dir, exe: g.exeName, others: others, in: WindowsProcess.all(in: b)) }.value
    }

    /// Freezes the game's programs where they are: no work, no sound, no heat.
    func pause(_ id: Game.ID) {
        guard usesRosetta, isRunning(id), !paused.contains(id), games.first(where: { $0.id == id })?.isMacProgram != true else { return }
        withAnimation(.smooth(duration: 0.2)) { _ = paused.insert(id) }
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
