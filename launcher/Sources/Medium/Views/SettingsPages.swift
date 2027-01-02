import AppKit
import GameController
import SwiftUI

// What stands in the settings. The column around it and its building blocks are in SettingsViews.swift.

struct PerformanceSettings: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage(Preferences.Key.fpsLimit) private var fpsLimit = 0
    @AppStorage(Preferences.Key.showHUD) private var showHUD = false
    @AppStorage(Preferences.Key.metalFX) private var metalFX = false
    @AppStorage(Preferences.Key.defaultTSO) private var defaultTSO: TSOMode = .relaxed
    @AppStorage(Preferences.Key.saveEnergy) private var saveEnergy = true
    @AppStorage(Preferences.Key.measure) private var measure = true
    @AppStorage(Preferences.Key.autoTune) private var autoTune = true
    @AppStorage(Preferences.Key.remindMinutes) private var remind = 0
    @AppStorage(Preferences.Key.warnBattery) private var warnBattery = false
    @AppStorage(Preferences.Key.sharpness) private var sharpness = Preferences.Sharpness.smooth
    @State private var noNotices = false
    @State private var confirmApply = false

    var body: some View {
        SettingsCard {
            SettingsChoice(title: L("Bildrate begrenzen"), text: L("Weniger Bilder pro Sekunde halten den Mac kühler und leiser."), selection: $fpsLimit,
                           choices: [(0, L("Aus"))] + Preferences.fpsChoices(saved: fpsLimit).map { ($0, "\($0)") })
            if store.usesRosetta {
                SettingsChoice(title: L("Bild abstimmen"), text: L("Was gewinnt, wenn nicht beides geht?"), selection: $sharpness,
                               choices: [(.off, L("Aus")), (.smooth, L("Flüssiger")), (.sharp, L("Schärfer"))])
                SettingsToggle(title: L("Spiele selbst abstimmen"), text: L("Medium probiert beim Spielen verschiedene Bildraten und behält die gleichmäßigste."),
                               isOn: Binding { autoTune && measure } set: { autoTune = $0; if $0 { measure = true } })
            }
            SettingsToggle(title: L("Am Akku sparsamer spielen"), isOn: $saveEnergy)
        }
        if store.usesRosetta { CareSettings() }
        SettingsCard(L("Erinnerungen")) {
            SettingsChoice(title: L("An Pausen erinnern"), state: remind > 0 ? blocked : nil, selection: $remind,
                           choices: [(0, L("Aus")), (60, L("1 Std.")), (120, L("2 Std.")), (180, L("3 Std."))])
            SettingsToggle(title: L("Vor leerem Akku warnen"), state: warnBattery ? blocked : nil, isOn: $warnBattery)
        }
        .onChange(of: remind) { if remind > 0 { askForNotices() } }
        .onChange(of: warnBattery) { if warnBattery { askForNotices() } }
        SettingsDevices()
        MoreOptions {
            SettingsToggle(title: L("Bild hochrechnen"), text: L("Das Spiel rechnet ein kleineres Bild, dein Mac macht es wieder groß."), isOn: $metalFX)
            SettingsToggle(title: L("Leistungsanzeige"), text: L("Zeigt Bildrate und Speicher über neuen Spielen."), isOn: $showHUD)
            if store.usesRosetta { SettingsToggle(title: L("Messen, wie flüssig Spiele laufen"), isOn: $measure) }
            if store.nativeReady {
                SettingsChoice(title: L("x86-Speicherordnung"), text: L("Für neue Spiele. „Vollständig“ ist am sichersten."), selection: $defaultTSO, choices: TSOMode.allCases.map { ($0, $0.title) })
            }
            SettingsLink(title: L("Auch für vorhandene Spiele"), text: L("Bildrate und Hochrechnen gelten sonst nur für neue Spiele."), value: L("Übernehmen …")) { confirmApply = true }
                .disabled(store.games.isEmpty)
                .confirmationDialog("Diese Werte für alle Spiele übernehmen?", isPresented: $confirmApply) {
                    Button("Übernehmen") { store.applyDefaultsToAllGames() }
                } message: {
                    Text("Bildrate, Hochrechnen und Leistungsanzeige werden in jedem Spiel ersetzt. Alles andere bleibt.")
                }
        }
    }

    private var blocked: String? { noNotices ? L("macOS erlaubt Medium keine Mitteilungen. Das änderst du in den Systemeinstellungen unter Mitteilungen.") : nil }
    private func askForNotices() { Task { noNotices = await !Shop.askToTell() } }
}

/// What Medium looks after by itself.
private struct CareSettings: View {
    @AppStorage(Preferences.Care.heat.rawValue) private var heat = true
    @AppStorage(Preferences.Care.way.rawValue) private var way = true
    @AppStorage(Preferences.Care.repair.rawValue) private var repair = true
    @AppStorage(Preferences.Care.screens.rawValue) private var screens = true
    @AppStorage(Preferences.Care.updates.rawValue) private var updates = true
    @AppStorage(Preferences.Care.controls.rawValue) private var controls = true
    @AppStorage(Preferences.Key.quickMenu) private var quickMenu = true
    @AppStorage(Preferences.Key.recap) private var recap = true
    @Environment(LibraryStore.self) private var store

    var body: some View {
        SettingsCard(L("Macht Medium von selbst")) {
            SettingsToggle(title: L("Bei Hitze bremsen"), text: L("Senkt die Bildrate, bevor der heiße Mac ruckelt."), isOn: $heat)
            SettingsToggle(title: L("Downloads beim Spielen anhalten"), isOn: $way)
            SettingsToggle(title: L("Abstürze beim Start beheben"), text: L("Ändert nur Einstellungen, löscht nichts und sagt dir Bescheid."), isOn: $repair)
            SettingsToggle(title: L("Einstellungen je Bildschirm merken"), isOn: $screens)
            SettingsToggle(title: L("Nach Updates neu abstimmen"), text: L("Wenn ein Spiel seitdem unruhiger läuft."), isOn: $updates)
            SettingsToggle(title: L("Fehlende Maus ausgleichen"), text: L("Wählt eine passende Trackpad-Belegung, wenn keine Maus da ist."), isOn: $controls)
            SettingsToggle(title: L("Schnellmenü im Spiel"), text: L("⌥⌘G, oder View und Menu am Controller kurz halten."), isOn: $quickMenu)
                // Without this the keys would stay taken until the game ends.
                .onChange(of: quickMenu) { QuickMenu.shared.update(store) }
            SettingsToggle(title: L("Nach dem Spielen zusammenfassen"), isOn: $recap)
        }
    }
}

/// What one plays with: pages of their own.
struct SettingsDevices: View {
    @Environment(Navigation.self) private var nav
    private let monitor = ControllerMonitor.shared
    @AppStorage(Preferences.Key.trackpad) private var trackpad = TrackpadMode.Preset.off

    var body: some View {
        SettingsCard(L("Steuerung")) {
            SettingsLink(title: L("Controller und Handy"), value: monitor.pads.isEmpty ? L("Nicht verbunden") : monitor.pads.map(\.name).joined(separator: ", ")) { nav.settingsPage = .controllers }
            if TrackpadHardware.isPresent { SettingsLink(title: "Trackpad", value: trackpad == .off ? L("Aus") : L("An")) { nav.settingsPage = .trackpad } }
        }
    }
}

/// Taste right here; numbers and Medium Mini one step further.
struct YouSettings: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav

    var body: some View {
        TasteQuestions()
        SettingsCard {
            SettingsLink(title: L("Statistik"), text: L("Wie viel du gespielt hast und was am meisten."), value: "") { nav.settingsPage = .stats }
            SettingsLink(title: "Medium Mini", text: L("Medium für Kinder, mit PIN und Spielzeiten."), value: store.family.isOn ? L("An") : L("Aus")) { nav.settingsPage = .junior }
        }
    }
}

/// One dot per colour; the first, in all colours, leaves it to the game.
private struct AccentDots: View {
    @Binding var selection: Accent

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Accent.allCases) { a in
                Button { Haptics.tick(); withAnimation(.smooth(duration: 0.2)) { selection = a } } label: {
                    Circle().fill(a.color.map(AnyShapeStyle.init) ?? AnyShapeStyle(AngularGradient(colors: Accent.allCases.compactMap(\.color) + [Accent.blue.fill], center: .center)))
                        .frame(width: 24, height: 24)
                        .overlay { Circle().fill(.white).frame(width: 9, height: 9).opacity(a == selection ? 1 : 0).scaleEffect(a == selection ? 1 : 0.3) }
                        .scaleEffect(a == selection ? 1.12 : 0.9)
                        .padding(4)
                        .contentShape(Circle())
                        .keyStop(look: .soft)
                }
                .buttonStyle(.plain)
                .help(a.title).accessibilityLabel(a.title)
                .accessibilityAddTraits(a == selection ? .isSelected : [])
            }
        }
        .padding(.trailing, -4)   // the last dot itself ends where the switches do
    }
}

/// How the shelf looks, and what Medium sounds and feels like.
struct LookSettings: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage(Preferences.Key.sounds) private var sounds = true
    @AppStorage(Preferences.Key.opening) private var opening = OpeningStyle.changing
    @AppStorage(Preferences.Key.haptics) private var haptics = true
    @AppStorage(Preferences.Key.backdropStyle) private var backdrop = BackdropStyle.picture
    @AppStorage(Preferences.Key.backdropMoves) private var moves = true
    @AppStorage(Preferences.Key.backdropLight) private var light = BackdropLight.normal
    @AppStorage(Preferences.Key.accent) private var accent = Accent.game
    @State private var arranges = false
    @State private var designs = false
    @State private var naming = false
    @State private var renaming: LookTheme?
    @State private var editing: LookTheme?
    @State private var dropping: LookTheme?
    @Environment(Navigation.self) private var nav
    @State private var picking = false
    @AppStorage(Preferences.Key.backdropOwn) private var picture = ""
    @State private var asks = false
    @State private var previews: [String: CGImage] = [:]

    private func shelf<T>(_ part: WritableKeyPath<Shelf, T>) -> Binding<T> {
        Binding { Designs.shared.shelf[keyPath: part] } set: { var s = Designs.shared.shelf; s[keyPath: part] = $0; Designs.shared.set(s) }
    }

    var body: some View {
        let all = Designs.shared
        SettingsCard {
            let themes = LookTheme.all + all.saved, now = themes.first(where: isOn)
            HStack(spacing: 14) {
                Text("Themes").font(.ui(15, .semibold))
                Spacer()
                if let now {
                    if all.saved.contains(now) { Button("Bearbeiten …") { editing = now }.buttonStyle(SoftButtonStyle(beside: true)) }
                    if !store.family.isOn { Button("Teilen …") { nav.sending = Parcel(kind: .look, title: now.title, design: now.design, shelf: now.shelf) }.buttonStyle(SoftButtonStyle(beside: true)) }
                    if all.saved.contains(now) {
                        ArtCircleMenu(title: L("Mehr"), systemImage: "ellipsis", items: [
                            ArtMenuItem(title: L("Umbenennen …")) { renaming = now },
                            ArtMenuItem(title: L("Look löschen …")) { dropping = now },
                        ])
                    }
                } else {
                    if let old = all.saved.first(where: { $0.title == all.base }) { Button("In „\(old.title)“ übernehmen") { Haptics.snap(); withAnimation(.smooth(duration: 0.25)) { all.change(old) } }.buttonStyle(SoftButtonStyle(beside: true)) }
                    Button("Diesen Look speichern …") { naming = true }.buttonStyle(SoftButtonStyle(beside: true))
                }
            }
            .frame(height: SettingsStyle.height)
            .isSetting("Themes")
            // One full row, or two that are as even as can be.
            let across = themes.count < 8 ? max(themes.count, 6) : min((themes.count + 1) / 2, 7)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2, alignment: .top), count: across), spacing: 6) { ForEach(themes) { theme($0) } }.padding(.horizontal, -SettingsStyle.inset).padding(.bottom, 2)
        }
        .task(id: all.saved.map(\.id)) { await draw() }
        SettingsCard(L("Regal")) {
            SettingsLink(title: L("Hüllen und Discs"), text: L("Eine einzelne Hülle gestaltest du auf der Seite des Spiels unter „Gestalten“."), value: L("Gestalten …")) { designs = true }
            SettingsChoice(title: L("Abstand"), selection: shelf(\.spacing), choices: Shelf.Spacing.allCases.map { ($0, $0.title) })
            SettingsChoice(title: L("Neigung"), selection: shelf(\.lean), choices: Shelf.Lean.allCases.map { ($0, $0.title) })
            SettingsChoice(title: L("Spiegelung"), selection: shelf(\.floor), choices: Shelf.Floor.allCases.map { ($0, $0.title) })
            SettingsToggle(title: L("Disc schaut heraus"), isOn: shelf(\.showsDisc))
            if all.shelf.showsDisc { SettingsChoice(title: L("Disc dreht sich"), selection: shelf(\.spin), choices: Shelf.Spin.allCases.map { ($0, $0.title) }) }
            if !all.own.isEmpty || !all.stickers.isEmpty {
                SettingsLink(title: L("Eigene Hüllen: \(Set(all.own.keys).union(all.stickers.keys).count)"), value: L("Alle zurücksetzen …")) { asks = true }
            }
            if !store.family.isOn {
                SettingsLink(title: L("Von einem Freund"), text: L("Looks, Hüllen, Spiele und Sammlungen kommen als verpackte Disc."), value: L("Öffnen …")) { nav.receiving = true }
            }
        }
        SettingsCard(L("Bildschirm")) {
            SettingsRow(title: L("Farbe")) { AccentDots(selection: $accent) }
            SettingsChoice(title: L("Hintergrund"), selection: background, choices: BackdropStyle.allCases.map { ($0, $0.title) })
            if backdrop == .own { SettingsLink(title: L("Eigenes Bild"), value: L("Anderes Bild …")) { picking = true } }
            if backdrop != .black {
                SettingsChoice(title: L("Helligkeit"), selection: $light, choices: BackdropLight.allCases.map { ($0, $0.title) })
                if backdrop != .own { SettingsToggle(title: L("Hintergrund bewegt sich"), isOn: $moves) }
            }
            SettingsLink(title: L("Startseite"), text: L("Welche Reihen dort stehen und in welcher Folge."), value: L("Anordnen …")) { arranges = true }
        }
        SettingsCard(L("Start und Gefühl")) {
            SettingsChoice(title: L("Beim Öffnen"), selection: $opening, choices: OpeningStyle.allCases.map { ($0, $0.title) })
            SettingsToggle(title: L("Ton beim Öffnen"), isOn: $sounds)
            if TrackpadHardware.isPresent { SettingsToggle(title: L("Tippen im Trackpad spüren"), isOn: $haptics) }
        }
        AccessibilitySettings()
        .sheet(isPresented: $arranges) { HomeOrderSheet() }
        .sheet(isPresented: $naming) { ThemeNameSheet() }
        .sheet(item: $renaming) { ThemeNameSheet(old: $0) }
        .sheet(item: $editing) { DesignSheet(look: $0) }
        .confirmationDialog("Look „\(dropping?.title ?? "")“ löschen?", isPresented: Binding { dropping != nil } set: { if !$0 { dropping = nil } }, presenting: dropping) { t in
            Button("Löschen", role: .destructive) { all.drop(t) }
        } message: { _ in Text("Dein Regal bleibt, wie es gerade aussieht.") }
        .picksFile(isPresented: $picking, kinds: ["jpg", "jpeg", "png", "heic", "webp", "tiff"], title: L("Eigenes Bild")) { url in
            Task {
                do {
                    let new = try await Task.detached(priority: .userInitiated) { try CoverStore.add(url) }.value, old = picture
                    picture = new; backdrop = .own; CoverStore.remove(old)
                } catch { store.lastError = L("Das Bild konnte nicht gelesen werden.") }
            }
        }
        .sheet(isPresented: $designs) { DesignSheet(game: nil) }
        .confirmationDialog("Alle eigenen Hüllen zurücksetzen?", isPresented: $asks) { Button("Zurücksetzen", role: .destructive) { all.forgetOwn() } } message: { Text("Alle Spiele sehen dann wieder gleich aus.") }
    }

    /// Without a picture of one's own that choice first asks for it.
    private var background: Binding<BackdropStyle> { Binding { backdrop } set: { if $0 == .own, picture.isEmpty { picking = true } else { backdrop = $0 } } }
    private func isOn(_ t: LookTheme) -> Bool { t.design == Designs.shared.common && t.shelf == Designs.shared.shelf && t.stickers == Designs.shared.commonStickers }

    private func theme(_ t: LookTheme) -> some View {
        let on = isOn(t), h: CGFloat = 124
        return Button {
            Haptics.snap()
            withAnimation(.smooth(duration: 0.25)) { Designs.shared.use(t) }
        } label: {
            VStack(spacing: 10) {
                CaseFace(image: previews[t.id], height: h, reflects: false)
                    .opacity(on ? 1 : 0.55).scaleEffect(on ? 1.06 : 0.96)
                Text(t.title).font(.ui(13, on ? .bold : .medium)).foregroundStyle(.white.opacity(on ? 1 : 0.6)).lineLimit(1).minimumScaleFactor(0.65)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .keyStop(corner: SettingsStyle.row, look: .soft)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// On the games played last, so the choice shows what will stand on the shelf.
    private func draw() async {
        let games = Array(store.homeGames.prefix(LookTheme.all.count))
        for (n, t) in (LookTheme.all + Designs.shared.saved).enumerated() where previews[t.id] == nil {
            let e = games.isEmpty ? nil : games[n % games.count]
            var art: DecodedImage?
            if let e {
                let found = await SteamArt.assets(e.art)
                art = await ArtworkCache.shared.first(of: found.portrait, .poster)?.image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(DecodedImage.init)
            }
            let picture = art, name = e?.name ?? "Medium"
            previews[t.id] = await Task.detached(priority: .userInitiated) { CoverPictures.draw(picture, wide: false, name: name, height: 190, design: t.design) }.value?.cg
        }
    }
}

private struct ThemeNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    var old: LookTheme?
    @State private var name = ""
    private var good: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24)) }

    var body: some View {
        SheetFrame(old == nil ? L("Look speichern") : L("Look umbenennen"), subtitle: L("Hüllen, Discs und wie sie stehen."), width: 420) {
            PlainTextField(title: L("Name"), prompt: L("Mein Look"), text: $name, starts: true)
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(SoftButtonStyle())
            Button("Speichern") {
                let n = good.isEmpty ? old?.title ?? L("Mein Look") : good
                if let old { Designs.shared.change(old, to: n) } else { Designs.shared.save(as: n) }
                dismiss()
            }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
        }
        .onAppear { if let old { name = old.title } }
    }
}

/// Everything Windows games need, on one page.
struct WindowsSettings: View {
    var body: some View {
        RuntimeSettings()
        BottleSettings()
        CheckSettings()
    }
}

struct ControllerSettings: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    private let monitor = ControllerMonitor.shared
    @AppStorage(Preferences.Key.couch) private var couch = true
    @AppStorage(Preferences.Key.warnPad) private var warnPad = false
    @State private var noNotices = false

    var body: some View {
        SettingsCard {
            ForEach(monitor.pads) { pad in
                SettingsRow(title: pad.name, text: pad.charging ? L("Verbunden, lädt gerade") : L("Verbunden")) {
                    if let b = pad.battery {
                        let low = b < 0.15 && !pad.charging
                        HStack(spacing: 6) {
                            if low { Icon("exclamationmark.triangle.fill").foregroundStyle(.white).accessibilityHidden(true) }
                            SettingsValue(low ? L("Akku fast leer, \(b.formatted(.percent.precision(.fractionLength(0))))")
                                              : L("Akku \(b.formatted(.percent.precision(.fractionLength(0))))"))
                        }
                    }
                }
            }
            SettingsLink(title: L("Controller verbinden"), text: L("Per Kabel oder Bluetooth."), value: L("Bluetooth öffnen")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(url) }
            }
            if let first = monitor.pads.first {
                SettingsLink(title: L("Sticks neu einmessen"), text: L("Hilft, wenn sich etwas von allein bewegt."), value: L("Einmessen")) { withAnimation(.smooth(duration: 0.4)) { Couch.shared.welcome = CouchPad(first) } }
            }
            if #available(macOS 27, *), !monitor.pads.isEmpty {
                SettingsLink(title: L("Home-Taste"), text: L("In Medium gehört sie Medium. Öffnet sie im Spiel Apple Games, stellst du das bei macOS um."), value: L("In macOS ändern")) {
                    try? GCControllerHomeButtonSettingsManager().openControllerHomeButtonSettings(for: .customizeSystemAction)
                }
            }
            if store.usesRosetta {
                SettingsLink(title: L("Tasten belegen"), text: L("Das geht für jedes Spiel einzeln, in seinen Einstellungen."), value: L("Spiele zeigen")) { nav.go(.allGames) }
            }
        }
        SettingsCard {
            SettingsToggle(title: L("Couch-Modus startet von selbst"), text: L("Sobald du einen Controller verbindest: Big Picture, auf dem Fernseher auch mit dessen Ton."), isOn: $couch)
            SettingsToggle(title: L("Vor leerem Controller warnen"), text: L("Einmal, wenn sein Akku im Spiel fast leer ist."),
                           state: noNotices && warnPad ? L("macOS erlaubt Medium keine Mitteilungen. Das änderst du in den Systemeinstellungen unter Mitteilungen.") : nil, isOn: $warnPad)
                .onChange(of: warnPad) { if warnPad { Task { noNotices = await !Shop.askToTell() } } }
        }
        SettingsCard(L("Handy")) { PhoneSettings() }
            // The battery level has no notification; read it again when the page shows.
            .onAppear { monitor.refresh() }
    }
}

struct SteamSettings: View {
    @Environment(LibraryStore.self) private var store
    @State private var head = Preferences.steamHead
    @AppStorage(Preferences.Key.closesSteam) private var closesSteam = true
    @AppStorage("steamAccount") private var account = ""
    @State private var signedIn = SteamAuth.isSignedIn
    @State private var hasKey = Keychain.exists()
    @State private var key = ""
    @State private var steamID = UserDefaults.standard.string(forKey: "steamID") ?? ""
    @State private var detectedID: String?
    @State private var showSignIn = false
    @State private var confirmSignOut = false
    @State private var confirmDeleteKey = false

    var body: some View {
        SettingsCard {
            accountRow
            if signedIn, !store.steamSignInExpired { SettingsRow(title: L("Steam-Familie"), text: familyText) { EmptyView() } }
            // An expired sign-in already says so in the row above.
            if signedIn || hasKey, !store.steamSignInExpired, let error = store.steamError { SettingsProblem(text: error).inRow() }
        }
        .onChange(of: head) { UserDefaults.standard.set(head.rawValue, forKey: Preferences.Key.steamHead); Task { await store.prestartSteam() } }
        .sheet(isPresented: $showSignIn, onDismiss: accountChanged) { SteamSignInSheet() }
        .task { detectedID = await Task.detached { SteamLocal.detectSteamID() }.value }
        if store.usesRosetta {
            SettingsCard(L("Steam für Windows")) {
                SettingsChoice(title: L("Steam im Voraus starten"),
                               text: L("Dann startet ein Spiel in etwa einer Sekunde. Du bist dabei auf Steam online. Pausiert, solange Medium Energie spart."),
                               selection: $head, choices: [(.never, L("Nie")), (.page, L("Auf der Spielseite")), (.always, L("Mit Medium"))])
                SettingsToggle(title: L("Steam mit Medium schließen"), text: L("Steam für Windows bleibt dann nicht im Hintergrund offen. Läuft noch ein Spiel, fragt Medium vorher."), isOn: $closesSteam)
                if store.steamOpen || store.closingSteam {
                    SettingsRow(title: L("Steam für Windows ist offen"), text: store.steamRunning.isEmpty ? nil : L("Beende zuerst das Spiel.")) {
                        Button(store.closingSteam ? L("Schließt …") : L("Steam schließen")) { Task { await store.closeSteam() } }
                            .buttonStyle(SoftButtonStyle()).disabled(store.closingSteam || !store.steamRunning.isEmpty || !store.launching.isEmpty)
                    }
                }
            }
        }
        MoreOptions {
            SettingsLink(title: L("Mit Schlüssel anmelden"), text: L("Nur nötig, wenn der QR-Code nicht geht. Steam gibt dir den Schlüssel im Browser."), value: L("Schlüssel holen")) {
                if let url = URL(string: "https://steamcommunity.com/dev/apikey") { NSWorkspace.shared.open(url) }
            }
            SettingsRow(title: L("Schlüssel")) {
                // The saved key itself is never read back into the field.
                SecureField("Schlüssel", text: $key, prompt: Text(hasKey ? L("Gespeichert") : L("32 Zeichen"))).settingsField()
            }
            SettingsRow(title: "Steam-ID", text: L("Die lange Nummer deines Kontos.")) {
                TextField("Steam-ID", text: $steamID, prompt: Text(detectedID ?? L("7656119…"))).settingsField()
            }
            HStack(spacing: 10) {
                Button("Sichern", action: saveKey).buttonStyle(SoftButtonStyle())
                    .disabled(trimmed(key).isEmpty && trimmed(steamID) == (UserDefaults.standard.string(forKey: "steamID") ?? ""))
                if hasKey {
                    Button("Schlüssel löschen …", role: .destructive) { confirmDeleteKey = true }.buttonStyle(SoftButtonStyle())
                        .confirmationDialog("Den gespeicherten Schlüssel löschen?", isPresented: $confirmDeleteKey) {
                            Button("Schlüssel löschen", role: .destructive) { Keychain.write(""); hasKey = false }
                        }
                }
            }
            .frame(maxWidth: .infinity, minHeight: SettingsStyle.height, alignment: .trailing)
        }
    }

    @ViewBuilder private var accountRow: some View {
        if signedIn, store.steamSignInExpired {
            SettingsRow(title: L("Deine Anmeldung ist abgelaufen"), text: L("Melde dich noch einmal an, dann ist deine Spieleliste wieder aktuell.")) {
                HStack(spacing: 10) {
                    signOutButton
                    Button("Neu anmelden …") { showSignIn = true }.buttonStyle(SoftButtonStyle(beside: true))
                }
            }
        } else if signedIn {
            SettingsRow(title: account.nonEmpty ?? L("Angemeldet"), text: games) { signOutButton }
        } else {
            SettingsRow(title: hasKey ? L("Mit Schlüssel verbunden") : L("Nicht angemeldet"),
                        text: hasKey ? games : L("Melde dich mit der Steam-App auf deinem Handy an, dann siehst du hier alle deine Spiele.")) {
                Button("Anmelden …") { showSignIn = true }.buttonStyle(SoftButtonStyle())
            }
        }
    }

    private var familyText: String {
        switch store.steamFamily.count {
        case 1: L("1 Spiel geliehen")
        case 2...: L("\(store.steamFamily.count) Spiele geliehen")
        default: switch store.familyState {
            case .asking: L("Medium fragt Steam noch.")
            case .silent: L("Steam hat nicht geantwortet. Lade die Spieleliste neu, dann fragt Medium noch einmal.")
            case .none: L("Dieses Konto ist in keiner Steam-Familie.")
            case .member: L("Deine Familie verleiht gerade keine Spiele.")
            }
        }
    }
    private var games: String { store.steamOwned.count == 1 ? L("1 Spiel") : L("\(store.steamOwned.count) Spiele") }

    private var signOutButton: some View {
        Button("Abmelden …") { confirmSignOut = true }.buttonStyle(SoftButtonStyle())
            .confirmationDialog("Von Steam abmelden?", isPresented: $confirmSignOut) {
                Button("Abmelden", role: .destructive) { store.signOutOfSteam(); accountChanged() }
            } message: {
                Text(hasKey ? L("Deine Spieleliste und der gespeicherte Schlüssel verschwinden aus Medium. Installierte Spiele bleiben.")
                    : L("Deine Spieleliste verschwindet aus Medium. Installierte Spiele bleiben."))
            }
    }

    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Signing in and out changes the saved ID too: an old one in the field would be written back.
    private func accountChanged() {
        signedIn = SteamAuth.isSignedIn; hasKey = Keychain.exists()
        steamID = UserDefaults.standard.string(forKey: "steamID") ?? ""
    }

    private func saveKey() {
        if let new = trimmed(key).nonEmpty { Keychain.write(new); hasKey = true }
        key = ""
        steamID = trimmed(steamID)
        store.steamID = steamID
        Task { await store.refreshSteam() }
    }
}

struct BottleSettings: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var toRemove: Bottle?
    @State private var withSteam: Set<Bottle.ID> = []

    var body: some View {
        SettingsCard(L("Flaschen")) {
            ForEach(store.bottles) { b in
                let games = store.games.count { $0.bottleID == b.id }
                SettingsRow(title: b.name, text: [b.windowsVersion.title, games == 1 ? L("1 Spiel") : L("\(games) Spiele"),
                                                  withSteam.contains(b.id) ? L("mit Steam") : nil].compactMap { $0 }.joined(separator: " · ")) {
                    SettingsMenu(title: L("Mehr zu „\(b.name)“")) {
                        if games > 0 { Button("Spiele zeigen") { nav.showGames(of: b.id) } }
                        Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([b.prefixURL]) }
                        if store.bottles.count > 1, games == 0 {
                            Button("Flasche entfernen …", role: .destructive) { toRemove = b }
                        } else if store.bottles.count > 1 {
                            // Say why it can't go instead of only greying it out.
                            Section("Nimm erst die Spiele heraus") { Button("Flasche entfernen …") {}.disabled(true) }
                        }
                    }
                }
            }
            SettingsLink(title: L("Neue Flasche"), text: L("Ein eigenes kleines Windows für Spiele, die sich nicht vertragen."), value: L("Anlegen …")) { nav.showNewBottle = true }
        }
        .task(id: store.bottles) {
            let bottles = store.bottles
            withSteam = await Task.detached { Set(bottles.filter { SteamLocal.hasSteam($0) }.map(\.id)) }.value
        }
        .confirmationDialog("Flasche „\(toRemove?.name ?? "")“ entfernen?",
                            isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } }), presenting: toRemove) { b in
            Button("In den Papierkorb legen", role: .destructive) { store.removeBottle(b.id) }
        } message: { b in
            let steam = store.steamInstalled.values.filter { $0.bottleID == b.id }.map(\.name).sorted()
            Text(steam.isEmpty
                 ? L("Alles, was darin installiert ist, kommt mit in den Papierkorb.")
                 : L("Diese Steam-Spiele kommen mit in den Papierkorb: \(steam.formatted())."))
        }
    }
}

struct RuntimeSettings: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        let r = store.rosetta
        let fromFile = store.nativeReady || store.runtimeSourceConfigured
        if store.nativeReady {
            SettingsCard { RuntimePackageStatus().inRow() }
        } else {
            RosettaCard()
        }
        if fromFile || r.isInstalled || store.offersVM {
            MoreOptions {
                if r.isInstalled {
                    SettingsRow(title: L("Installierte Version"), text: r.wineVersion ?? L("Unbekannt")) {
                        Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([RosettaRuntime.root]) }.buttonStyle(SoftButtonStyle())
                    }
                }
                if store.offersVM, !store.nativeReady { VMSettingsRows() }
                if store.nativeReady {
                    ForEach(store.runtime) { c in
                        SettingsRow(title: c.title, text: c.role) { StatusBadge(status: c.status, needed: store.missingRuntime.contains(c) || c.status == .installed) }
                    }
                }
                if fromFile {
                    SettingsRow(title: L("Eigene Laufzeit"), text: L("Für Pakete, die du selbst gebaut hast.")) {
                        InstallRuntimeFromFileButton().labelStyle(.titleOnly).buttonStyle(SoftButtonStyle())
                    }
                }
            }
        }
    }
}

/// Wine and DXMT: installed, missing, loading or outdated, with the one button that fits.
struct RosettaCard: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        let r = store.rosetta
        SettingsCard {
            VStack(alignment: .leading, spacing: 12) {
                SettingsRow(title: title, text: text) {
                    if r.isBusy {
                        Button("Abbrechen") { r.cancel() }.buttonStyle(SoftButtonStyle())
                    } else if !r.isReady || r.needsUpdate {
                        RosettaInstallButton().buttonStyle(SoftButtonStyle())
                    }
                }
                if r.isBusy { ProgressBar(fraction: r.progress).padding(.bottom, 12) }
            }
            if case .failed(let msg) = r.phase { SettingsProblem(text: msg).inRow() }
        }
    }

    private var title: String {
        let r = store.rosetta
        if case .installing(let step) = r.phase { return step }
        return !r.isReady ? L("Noch nicht installiert") : r.needsUpdate ? L("Aktualisierung verfügbar") : L("Bereit für Windows-Spiele")
    }

    private var text: String {
        let r = store.rosetta
        if r.isBusy { return r.progress.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? L("Das dauert einen Moment.") }
        if r.isReady, !r.needsUpdate { return L("Alles ist installiert und aktuell.") }
        // Wine is there, only Apple's part is missing: nothing large to load.
        if r.isInstalled, !r.needsUpdate { return L("Es fehlt nur noch Rosetta 2 von Apple.") }
        let megabytes = (RosettaRuntime.winePackage.size + RosettaRuntime.dxmtPackage.size) / 1_000_000
        return L("Windows-Spiele brauchen Wine und DXMT. Medium lädt beides, zusammen etwa \(megabytes) MB.")
    }
}

/// The Linux VM, offered only where its programs are installed.
private struct VMSettingsRows: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        @Bindable var rosetta = store.rosetta
        let vm = store.vm
        SettingsChoice(title: L("Spiele laufen mit"), text: L("Rosetta passt für die meisten Spiele. Die Linux-VM kommt ohne aus, war im Test aber zu langsam für aufwendige Spiele."),
                       selection: $rosetta.preferred, choices: [(true, "Rosetta"), (false, L("Linux-VM"))]).disabled(!rosetta.isReady)
        VStack(alignment: .leading, spacing: 12) {
            SettingsRow(title: L("Linux-VM"), text: text) {
                switch vm.phase {
                case .settingUp: Button("Abbrechen") { vm.cancelSetUp() }.buttonStyle(SoftButtonStyle())
                case .running: Button("Linux beenden") { vm.stop() }.buttonStyle(SoftButtonStyle())
                case .notSetUp: Button("Jetzt einrichten") { vm.setUp() }.buttonStyle(SoftButtonStyle()).disabled(!vm.missingTools.isEmpty)
                case .failed:
                    Button("Erneut versuchen") {
                        if vm.isSetUp { Task { try? await vm.ensureRunning() } } else { vm.setUp() }
                    }
                    .buttonStyle(SoftButtonStyle())
                case .starting, .stopping: ProgressView().controlSize(.small)
                case .stopped: EmptyView()
                }
            }
            if case .settingUp(_, let fraction) = vm.phase { ProgressBar(fraction: fraction) }
            if case .failed(let msg) = vm.phase { SettingsProblem(text: msg).padding(.bottom, 12) }
        }
    }

    private var text: String {
        switch store.vm.phase {
        case .settingUp(let step, _): step
        case .starting: L("Linux startet …")
        case .stopping: L("Linux wird beendet …")
        case .running: L("Läuft gerade.")
        case .stopped: L("Eingerichtet. Startet von selbst mit dem ersten Spiel.")
        case .failed: L("Das hat nicht geklappt.")
        case .notSetUp:
            store.vm.missingTools.isEmpty ? L("Noch nicht eingerichtet. Lädt einmalig rund 2 GB.")
                : L("Für die Linux-VM fehlt noch: \(store.vm.missingTools.joined(separator: ", ")).")
        }
    }
}

// MARK: - Storage

/// What Medium keeps on disk, and the parts that can go.
struct StorageSettings: View {
    @Environment(LibraryStore.self) private var store
    @MotionAllowed private var motion
    @State private var recount: Task<Void, Never>?
    private let sizes = FolderSizes.shared
    private static let caches = Paths.artCache.deletingLastPathComponent()

    private var parts: [FolderSizes.Folder] {
        var list = store.bottles.map { FolderSizes.Folder(title: L("Flasche „\($0.name)“"), url: $0.prefixURL) }
        list.append(.init(title: L("Windows-Unterstützung"), url: RosettaRuntime.root))
        list.append(.init(title: L("Linux-VM"), url: store.vm.layout.dir))
        list.append(.init(title: L("Spielbilder"), url: Self.caches, without: [Paths.shaderCache]))
        list.append(.init(title: L("Vorbereitete Spielgrafik"), url: Paths.gameShaders, also: [Paths.shaderCache]))
        list.append(.init(title: L("Protokolle"), url: Paths.logs))
        list.append(.init(title: L("Sonstiges"), url: Paths.support, without: list.map(\.url)))
        return list
    }

    var body: some View {
        // Empty folders only make the list longer. One that is still being counted stays.
        let all = parts, shown = all.filter { sizes.bytes[$0.url] != 0 }
        let total = all.reduce(Int64(0)) { $0 + (sizes.bytes[$1.url] ?? 0) }
        let counting = all.contains { sizes.bytes[$0.url] == nil }
        SettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                SettingsRow(title: counting ? L("Wird gezählt …") : L("Medium belegt \(Self.format(total))"),
                            text: sizes.free.map { L("\(Self.format($0)) sind auf deinem Mac noch frei.") }) {}
                bar(shown, total: total).padding(.bottom, 12)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, p in
                SettingsRow(title: p.title) {
                    HStack(spacing: 10) {
                        if let n = sizes.bytes[p.url] {
                            Circle().fill(.white.opacity(Self.strength(i))).frame(width: 7, height: 7).accessibilityHidden(true)
                            SettingsValue(Self.format(n))
                        } else { ProgressView().controlSize(.mini) }
                        SettingsMenu(title: L("Mehr zu „\(p.title)“")) {
                            if p.url == Self.caches { Button("Bilder löschen") { clearPictures(p) } }
                            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([p.url]) }
                        }
                    }
                }
                .help(note(p) ?? "").onPointer { if let n = note(p) { if $0 { SettingsHint.shared.show(n) } else { SettingsHint.shared.leave(n) } } }
            }
        }
        .animation(motion ? .smooth : nil, value: total)
        .task(id: all) { await sizes.count(all) }
        .onChange(of: store.steamInstalled.count) { recount?.cancel(); recount = Task { await sizes.count(parts, again: true) } }
        .onDisappear { recount?.cancel() }
        DustyGames(sizes: sizes)
    }

    private func note(_ p: FolderSizes.Folder) -> String? {
        switch p.url {
        case Self.caches: L("Kannst du löschen, Medium lädt sie bei Bedarf neu.")
        case Paths.gameShaders: L("Damit Spiele flüssiger laufen. Gelöscht, ruckeln sie anfangs wieder.")
        case Paths.support: L("Mediathek, Titelbilder und Downloads.")
        default: nil
        }
    }

    private func bar(_ parts: [FolderSizes.Folder], total: Int64) -> some View {
        var start = 0.0
        let spans = parts.map { p in
            let share = total > 0 ? Double(sizes.bytes[p.url] ?? 0) / Double(total) : 0
            defer { start += share }
            return (start, start + share)
        }
        return ZStack {
            Rectangle().fill(.white.opacity(0.08))
            ForEach(Array(zip(parts, spans).enumerated()), id: \.element.0.id) { i, p in
                BarSpan(from: p.1.0, to: p.1.1).fill(.white.opacity(Self.strength(i)))
            }
        }
        .frame(height: 6)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    private static func strength(_ i: Int) -> Double { max(0.92 * pow(0.72, Double(i)), 0.16) }
    private static func format(_ n: Int64) -> String { n.formatted(.byteCount(style: .file)) }

    private func clearPictures(_ p: FolderSizes.Folder) {
        Task {
            ArtworkCache.shared.clear()
            await SteamArt.shared.clear()
            await sizes.count([p], again: true)
        }
    }
}

/// One part of the storage bar, with a hairline gap to the next.
private struct BarSpan: Shape {
    var from: Double, to: Double
    var animatableData: AnimatablePair<Double, Double> {
        get { .init(from, to) }
        set { (from, to) = (newValue.first, newValue.second) }
    }
    func path(in r: CGRect) -> Path {
        Path(CGRect(x: r.minX + r.width * from, y: r.minY, width: max(r.width * (to - from) - 1, 0), height: r.height))
    }
}

/// Folder sizes, counted off the main thread: a bottle can hold a hundred thousand files.
/// Kept for a few minutes, so opening the settings again does not count again.
@MainActor @Observable
fileprivate final class FolderSizes {
    struct Folder: Identifiable, Hashable, Sendable {
        var title: String, url: URL
        /// Folders inside that are listed on their own.
        var without: [URL] = []
        /// Belongs to it, but lies elsewhere.
        var also: [URL] = []
        var id: URL { url }
    }

    static let shared = FolderSizes()
    private(set) var bytes: [URL: Int64] = [:]
    private(set) var free: Int64?
    @ObservationIgnored private var counted: [URL: Date] = [:]

    /// One folder after another.
    func count(_ folders: [Folder], again: Bool = false) async {
        for f in folders where again || (counted[f.url]?.timeIntervalSinceNow ?? -.infinity) < -300 {
            let task = Task.detached(priority: .utility) { Self.size(of: f) }
            let n = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            if Task.isCancelled { return }
            bytes[f.url] = n
            counted[f.url] = .now
        }
        free = await Task.detached(priority: .utility) {
            try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        }.value
    }

    private nonisolated static func size(of folder: Folder) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        var sum = folder.also.reduce(Int64(0)) { $0 + size(of: Folder(title: "", url: $1)) }
        guard let files = FileManager.default.enumerator(at: folder.url, includingPropertiesForKeys: Array(keys)) else { return sum }
        let skip = Set(folder.without.map { $0.standardizedFileURL.path })
        for case let url as URL in files {
            if Task.isCancelled { break }
            if !skip.isEmpty, skip.contains(url.standardizedFileURL.path) { files.skipDescendants(); continue }
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true else { continue }
            sum += Int64(v.totalFileAllocatedSize ?? 0)
        }
        return sum
    }
}

/// Installed games nobody touched for two months, the largest first.
private struct DustyGames: View {
    @Environment(LibraryStore.self) private var store
    var sizes: FolderSizes
    @State private var games: [Dusty] = []
    @State private var removing: Dusty?

    struct Dusty: Identifiable, Equatable { var entry: CatalogEntry; var folder: URL; var last: Date?; var id: URL { folder } }

    var body: some View {
        let big = games.filter { (sizes.bytes[$0.folder] ?? 0) > 500_000_000 }.sorted { sizes.bytes[$0.folder] ?? 0 > sizes.bytes[$1.folder] ?? 0 }
        ZStack(alignment: .topLeading) {
            if !big.isEmpty {
                Group {
                    SettingsCard(L("Lange nicht angerührt") + ", " + big.reduce(Int64(0)) { $0 + (sizes.bytes[$1.folder] ?? 0) }.formatted(.byteCount(style: .file))) {
                        ForEach(big.prefix(12)) { d in
                            HStack(spacing: 14) {
                                PosterArt(source: d.entry.art, name: "", size: .row).frame(width: 34, height: 50).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                SettingsRow(title: d.entry.name, text: d.last.map(playedText) ?? L("Noch nicht gespielt")) {
                                    HStack(spacing: 14) {
                                        SettingsValue((sizes.bytes[d.folder] ?? 0).formatted(.byteCount(style: .file)))
                                        Button("Deinstallieren") { removing = d }.buttonStyle(SoftButtonStyle())
                                    }
                                }
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .uninstallConfirmation(removing?.entry.name ?? "", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }) {
            guard let d = removing else { return }
            if let id = d.entry.appID { Task { await store.uninstallSteamGame(id) } }
        }
        .task(id: store.steamInstalled.count) {
            let old = Date.now.addingTimeInterval(-60 * 86400)
            var list: [Dusty] = []
            for (id, i) in store.steamInstalled {
                guard let app = store.steamApp(id) else { continue }
                let e = store.entry(app)
                list.append(Dusty(entry: e, folder: i.installDir, last: store.lastPlayed(e)))
            }
            // A game that came to the disk lately is not dusty, played or not.
            games = list.filter { d in
                let came = (try? d.folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                return max(d.last ?? .distantPast, came) < old
            }
            await sizes.count(games.map { .init(title: $0.entry.name, url: $0.folder) })
        }
    }
}

// MARK: - General, system check

struct GeneralSettings: View {
    @AppStorage("didOnboard") private var didOnboard = false
    @AppStorage(Preferences.Key.menuBar) private var menuBar = true
    @AppStorage(Discord.key) private var discord = false
    @State private var language = Preferences.language
    @AppStorage(PriceRegion.key) private var priceCountry = ""
    @AppStorage(Comfort.languageKey) private var gameLanguage = ""
    @State private var writes = false
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    /// The language this run of Medium started with; macOS reads the setting only then.
    private static let atLaunch = Preferences.language

    var body: some View {
        SettingsCard {
            SettingsChoice(title: L("Sprache"), state: language == Self.atLaunch ? nil : L("Gilt, sobald du Medium neu öffnest."), selection: $language,
                           choices: Preferences.Language.allCases.map { ($0, $0.title) })
            SettingsPicker(title: L("Preise"), text: L("Für welches Land der Shop Preise zeigt. Kaufen kannst du nur im Land deines Steam-Kontos."), selection: $priceCountry,
                           choices: [("", L("Wie macOS (\(PriceRegion.name(PriceRegion.home)))"))] + PriceRegion.choices.map { ($0, PriceRegion.name($0)) })
            SettingsPicker(title: L("Sprache in Spielen"), text: L("Nach dieser Sprache sehen Spielseiten, Shop und Mediathek."), selection: $gameLanguage,
                           choices: [("", L("Automatisch (\(Comfort.name(Comfort.own(chosen: nil, medium: Preferences.language, system: Locale.preferredLanguages))))"))]
                               + Comfort.languages.keys.sorted { Comfort.name($0).localizedStandardCompare(Comfort.name($1)) == .orderedAscending }.map { (String($0), Comfort.name($0)) })
            SettingsToggle(title: L("Medium in der Menüleiste"), text: L("Spiele starten, ohne Medium vorher zu öffnen."), isOn: $menuBar)
            if !Discord.app.isEmpty, !store.family.isOn {
                SettingsToggle(title: L("Auf Discord zeigen, was du spielst"), text: L("Name, Bild und Spielzeit, solange das Spiel läuft und Discord offen ist."), isOn: $discord)
                    .onChange(of: discord) { DiscordStatus.shared.changed() }
            }
        }
        SettingsCard(L("Updates")) { UpdateSettings() }
        SettingsCard(L("Hilfe und Kontakt")) {
            SettingsLink(title: L("Hilfe"), text: L("Wie Kaufen, Preise und die Anmeldung im Shop funktionieren.")) { nav.settingsPage = .help }
            if !store.family.isOn {
                SettingsLink(title: L("Feedback an den Entwickler"), text: L("Eine Idee, ein Lob oder etwas, das nicht klappt."), value: L("Schreiben …")) { writes = true }
                    .sheet(isPresented: $writes) { ProblemSheet(topic: .idea) }
                SettingsLink(title: L("Medium auf Discord"), text: L("Fragen, Ideen und Leute zum Mitspielen."), value: L("Beitreten")) { NSWorkspace.shared.open(URL(string: "https://discord.gg/5yNquwsZMH")!) }
            }
        }
        SettingsCard(L("Auf diesem Mac")) {
            SettingsLink(title: L("Speicher"), text: L("Was Medium belegt und was davon weg kann.")) { nav.settingsPage = .storage }
            SettingsLink(title: L("Medium-Ordner"), value: L("Im Finder zeigen")) {
                try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
                NSWorkspace.shared.open(Paths.support)
            }
            SettingsLink(title: L("Willkommensbildschirm"), value: L("Zeigen")) { didOnboard = false }
            SettingsLink(title: L("Mitwirkende und Lizenzen"), text: L("Wessen Arbeit in Medium steckt."), value: L("Ansehen")) {
                if let page = Bundle.main.url(forResource: "Credits", withExtension: "html") { NSWorkspace.shared.open(page) }
            }
        }
        .onChange(of: language) { _, new in Preferences.language = new }
        .onChange(of: priceCountry) { store.shop.forgetPrices(); store.free.forgetPrices(); Task { await store.shop.refreshWishes(store, force: true) } }
    }
}

struct CheckSettings: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        let problems = store.checks.filter { $0.state == .fail }
        SettingsCard(L("Systemcheck")) {
            SettingsRow(title: problems.isEmpty ? L("Dein Mac ist bereit") : L("Auf diesem Mac läuft Medium nicht richtig"),
                        text: store.checks.filter { ["os", "chip"].contains($0.id) }.map(\.value).joined(separator: " · ")) {
                Button("Erneut prüfen") {
                    store.rosetta.refresh()
                    store.refreshSystem()
                    Task { await store.checkForRuntime() }
                }
                .buttonStyle(SoftButtonStyle())
            }
            ForEach(problems) { SettingsProblem(text: Self.words($0).text).inRow() }
        }
        MoreOptions {
            ForEach(store.checks) { c in
                let w = Self.words(c)
                SettingsRow(title: w.title, text: w.text) { SettingsValue(c.value) }
            }
        }
    }

    /// The checks in plain words.
    private static func words(_ c: SystemCheck) -> (title: String, text: String) {
        switch c.id {
        case "os": ("macOS", L("Medium braucht macOS 27 oder neuer."))
        case "chip": (L("Chip"), L("Medium braucht einen Mac mit Apple-Chip."))
        case "rosetta": (L("Rosetta für Medium selbst"), L("Medium selbst soll ohne Rosetta laufen. Für Spiele gilt das nicht."))
        case "d3d12": (L("Grafiktreiber"), L("Für DirectX 12 und Vulkan, wenn Spiele ohne Rosetta laufen."))
        case "lrcpc": (L("Prozessorbefehle"), L("Helfen beim Übersetzen, wenn Spiele ohne Rosetta laufen."))
        case "page": (L("Speicherseiten"), L("Windows rechnet mit 4 KB. Einzelne Spiele können deshalb Probleme haben."))
        case "hv": (L("Virtualisierung"), L("Nur für die Linux-VM nötig."))
        default: (c.title, c.detail)
        }
    }
}
