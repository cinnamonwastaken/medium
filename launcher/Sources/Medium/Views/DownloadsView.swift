import SwiftUI

/// Everything that is on its way to the disk, and what finished
/// while Medium was open.
struct DownloadsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(WindowBackdrop.self) private var backdrop

    var body: some View {
        let finished = finished
        let isEmpty = store.steamDownloads.isEmpty
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                PageHeader(title: L("Downloads"), subtitle: subtitle) {
                    if !store.family.isOn, let b = store.steamDownloads.first.flatMap({ store.bottle($0.bottleID) }) {
                        Button("In Steam öffnen", icon: "arrow.up.forward") {
                            Task { await store.openSteamURL("steam://open/downloads", in: b) }
                        }
                        .buttonStyle(SoftButtonStyle())
                        .help("Die Reihenfolge änderst du in Steam für Windows")
                    }
                }
                if store.steamSettingUp {
                    Text("Steam lädt gerade seine eigenen Dateien. Das dauert beim ersten Mal ein paar Minuten, danach öffnet sich sein Fenster.")
                        .font(.ui(14)).foregroundStyle(QuietStyle())
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(store.steamDownloads.enumerated()), id: \.element.id) { i, d in
                            if i > 0 { Hairline() }
                            HStack(spacing: 16) {
                                DownloadCard(download: d, large: true)
                                if store.usesRosetta, !store.family.isOn, d.stage != .queued || i == 0 {
                                    if d.stage == .paused { RowButton(title: L("Weiterladen"), symbol: "play.fill") { Task { await store.resumeSteamDownload(d) } } }
                                    else if i == 0, !store.anyGameRunning, store.launching.isEmpty { RowButton(title: L("Downloads von Steam anhalten"), symbol: "pause.fill") { store.holdSteamDownloads() } }
                                }
                            }
                            .padding(.vertical, 16)
                        }
                    }
                }
                if !finished.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Fertig").font(.ui(20, .bold)).padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(Array(finished.enumerated()), id: \.element.id) { i, e in
                            if i > 0 { Hairline() }
                            FinishedRow(entry: e).padding(.vertical, 14)
                        }
                    }
                }
                if isEmpty, finished.isEmpty, !store.steamSettingUp { empty }
            }
            .animation(.smooth, value: store.steamDownloads.map(\.id))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeLayout.margin).padding(.top, 10).padding(.bottom, 48)
        }
        .scrollIndicators(.never)
        .keyScrolls()
        .softEdges(top: 56, bottom: 30)
        .onAppear { store.watchSteam() }
        .task(id: art) { await backdrop.follow(art) }
    }

    private var art: ArtSource? {
        store.steamDownloads.first.map { ArtSource(appID: $0.appID) }
    }

    private var finished: [CatalogEntry] {
        store.finishedDownloads.compactMap { store.steamInstalled[$0] == nil ? nil : store.steamApp($0) }.map(store.entry)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var subtitle: String {
        let n = store.steamDownloads.count
        return n == 0 ? "" : n == 1 ? L("1 Download") : L("\(n) Downloads")
    }

    private var empty: some View {
        VStack(spacing: 8) {
            EmptyIcon("tray.and.arrow.down").padding(.bottom, 6)
            Text("Gerade wird nichts geladen").font(.ui(20, .bold))
            Text("Installiere ein Spiel, dann siehst du hier, wie weit es ist.").font(.ui(14)).foregroundStyle(QuietStyle())
            Button("Zur Mediathek") { nav.go(.allGames) }.buttonStyle(PrimaryCapsuleButtonStyle()).padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 110)
    }
}

/// The line between two rows.
struct Hairline: View {
    var body: some View { Rectangle().fill(.white.opacity(0.1)).frame(height: 1) }
}

private struct FinishedRow: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var entry: CatalogEntry

    var body: some View {
        let running = entry.gameID.map(store.isRunning) == true
        let starting = entry.gameID.map(store.launching.contains) == true
        HStack(spacing: 16) {
            Button { nav.open(entry) } label: {
                HStack(spacing: 16) {
                    RowCover(art: entry.art, name: entry.name, width: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.name).font(.ui(15, .semibold)).lineLimit(1)
                        Text(running ? "Läuft gerade" : "Bereit zum Spielen").font(.ui(13)).foregroundStyle(QuietStyle())
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle()).keyStop(corner: 14, look: .soft)
            }
            .buttonStyle(.plain)
            if !running {
                Button(starting ? "Startet …" : "Spielen", icon: starting ? "hourglass" : "play.fill") { store.play(entry) }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(starting)
            }
        }
    }
}

private struct RowCover: View {
    var art: ArtSource
    var name: String
    var width: CGFloat

    var body: some View {
        PosterArt(source: art, name: name, size: .row)
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// One Steam download: cover, name, a line of state and a thin bar. `named` false leaves out cover
/// and name, for the game's own page.
struct DownloadCard: View {
    @Environment(Navigation.self) private var nav
    var download: SteamDownload
    var large = false
    var named = true

    var body: some View {
        let d = download
        let row = DownloadRow(art: ArtSource(appID: d.appID), name: d.name,
                              line: [d.title, d.detail].filter { !$0.isEmpty }.joined(separator: " · "),
                              fraction: d.fraction, moving: d.stage != .paused && d.stage != .queued,
                              coverWidth: named ? (large ? 56 : 44) : nil)
        if named {
            Button { nav.open(steam: d.appID) } label: { row.keyStop(corner: 14, look: .soft) }.buttonStyle(.plain)
        } else { row }
    }
}

private struct RowButton: View {
    var title: String
    var symbol = "xmark"
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Icon(symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.55))
                .frame(width: 30, height: 30).keyStop(look: .soft).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onPointer { hovering = $0 }.animation(.smooth(duration: 0.15), value: hovering)
        .accessibilityLabel(title)
        .help(title)
    }
}

/// What all downloads look like.
private struct DownloadRow: View {
    var art: ArtSource
    var name: String
    var line: String
    var failed = false
    var fraction: Double?
    var moving: Bool
    /// nil = only state and bar.
    var coverWidth: CGFloat?

    var body: some View {
        HStack(spacing: 16) {
            if let coverWidth { RowCover(art: art, name: name, width: coverWidth) }
            VStack(alignment: .leading, spacing: 4) {
                if coverWidth != nil { Text(name).font(.ui(15, .semibold)).lineLimit(1) }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if failed { Icon("exclamationmark.triangle").foregroundStyle(.white) }
                    Text(line).foregroundStyle(QuietStyle()).monospacedDigit().lineLimit(failed ? 3 : 1)
                    Spacer(minLength: 12)
                    if let fraction, moving {
                        Text(fraction.formatted(.percent.precision(.fractionLength(0)))).fontWeight(.semibold).rolls(fraction)
                    }
                }
                .font(.ui(13))
                if !failed { ProgressBar(fraction: fraction, moving: moving).padding(.top, 5).accessibilityHidden(true) }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A thin line that fills up; while the amount is unknown the system's bar runs instead.
struct ProgressBar: View {
    var fraction: Double?
    var moving = true
    @AppStorage(Preferences.Key.accent) private var accent = Accent.game

    var body: some View {
        let tint = accent.fill
        if fraction == nil, moving {
            ProgressView().progressViewStyle(.linear).controlSize(.mini).tint(tint).frame(height: 3)
        } else {
            let part = min(max(fraction ?? 0, 0), 1)
            Rectangle().fill(.white.opacity(0.15))
                .overlay {
                    // Scaled, not resized: no layout while it grows.
                    Rectangle().fill(tint.opacity(moving ? 1 : 0.5))
                        .scaleEffect(x: part, anchor: .leading)
                        .animation(.smooth(duration: 0.8), value: part)
                }
                .clipShape(Capsule())
                .frame(height: 3)
                .accessibilityElement()
                .accessibilityLabel("Fortschritt")
                .accessibilityValue(part.formatted(.percent.precision(.fractionLength(0))))
        }
    }
}

/// Page title with an optional line below and buttons at the end.
struct PageHeader<Trailing: View>: View {
    var title: String
    var subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(30, .bold)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.ui(14)).foregroundStyle(QuietStyle()).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

/// Quiet capsule for everything that is not the main action.
struct SoftButtonStyle: ButtonStyle {
    /// As wide as there is room, higher for it.
    var wide = false
    var opensMenu = false
    /// Several beside each other in a panel: words alone.
    var beside = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.inPanel) private var inPanel
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        if inPanel, !wide {
            HStack(spacing: 10) { configuration.label.font(.ui(15, .medium)).lineLimit(1).fixedSize(); if !beside { RowArrow(turned: opensMenu) } }
                .foregroundStyle(.white.opacity(configuration.isPressed || hovering ? 1 : beside ? 0.82 : 0.6))
                .padding(.vertical, 6).padding(.leading, 10)
                .contentShape(Rectangle()).keyStop(corner: 9, look: .soft)
                .opacity(isEnabled ? 1 : 0.4)
                .onPointer { hovering = $0 }
                .animation(.smooth(duration: 0.15), value: hovering)
        } else { capsule(configuration) }
    }

    private func capsule(_ configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(wide ? 15 : 13.5, .semibold))
            .lineLimit(1).fixedSize()
            .foregroundStyle(configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .padding(.horizontal, 16).frame(maxWidth: wide ? .infinity : nil, minHeight: wide ? 40 : 32)
            .keyStop()
            .background(.white.opacity(configuration.isPressed ? 0.22 : hovering && isEnabled ? 0.16 : 0.1), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .onPointer { hovering = $0 }
            .animation(.smooth(duration: 0.15), value: hovering)
    }
}
