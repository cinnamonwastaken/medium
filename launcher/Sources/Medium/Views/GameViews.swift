import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Detail

struct GameDetailView: View {
    @Environment(LibraryStore.self) private var store
    var gameID: Game.ID

    var body: some View {
        if let game = store.games.first(where: { $0.id == gameID }) {
            GamePage(game: Binding(get: { store.games.first { $0.id == gameID } ?? game },
                                   set: { store.update($0) }))
                .id(gameID)
        }
    }
}

/// The game page: art, one white Play button, a few facts, how the last session ran.
/// Everything technical lives in the settings sheet.
private struct GamePage: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Binding var game: Game
    @State private var rec: Recommendation?
    @State private var details: SteamStoreDetails?
    @State private var achievements: AchievementProgress?
    @State private var confirmUninstall = false
    @Environment(\.isRehearsal) private var isRehearsal

    /// Steam's actions are for games that came from Steam only.
    private var steamID: Int? { game.steamAppID }

    private var folder: URL {
        if game.isMacProgram { return URL(filePath: game.exePath) }
        return steamID.flatMap { store.steamInstalled[$0]?.installDir } ?? URL(filePath: game.exePath).deletingLastPathComponent()
    }

    private var isRunning: Bool { store.isRunning(game.id) }
    /// A Steam game whose files are gone: installing comes before playing.
    private var needsInstall: Bool {
        steamID.map { store.steamInstalled[$0] == nil && store.download(for: $0) == nil } == true && !store.usesVM
    }

    private var playHelp: String {
        if game.isMacProgram { return L("Spiel starten (⌘R)") }
        if !store.canRunWindows { return L("Die Windows-Unterstützung fehlt noch. Du findest sie in den Einstellungen.") }
        if store.usesVM, !store.vm.isSetUp { return L("Richtet beim ersten Mal die Linux-VM ein und startet dann das Spiel (⌘R)") }
        return L("Spiel starten (⌘R)")
    }

    var body: some View {
        @Bindable var nav = nav
        ArtPage(art: game.art, title: game.name, facts: facts) {
            if let lock = store.lock(store.entry(game)), !isRunning {
                AskParentsButton(entry: store.entry(game), lock: lock)
            } else if needsInstall, let id = steamID {
                Button("Installieren", icon: "tray.and.arrow.down") { Task { await store.installSteamGame(id, in: game.bottleID) } }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                    .disabled(!store.canRunWindows)
            } else {
                PlayButton(entry: store.entry(game), help: playHelp)
            }
            BesidePlay(entry: store.entry(game))
            HStack(spacing: 10) {   // one group: they never part when the window is small
            ArtCircleButton(title: game.favorite ? L("Aus Favoriten entfernen") : L("Zu Favoriten hinzufügen"),
                            systemImage: game.favorite ? "star.fill" : "star") { game.favorite.toggle() }
            StageButton(entry: store.entry(game))
            CustomizeButton(entry: store.entry(game))
            if !store.family.isOn { ShareButton(entry: store.entry(game)) }
            if store.family.isOn {   // the age stands beside Play and needs the room
                ArtCircleButton(title: L("Spieleinstellungen (⌘I)"), systemImage: "slider.horizontal.3") { nav.showGameSettings = true }
            } else {
                Button("Einstellungen", icon: "slider.horizontal.3") { nav.showGameSettings = true }
                    .buttonStyle(SoftButtonStyle()).help(L("Spieleinstellungen (⌘I)"))
            }
            if let id = steamID, !store.family.isOn { SteamLinksMenu(appID: id) }
            MoreActionsMenu(appID: steamID, folder: folder,
                            log: store.logURL(game), game: game) { confirmUninstall = true }
            }
        } content: {
            status
            if let id = steamID { RefundLine(appID: id) }
            if game.art.isEmpty, !store.family.isOn { CoverOffer(entry: store.entry(game)) }
            if let d = store.download(for: steamID) { DownloadCard(download: d, named: false).frame(maxWidth: 640) }
            AboutGame(appID: steamID, game: game, text: details?.shortDescription, facts: infoItems)
            if let id = steamID {
                ComfortPart(appID: id)
                SeriesPart(appID: id)
                AddOnsPart(appID: id, dlc: details?.dlc)
            }
            if !game.isMacProgram { SmoothnessCard(game: game, sessions: store.sessions[game.id] ?? []) }
            if steamID == nil { SteamTwinPart(name: game.name, game: game) }
            if let media = details?.media { MediaGallery(media: media) }
            if let id = steamID {
                NewsPart(appID: id, lastPlayed: game.lastPlayed)
                if details?.hasWorkshop == true, !store.family.isOn { WorkshopPart(appID: id, name: game.name) }
                AchievementsPart(appID: id)
                FriendsPart(appID: id)
                AlikePart(appID: id)
            }
        }
        .sheet(isPresented: $nav.showGameSettings) {
            GameSettingsSheet(game: $game, rec: $rec)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let picture = urls.first(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }) else { return nav.take(dropped: urls) }
            store.setCover(picture, for: game.id)
            return true
        }
        .task(id: game.id) { await store.collectSessions() }
        .task(id: game.id) {   // someone who only passes by starts nothing
            guard !isRehearsal else { return }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            await store.headStart(game.id)
        }
        .uninstallConfirmation(game.name, isPresented: $confirmUninstall) {
            if let id = steamID {
                Task { await store.uninstallSteamGame(id) }
            }
        }
        .task(id: game.id) {
            if let id = steamID { achievements = await store.achievements(for: id) }
        }
        .task(id: game.id) {
            // Cheap verdict from what we already know; the full analysis only on request.
            if rec == nil, game.analysis != nil {
                rec = ProfileAdvisor.recommend(analysis: game.analysis, store: nil, appID: steamID, chip: SystemInfo.chip, rosetta: store.usesRosetta)
            }
            if let id = steamID { details = await store.details(for: id) }
        }
    }

    /// The line under the name.
    private var facts: String {
        var parts: [String] = []
        let m = max(steamID.flatMap(store.steamPlaytime) ?? 0, store.countedMinutes[store.entry(game).playKey] ?? 0)
        if let d = game.lastPlayed { parts.append(playedText(d)) }   // the order of the start page
        if m > 0 { parts.append(L("\(playtimeText(m)) Spielzeit")) }
        return parts.isEmpty ? L("Noch nicht gespielt") : parts.joined(separator: " · ")
    }

    private var infoItems: [InfoItem] {
        var items = [
            game.isMacProgram ? InfoItem(title: L("Läuft mit"), symbol: "bolt.horizontal", value: "macOS", tint: .cyan) : store.runsWith(GraphicsAPI.used(from: game.analysis?.graphics ?? [])),
        ]
        if let achievements { items.append(achievements.infoItem) }
        items += details?.facts ?? []
        // Only when it changes how the game runs.
        if PowerState.recent.saveEnergy, !game.isMacProgram { items.append(PowerState.recent.infoItem) }
        return items
    }

    @ViewBuilder private var status: some View {
        if needsInstall, store.canRunWindows {
            note(L("Dieses Spiel ist gerade nicht installiert."), "arrow.down.circle")
        } else if isRunning {
            note(store.usesVM ? L("Läuft gerade im Fenster „Medium“.") : L("Läuft gerade."), "play.circle")
        } else if store.launching.contains(game.id) {
            if store.usesVM { VMStatusView(showActions: false) }
            else if store.steamSettingUp {
                note(L("Steam lädt gerade seine eigenen Dateien. Das dauert beim ersten Mal ein paar Minuten."), "arrow.down.circle")
            } else if store.slowStarts.contains(game.id) {
                HStack(spacing: 14) {
                    note(L("Steam antwortet noch nicht. Oft wartet dort eine Frage, zum Beispiel zu Spielständen."), "hourglass")
                    if !store.family.isOn { Button("Steam zeigen") { Couch.shared.steamAsks = true; Task { await store.showSteam(for: game.id) } }.buttonStyle(SoftButtonStyle()) }
                }
            } else if steamID != nil {
                note(L("Steam startet das Spiel. Fragt Steam etwas, erscheint sein Fenster."), "hourglass")
            }
        } else if let d = store.diagnoses[game.id], d.fix != .installRuntime || !store.canRunWindows {
            // (A missing runtime that has been installed since is no problem any more.)
            DiagnosisCallout(gameID: game.id, diagnosis: d)
        } else if case .failed(let msg)? = game.lastResult {
            Callout(text: msg, symbol: "exclamationmark.triangle", tint: .orange)
        } else if let r = store.repairs[game.id] {
            HStack(spacing: 14) {
                note(r.text, "checkmark.circle")
                if r.before != nil { Button("Rückgängig") { store.undoRepair(game.id) }.buttonStyle(SoftButtonStyle()) }
            }
        } else if let n = store.cooled[game.id] {
            note(L("Der Mac wurde warm. Medium hat das Spiel zeitweise auf \(n) Bilder pro Sekunde gebremst."), "thermometer.high")
        } else if store.ranHot.contains(game.id) {
            Callout(text: L("Der Mac wurde beim Spielen sehr warm. Eine Bildraten-Grenze in den Einstellungen hilft."),
                    symbol: "thermometer.high", tint: .orange)
        } else if UpdateWatch.worse(store.sessions[game.id] ?? []) != nil, Preferences.Care.updates.isOn {
            note(L("Seit dem letzten Update läuft es unruhiger. Medium sucht neue Einstellungen."), "clock.arrow.circlepath")
        } else if game.isMacProgram {   // the rating below says it
        } else if !store.canRunWindows {
            note(L("Zum Spielen fehlt noch die Windows-Unterstützung. Du installierst sie in den Einstellungen unter „Windows“."), "info.circle")
        } else if store.usesVM, !store.vm.isSetUp {
            note(L("Beim ersten Start richtet Medium einmalig eine Linux-VM ein (rund 2 GB, etwa 10 Minuten). Danach startet das Spiel von selbst."), "info.circle")
        }
    }

    /// Plain news; colour is kept for problems.
    private func note(_ text: String, _ symbol: String) -> Callout { Callout(text: text, symbol: symbol, tint: .secondary) }
}

/// Per-game settings: the everyday ones first, the rare ones behind "Weitere Optionen".
/// Everything applies at once, so there is nothing to confirm.
private struct GameSettingsSheet: View {
    @Environment(LibraryStore.self) private var store
    @Binding var game: Game
    @Binding var rec: Recommendation?
    @State private var analyzing = false
    @State private var showReasons = false
    @State private var editingPad = false
    private var tuningText: String {
        switch game.tuning?.state {
        case .done?: L("Fertig: Diese Bildrate lief am gleichmäßigsten.")
        case .off?: L("Aus. Medium lässt deine Bildrate, wie sie ist.")
        default: L("Medium probiert beim Spielen verschiedene Bildraten und behält die gleichmäßigste.")
        }
    }
    /// What the name field shows; the game never ends up without a name.
    @State private var name = ""

    var body: some View {
        SheetFrame(game.name, subtitle: L("Spieleinstellungen"), width: 620, height: 600) {
            if !game.isMacProgram { SheetGroup(title: L("Leistung")) {
                SettingsRow(title: L("Bildrate begrenzen"), text: L("Weniger Bilder pro Sekunde halten den Mac kühler und leiser.")) {
                    ChoiceChips(selection: Binding { game.profile.fpsLimit } set: { game.profile.fpsLimit = $0; game.tuning = AutoTune(state: .off) },
                                choices: [(0, L("Aus"))] + Preferences.fpsChoices(saved: game.profile.fpsLimit).map { ($0, "\($0)") })
                }
                if store.usesRosetta, Preferences.tunesGames {
                    SettingsToggle(title: L("Selbst abstimmen"), text: tuningText,
                                   isOn: Binding { game.tuning?.state != .off } set: { game.tuning = AutoTune(state: $0 ? .searching : .off) })
                }
                SettingsRow(title: L("Beste Einstellungen wählen"), text: L("Medium liest die Spieldateien und stellt die passenden Optionen ein.")) {
                    if analyzing {
                        ProgressView().controlSize(.small).accessibilityLabel("Wird geprüft …")
                    } else {
                        Button("Prüfen") { analyze() }.buttonStyle(SoftButtonStyle())
                    }
                }
                if let rec { verdict(rec) }
            } }
            if store.usesRosetta, !game.isMacProgram {
                TrackpadGameSettings(gameID: game.id)
                SheetGroup(title: L("Controller")) {
                    ControllerList()
                    SettingsRow(title: L("Tastenbelegung"), text: game.padMap.isEmpty ? L("Jede Taste wirkt wie aufgedruckt.") : L("Angepasst")) {
                        Button("Anpassen …") { editingPad = true }.buttonStyle(SoftButtonStyle())
                    }
                }
            }
            SheetGroup(title: L("Spiel")) {
                SettingsRow(title: L("Name")) { PlainTextField(title: L("Name"), text: $name).frame(width: 280) }
                if !game.isMacProgram { bottleRow }
                SettingsRow(title: L("Programm"), text: game.exeName) {
                    Button("Im Finder zeigen") { Finder.show(URL(filePath: game.exePath)) }.buttonStyle(SoftButtonStyle())
                }
            }
            if !game.isMacProgram { MoreOptions { rare } }
        }
        .sheet(isPresented: $editingPad) { PadMapSheet(map: $game.padMap) }
        .onAppear { name = game.name }
        .onChange(of: name) {
            let new = name.trimmingCharacters(in: .whitespaces)
            if !new.isEmpty { game.name = new }
        }
        .onAppear { if Preferences.Care.screens.isOn { game.fit(screen: PlayCare.screen) } }
    }

    private func analyze() {
        Task {
            analyzing = true
            if let new = await store.applyRecommendation(to: game.id) { rec = new }
            analyzing = false
        }
    }

    @ViewBuilder private func verdict(_ rec: Recommendation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsRow(title: L("Kompatibilität"), text: rec.verdictTitle) {
                if !rec.reasons.isEmpty {
                    Button(showReasons ? "Weniger" : "Warum?") { withAnimation(.smooth(duration: 0.25)) { showReasons.toggle() } }
                        .buttonStyle(SoftButtonStyle())
                }
            }
            if showReasons {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rec.reasons, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                }
                .foregroundStyle(QuietStyle())
                .transition(.opacity)
            }
        }
    }

    /// The files of store games lie inside their bottle, so only the user's own programs can move.
    @ViewBuilder private var bottleRow: some View {
        let own = game.steamAppID == nil
        SettingsRow(title: L("Flasche"), text: own ? L("Die Windows-Umgebung, in der das Spiel läuft.") : L("Das Spiel ist in dieser Flasche installiert.")) {
            if own || store.bottle(game.bottleID) == nil {
                MenuChoice(title: L("Flasche"), selection: $game.bottleID, choices: store.bottles.map { ($0.id, $0.name) })
            } else {
                Text(store.bottle(game.bottleID)?.name ?? "").foregroundStyle(QuietStyle())
            }
        }
    }

    /// Only what the active backend reads: a switch without effect is worse than none.
    @ViewBuilder private var rare: some View {
        SettingsRow(title: L("Startargumente"), text: L("Zusätze, die das Spiel beim Start bekommt.")) {
            PlainTextField(title: L("Startargumente"), prompt: L("z. B. -dx11 -windowed"), text: $game.arguments).frame(width: 240)
        }
        switch store.backend {
        case .native: nativeSettings
        case .rosetta:
            graphics
            Text(game.steamAppID == nil
                 ? L("Bildrate und MetalFX gelten für Spiele mit Direct3D 10 und 11.")
                 : L("Bildrate und MetalFX gelten für Spiele mit Direct3D 10 und 11. MetalFX und die Leistungsanzeige gelten erst, wenn Steam für Windows neu startet."))
                .foregroundStyle(QuietStyle())
                .fixedSize(horizontal: false, vertical: true)
        case .vm:
            Text("In der Linux-VM gibt es noch keine weiteren Einstellungen.").foregroundStyle(QuietStyle())
        }
        SettingsRow(title: L("Einstellungen zurücksetzen"), text: L("Leistung und Bild wie bei einem neuen Spiel.")) {
            Button("Zurücksetzen") {
                var fresh = GameProfile()
                if let raw = UserDefaults.standard.string(forKey: Preferences.Key.defaultTSO), let tso = TSOMode(rawValue: raw) { fresh.tso = tso }
                Preferences.applyDefaults(to: &fresh)
                game.profile = fresh
            }
            .buttonStyle(SoftButtonStyle())
        }
    }

    @ViewBuilder private var graphics: some View {
        SettingsToggle(title: L("Bild mit MetalFX hochrechnen"), text: L("Das Spiel rechnet kleiner, Apples MetalFX macht das Bild wieder groß."),
                       isOn: $game.profile.metalFXUpscaling)
        SettingsToggle(title: L("Retina-Auflösung"), text: L("Schärfer, aber deutlich mehr Arbeit für den Mac. Am Akku kann sie pausieren."), isOn: $game.profile.retina)
        SettingsToggle(title: L("Im Takt des Bildschirms"), text: L("Hält Bilder gleichmäßig und den Mac kühler. Aus kann das Spiel schneller reagieren, ruckelt aber eher."),
                       isOn: Binding { game.profile.outOfStep != true } set: { game.profile.outOfStep = $0 ? nil : true })
        SettingsToggle(title: L("Metal-Leistungsanzeige"), text: L("Zeigt Bildrate und Speicher über dem Spiel."), isOn: $game.profile.metalHUD)
    }

    @ViewBuilder private var nativeSettings: some View {
        graphics
        SettingsRow(title: L("Direct3D 9–11")) { ChoiceChips(selection: $game.profile.d3d11, choices: D3D11Backend.allCases.map { ($0, $0.title) }) }
        SettingsRow(title: L("Vulkan-Treiber"), text: L("Direct3D 12 läuft auch darüber.")) {
            MenuChoice(title: L("Vulkan-Treiber"), selection: $game.profile.vulkanDriver, choices: VulkanDriver.allCases.map { ($0, $0.title) })
        }
        SettingsRow(title: L("x86-Speicherordnung"), text: game.profile.tso.help) {
            MenuChoice(title: L("x86-Speicherordnung"), selection: $game.profile.tso, choices: TSOMode.allCases.map { ($0, $0.title) })
        }
        SettingsToggle(title: L("Multiblock-JIT"), text: L("Übersetzt größere Code-Blöcke auf einmal. Selten instabil."), isOn: $game.profile.multiblock)
        SettingsToggle(title: L("Msync"), text: L("Spiele warten über Mach-Semaphoren statt über den Wine-Server."), isOn: $game.profile.msync)
        SettingsRow(title: L("Profildatei"), text: "\(game.exeName).toml") {
            Button("Im Finder zeigen") { Finder.show(Paths.profiles.appending(path: "\(game.exeName).toml")) }.buttonStyle(SoftButtonStyle())
        }
    }
}

/// Shows a file in the Finder, or the nearest folder that is still there.
@MainActor enum Finder {
    static func show(_ url: URL) {
        var u = url
        while !FileManager.default.fileExists(atPath: u.path), u.pathComponents.count > 1 { u.deleteLastPathComponent() }
        if u == url { NSWorkspace.shared.activateFileViewerSelecting([u]) } else { NSWorkspace.shared.open(u) }
    }
}

// MARK: - Sheets

/// Return first asks for the program, then adds the game.
struct AddGameSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    var onAdd: (Game.ID) -> Void

    @State private var exe: URL?
    @State private var name = ""
    @State private var bottleID: Bottle.ID?
    @State private var picking = false
    /// An installer runs, its work is done, or it went wrong.
    @State private var installing: Task<Void, Never>?
    @State private var programs: [URL] = []
    @State private var problem: String?
    /// The sheet went while the installer still runs: the game is added all the same.
    private final class Closed { var isClosed = false }
    @State private var closed = Closed()
    /// A program that installs a game, by its name.
    private var isInstaller: Bool { exe.map { $0.pathExtension.lowercased() != "app" && LibraryStore.isInstaller($0.lastPathComponent) || $0.pathExtension.lowercased() == "msi" } ?? false }

    /// Adding the same program twice only makes a second entry for the same game.
    private var known: Game? { exe.flatMap { e in store.games.first { $0.exePath == e.path } } }

    var body: some View {
        SheetFrame(L("Spiel hinzufügen"), subtitle: L("Wähle die .exe-Datei des Spiels, ein Installationsprogramm oder ein Mac-Programm, oder ziehe es hierher.")) {
            if let exe {
                SheetField(title: L("Programm")) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exe.lastPathComponent).lineLimit(1)
                            Text(exe.deletingLastPathComponent().path(percentEncoded: false)).font(.ui(12.5)).foregroundStyle(QuietStyle())
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                        Button("Ändern …") { picking = true }.buttonStyle(SoftButtonStyle()).disabled(installing != nil)
                    }
                }
                if installing != nil {
                    HStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text("Das Installationsprogramm läuft in seinem eigenen Fenster. Danach geht es hier weiter.").fixedSize(horizontal: false, vertical: true)
                    }
                } else if isInstaller {
                    Text(problem ?? L("Das sieht nach einem Installationsprogramm aus. Medium startet es und findet danach das Spiel.")).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                } else if let known {
                    Text("„\(known.name)“ ist schon in deiner Mediathek.").foregroundStyle(QuietStyle())
                } else {
                    if programs.count > 1 {
                        SettingsRow(title: L("Gefunden"), text: L("Mehrere Programme sind neu. Welches ist das Spiel?")) {
                            MenuChoice(title: L("Gefunden"), selection: Binding { exe } set: { self.exe = $0 }, choices: programs.prefix(12).map { ($0, $0.lastPathComponent) })
                        }
                    }
                    SheetField(title: L("Name")) { PlainTextField(title: L("Name"), prompt: L("Name des Spiels"), text: $name) }
                    if store.bottles.count > 1, exe.pathExtension.lowercased() != "app" {
                        SettingsRow(title: L("Flasche"), text: L("Die Windows-Umgebung, in der das Spiel läuft.")) {
                            MenuChoice(title: L("Flasche"), selection: $bottleID, choices: store.bottles.map { (Optional($0.id), $0.name) })
                        }
                    }
                }
            }
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(SoftButtonStyle())
            Button(exe == nil ? L("Programm auswählen …") : isInstaller ? L("Installation starten") : known == nil ? L("Hinzufügen") : L("Zum Spiel")) { next() }
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(exe != nil && bottleID == nil || installing != nil || isInstaller && !store.canRunWindows)
            if let exe, exe.pathExtension.lowercased() != "app", !isInstaller, programs.isEmpty, known == nil {
                Button("Es ist ein Installationsprogramm") { install() }.buttonStyle(SoftButtonStyle()).disabled(installing != nil || !store.canRunWindows)
            }
        }
        .onDisappear { closed.isClosed = true }
        .picksFile(isPresented: $picking, kinds: ["exe", "msi", "app"], title: L("Programm auswählen")) { choose($0) }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { ["exe", "msi", "app"].contains($0.pathExtension.lowercased()) }), installing == nil else { return false }
            choose(url)
            return true
        }
        .onAppear {
            bottleID = bottleID ?? store.bottles.first?.id
            if let url = nav.dropped { nav.dropped = nil; choose(url) }
        }
    }

    private func choose(_ url: URL) {
        // A second pick renames it too, unless the user typed something.
        let own = name.isEmpty || name == exe?.deletingPathExtension().lastPathComponent
        exe = url; programs = []; problem = nil
        if own { name = url.deletingPathExtension().lastPathComponent }
    }

    private func install() {
        guard let file = exe, let bottleID, installing == nil else { return }
        problem = nil
        installing = Task { [closed] in
            defer { installing = nil }
            do {
                let found = try await store.runInstaller(file, in: bottleID)
                guard let first = found.first else { problem = L("Es ist kein neues Programm dazugekommen. Wurde die Installation abgebrochen?"); return }
                if closed.isClosed {
                    let g = store.addGame(name: first.deletingLastPathComponent().lastPathComponent, exe: first, bottleID: bottleID)
                    await Notices.send("added-\(g.id)", L("\(g.name) ist fertig"), L("Du kannst sofort spielen."), to: .game(g.id))
                    return
                }
                let better = file.deletingPathExtension().lastPathComponent
                exe = first; programs = found
                if name.isEmpty || name == better { name = first.deletingLastPathComponent().lastPathComponent }
            } catch is CancellationError {
            } catch { problem = error.localizedDescription }
        }
    }

    private func next() {
        guard let exe else { picking = true; return }
        if isInstaller { install(); return }
        if let known {
            onAdd(known.id)
        } else if let bottleID {
            let typed = name.trimmingCharacters(in: .whitespaces)
            onAdd(store.addGame(name: typed.nonEmpty ?? exe.deletingPathExtension().lastPathComponent, exe: exe, bottleID: bottleID).id)
        } else { return }
        dismiss()
    }
}

struct NewBottleSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onCreate: (Bottle.ID) -> Void
    @State private var name = ""
    @State private var version: WindowsVersion = .win10

    private var finalName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        SheetFrame(L("Neue Flasche"), subtitle: L("Eine eigene Windows-Umgebung. Hilft, wenn sich zwei Spiele nicht vertragen.")) {
            SheetField(title: L("Name")) {
                PlainTextField(title: L("Name"), prompt: L("z. B. Steam"), text: $name, starts: true)
            }
            SheetField(title: L("Windows-Version")) {
                ChoiceChips(selection: $version, choices: WindowsVersion.allCases.map { ($0, $0.title) })
            }
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(SoftButtonStyle())
            Button("Erstellen") {
                onCreate(store.addBottle(name: finalName, version: version).id)
                dismiss()
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(finalName.isEmpty)
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
