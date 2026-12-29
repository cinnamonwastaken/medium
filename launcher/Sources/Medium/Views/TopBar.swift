import SwiftUI

/// The slim bar over every page: the way back and what is always at hand, together on the right.
struct TopBar: View {
    /// Handed in by the window. Read from `Navigation` here, the bar missed the change in 5 of 9 tries when a game opened
    /// soon after the start, and stayed without its Back button.
    var place: Place
    var searching: Bool
    static let height: CGFloat = 52
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var width: CGFloat = 1240
    private var full: Bool { FullScreen.shared.isOn }
    /// Back says so in a word wherever the bar has the room.
    private var worded: Bool { width > 1040 }
    /// Search lies over Home without being a place of its own, but it needs a way back too.
    private var away: Bool { place != .home || searching }

    var body: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            if away {
                TopBarButton(title: L("Zurück"), symbol: "chevron.left", word: worded) { nav.back() }.transition(.opacity)
                TopBarButton(title: L("Übersicht"), symbol: "house") { nav.home() }.transition(.opacity)
            }
            TopBarButton(title: L("Suchen"), symbol: "magnifyingglass") { nav.searching ? nav.closeSearch() : nav.search() }
            TopBarDownloads()
            if FullScreen.shared.isOn { TopBarButton(title: L("Vollbild beenden"), symbol: "arrow.down.right.and.arrow.up.left") { FullScreen.shared.leave() } }
            TopBarButton(title: "Big Picture", symbol: "gamecontroller") { nav.enterBigPicture() }
            if !store.family.isOn { TopBarButton(title: L("Feedback und Probleme"), symbol: "flag") { nav.reporting = true } }
            TopBarButton(title: warning ?? L("Einstellungen"), symbol: "gearshape", angle: place == .settings && !searching ? 60 : 0, warns: warning != nil) {
                nav.open(settings: warning == nil ? nil : .runtime)
            }
        }
        .padding(.horizontal, 20)
        // In a narrow window a little left of the middle: the buttons need the room on the right.
        // On the whole screen the middle belongs to the camera: there the words stand on the left, as in Big Picture.
        .overlay(alignment: full ? .leading : .center) { TopBarPlaces(place: place, searching: searching).offset(x: full ? HomeLayout.margin - 12 : worded && away ? -max(0, (1160 - width) / 2) : -max(0, (1060 - width) / 3)) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .frame(height: Self.height)
        .padding(.top, FullScreen.shared.strip)   // below the camera
        .background { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()).accessibilityHidden(true) }
    }

    /// What keeps games from starting, in a few words.
    private var warning: String? {
        if store.rosetta.isBusy { return nil }
        if !store.canRunWindows { return L("Einstellungen: Windows-Unterstützung fehlt") }
        return store.usesRosetta && store.rosetta.needsUpdate ? L("Einstellungen: Aktualisierung verfügbar") : nil
    }
}

/// The main places as words in the middle, so nobody has to guess a symbol.
private struct TopBarPlaces: View {
    var place: Place
    var searching: Bool
    @AppStorage(Preferences.Key.accent) private var accent = Accent.game
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Namespace private var space
    @State private var hovered: Int?

    private struct Tab: Identifiable { var id: Int; var title: String; var place: Place; var note = 0 }

    /// The keys are on the word of the place one is in: its panel says it, without the line.
    @State private var keyed = false

    var body: some View {
        let playing = store.shop.playing.count
        HStack(spacing: 4) {
            ForEach([Tab(id: 0, title: L("Übersicht"), place: .home), Tab(id: 1, title: L("Mediathek"), place: .allGames), Tab(id: 2, title: L("Shop"), place: .shop),
                     Tab(id: 3, title: L("Wunschliste"), place: .wishes), Tab(id: 4, title: L("Freunde"), place: .friends, note: playing)]) { t in
                let on = place == t.place && !searching
                Button { Haptics.tick(); nav.go(t.place) } label: {
                    HStack(spacing: 5) {
                        Text(t.title).font(.ui(14 * min(1, 1.1 / Accessible.textScale), .semibold))   // five words and the buttons share the bar
                        if t.note > 0 { Circle().fill(.green).frame(width: 6, height: 6) }
                    }
                    .foregroundStyle(.white.opacity(on || hovered == t.id ? 1 : 0.8))
                    .padding(.horizontal, 12).frame(height: 34)
                    .overlay(alignment: .bottom) {
                        if on { Capsule().fill(accent.fill).frame(width: 18, height: 2.5).matchedGeometryEffect(id: "place", in: space).opacity(keyed ? 0 : 1) }
                    }
                    .contentShape(Rectangle())
                    .keyStop(corner: on ? KeyStopView.chosenTab : 17, chosen: on ? $keyed : nil)
                }
                .buttonStyle(.plain).focusable(false)
                .onPointer { hovered = $0 ? t.id : hovered == t.id ? nil : hovered }
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityValue(t.note > 0 ? L("\(t.note) spielen gerade") : "")
            }
        }
        .animation(.smooth(duration: 0.3), value: place).animation(.smooth(duration: 0.15), value: hovered)
        .onChange(of: place) { keyed = false }
        .fixedSize()
    }
}

/// Fills up while something loads. A view of its own: the progress changes all the time.
private struct TopBarDownloads: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    /// One has just ended, and nothing else loads.
    @State private var finished = false

    var body: some View {
        TopBarButton(title: "Downloads", symbol: progress == nil ? "tray.and.arrow.down" : "arrow.down", line: progress ?? 0, loading: progress != nil,
                     finished: finished && progress == nil) { nav.go(.downloads) }
            .onChange(of: store.finishedDownloads) { old, new in
                guard new.count > old.count else { return }
                finished = true
                Task { try? await Task.sleep(for: .seconds(RingToTick.stays)); finished = false }
            }
    }

    private var progress: Double? {
        let all = store.steamDownloads.filter { $0.stage != .paused && $0.stage != .queued }.map { $0.fraction ?? 0 }
        return all.isEmpty ? nil : all.reduce(0, +) / Double(all.count)
    }
}

private struct TopBarButton: View {
    var title: String
    var symbol: String
    /// Downloads only: the bar below the arrow while something loads.
    var line: Double? = nil
    var loading = false
    /// Downloads only: the last one is done, for a moment.
    var finished = false
    /// The gear turns a sixth while the settings are open.
    var angle = 0.0
    var warns = false
    var word = false
    var action: () -> Void
    @State private var hovering = false
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        Button { Haptics.tick(); action() } label: {
            VStack(spacing: 3.5) {
                HStack(spacing: 5) {
                    if finished { RingToTick(size: 15, color: .white) } else {
                        Icon(symbol).font(.system(size: loading ? 13 : 16.5))
                            .rotationEffect(.degrees(reduceMotion ? 0 : angle)).animation(.smooth(duration: 0.45), value: angle)
                    }
                    if word { Text(title).font(.ui(14 * min(1, 1.1 / Accessible.textScale), .semibold)).fixedSize() }
                }
                if loading, let line {
                    Capsule().fill(.white.opacity(0.28))
                        .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: max(18 * line, 3)) }
                        .frame(width: 18, height: 3)
                        .animation(.smooth(duration: 0.4), value: line)
                }
            }
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.9))
                .padding(.leading, word ? 7 : 0).padding(.trailing, word ? 13 : 0)
                .frame(minWidth: 34).frame(height: 34)
                .background(.white.opacity(hovering ? 0.14 : 0), in: Capsule())
                .overlay(alignment: .topTrailing) {
                    if warns { Circle().fill(.orange).frame(width: 7, height: 7).padding(5) }
                }
                .contentShape(Capsule())
                .keyStop()
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(loading ? (line ?? 0).formatted(.percent.precision(.fractionLength(0))) : "")
    }
}
