import AppKit

/// Steam goes when Medium goes: nothing of Windows stays behind in the background.
extension LibraryStore {
    /// Closes Steam in every bottle and what Wine still keeps awake. A running game or installer is left alone.
    /// `patience`: seconds Steam gets to close by itself; a client that hangs is ended after that.
    func closeSteam(patience: Int = 12) async {
        if closingSteam {   // somebody else is at it: whoever quits Medium waits for the end of that
            while closingSteam { try? await Task.sleep(for: .milliseconds(200)) }
            return
        }
        guard usesRosetta, launching.isEmpty else { return }
        closingSteam = true
        defer { closingSteam = false }
        await lookAtSteam()   // a game may have begun in Steam's own window a moment ago
        guard !anyGameRunning else { return }
        headStarted = nil; steamExpected = .distantPast; steamStarts = [:]; steamRequest = [:]
        // While Steam replaces its own files it answers late; ended in the middle it has to fetch them again.
        let all = bottles, patience = steamSettingUp ? patience * 3 : patience
        await Task.detached {
            await withTaskGroup(of: Void.self) { g in
                for b in all { g.addTask { await RosettaRuntime.endSteam(in: b, patience: patience) } }
            }
        }.value
        await lookAtSteam()
    }

    /// Something is being set up that must not be cut off.
    var isWorking: Bool { rosetta.isBusy || !busy.isEmpty || !fixing.isEmpty || steamSettingUp }

    /// Asks one bottle's Steam to go. A start that comes meanwhile waits for the end of it (`steamGone`): a client on its way
    /// out forgets what it is asked.
    @discardableResult
    func quitSteam(in b: Bottle) async -> Bool {
        if let t = steamLeaving[b.id] { return await t.value }
        let t = Task.detached { await RosettaRuntime.quitSteam(in: b) }
        steamLeaving[b.id] = t
        defer { steamLeaving[b.id] = nil }
        return await t.value
    }
    func steamGone(in id: Bottle.ID) async {
        _ = await steamLeaving[id]?.value
        while closingSteam, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
    }

    /// The window is closed and Medium only sits in the menu bar: Steam goes too, once no game and no download needs it.
    /// Steam's own window in use keeps it open.
    func windowClosed() {
        guard Preferences.closesSteam, usesRosetta, closedWatch == nil else { return }
        closedWatch = Task { [weak self] in
            defer { self?.closedWatch = nil }
            while true {
                do { try await Task.sleep(for: .seconds(6), tolerance: .seconds(2)) } catch { return }
                guard let self, FullScreen.shared.window?.isVisible != true, FullScreen.shared.window?.isMiniaturized != true, !NSApp.isHidden else { return }
                if anyGameRunning || !launching.isEmpty || isWorking { continue }
                let all = bottles
                guard await Task.detached(priority: .utility, operation: { all.contains { WindowsProcess.all(in: $0).contains(where: \.isSteam) } }).value else { return }
                guard steamDownloads.allSatisfy({ $0.stage == .paused }),
                      await Task.detached(priority: .utility, operation: { !all.contains { RosettaRuntime.showsWindow(in: $0) } }).value else { continue }
                await closeSteam()
                return
            }
        }
    }
}

extension WindowsProcess {
    /// Steam's client with its helpers, not the games it keeps below its folder.
    var isSteam: Bool {
        (path.contains("program files (x86)/steam/") || path.contains("common files/steam/")) && !path.contains("/steamapps/")
    }
}

extension RosettaRuntime {
    /// Asks Steam to close, ends what hangs, then lets the bottle's Windows go when nothing else uses it.
    nonisolated static func endSteam(in b: Bottle, patience: Int) async {
        guard wineInstalled else { return }
        let left = { WindowsProcess.all(in: b).filter(\.isSteam) }
        if !left().isEmpty {
            try? process([SteamLocal.steamExe(in: b).path, "-shutdown"], bottle: b, cwd: SteamLocal.steamRoot(in: b)).run()
            for _ in 0..<patience * 4 {
                try? await Task.sleep(for: .milliseconds(250))
                if left().isEmpty { break }
            }
            left().forEach { kill($0.pid, SIGKILL) }
        }
        _ = endWaiting(in: b)
    }
}

extension Preferences.Key { static let closesSteam = "closeSteamWithMedium" }
extension Preferences { static var closesSteam: Bool { UserDefaults.standard.object(forKey: Key.closesSteam) as? Bool ?? true } }

/// What happens when the user quits Medium.
@MainActor final class Leaving {
    static let shared = Leaving()
    private var isLeaving = false, isDone = false
    private var waiting: Task<Void, Never>?

    /// `silent`: macOS logs out or restarts, so there is no time and nobody to ask.
    func reply(_ store: LibraryStore, silent: Bool) -> NSApplication.TerminateReply {
        store.saveNow()
        if silent { Updater.shared.stayed() }   // logging out: an update must not open Medium again
        if isDone { return .terminateNow }
        if isLeaving { return silent ? .terminateLater : .terminateCancel }   // already on its way out
        waiting?.cancel(); waiting = nil
        let plays = store.anyGameRunning || !store.launching.isEmpty, works = store.isWorking
        if plays || works {
            guard !silent else { return .terminateNow }
            switch ask(playing: plays) {
            case .alertFirstButtonReturn: afterwards(store); return .terminateCancel
            case .alertSecondButtonReturn: return .terminateNow
            default: Updater.shared.stayed(); return .terminateCancel
            }
        }
        guard Preferences.closesSteam, store.usesRosetta,
              WindowsProcess.all().contains(where: { $0.isSteam || $0.isService }) else { return .terminateNow }
        isLeaving = true
        NSApp.windows.forEach { $0.orderOut(nil) }   // gone for the user at once
        // "Later" stops the main thread's tasks until the answer comes when a task of Medium asked to quit: only macOS
        // itself gets that answer, everyone else a "no" and then a second try.
        Task {
            await store.closeSteam(patience: silent ? 4 : 12)
            isDone = true
            if silent { NSApp.reply(toApplicationShouldTerminate: true) } else { NSApp.terminate(nil) }
        }
        return silent ? .terminateLater : .terminateCancel
    }

    private func ask(playing: Bool) -> NSApplication.ModalResponse {
        let a = NSAlert(), closes = Preferences.closesSteam
        a.messageText = playing ? L("Ein Spiel läuft noch") : L("Medium installiert gerade etwas")
        a.informativeText = !playing ? L("Danach beendet sich Medium selbst. Beendest du es jetzt, bleibt die Installation halb fertig.")
            : closes ? L("Nach dem Spiel schließt Medium Steam und beendet sich dann selbst. Beendest du Medium jetzt, laufen Spiel und Steam weiter.")
            : L("Beendest du Medium jetzt, läuft das Spiel weiter.")
        a.addButton(withTitle: playing ? L("Nach dem Spiel beenden") : L("Danach beenden"))
        a.addButton(withTitle: L("Jetzt beenden"))
        a.addButton(withTitle: L("Abbrechen")).keyEquivalent = "\u{1b}"
        NSApp.activate()
        return a.runModal()
    }

    /// Medium steps aside and quits when the game or the installation is over. Opening it again meanwhile calls that off.
    private func afterwards(_ store: LibraryStore) {
        waiting = Task {
            NSApp.hide(nil)
            repeat {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                if !NSApp.isHidden { waiting = nil; return }
            } while store.anyGameRunning || !store.launching.isEmpty || store.isWorking
            waiting = nil
            NSApp.terminate(nil)
        }
    }
}
