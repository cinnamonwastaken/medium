import AppKit
import SwiftUI

/// The small window under Medium's icon in the menu bar: play without opening Medium first.
struct MenuBarView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var tint: Color?
    @State private var hovered: CatalogEntry?

    var body: some View {
        let running = store.games.first { store.isRunning($0.id) }
        let recent = Array(store.homeGames.filter { $0.id != running.map { "g\($0.id)" } }.prefix(running == nil ? 5 : 4))
        VStack(alignment: .leading, spacing: 20) {
            if let g = running { playing(g) } else if let e = recent.first { next(e) }
            else { Text("Noch keine Spiele").font(.ui(16, .semibold)) }
            let more = running == nil ? Array(recent.dropFirst()) : recent
            if !more.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text(hovered?.name ?? L("Weitere Spiele")).font(.ui(13, .semibold)).foregroundStyle(QuietStyle()).lineLimit(1)
                    HStack(spacing: 10) { ForEach(more) { small($0) } }
                }
            }
            if let d = store.steamDownloads.first { download(d.name, d.total > 0 ? Double(d.done) / Double(d.total) : nil) }
            if !store.family.isOn, let o = store.free.found.now.first {
                Button { show { nav.shopPart = .free; nav.go(.shop) } } label: {
                    HStack(spacing: 12) {
                        SteamArtImage(source: ArtSource(cover: o.wide ?? o.poster), small: true).frame(width: 74, height: 35).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(o.name).font(.ui(14, .semibold))
                            Text("Gerade kostenlos bei \(o.store.title)").font(.ui(12.5)).foregroundStyle(QuietStyle())
                        }
                        .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                Button("Medium öffnen") { show {} }.buttonStyle(SoftButtonStyle())
                Spacer(minLength: 0)
                if store.steamOpen, store.steamRunning.isEmpty, store.launching.isEmpty {
                    ArtCircleButton(title: L("Steam schließen"), systemImage: "power") { Task { await store.closeSteam() } }.disabled(store.closingSteam)
                }
                ArtCircleButton(title: "Big Picture", systemImage: "gamecontroller") { show { nav.enterBigPicture() } }
                ArtCircleButton(title: L("Downloads"), systemImage: "arrow.down.circle") { show { nav.go(.downloads) } }
                ArtCircleButton(title: L("Einstellungen"), systemImage: "gearshape") { show { nav.open(settings: nil) } }
            }
        }
        .padding(22)
        .frame(width: 350, alignment: .leading)
        .background { TintSurface(tint: tint) }
        .preferredColorScheme(.dark)
        .task { await store.free.refresh() }
    }

    private func playing(_ g: Game) -> some View {
        let paused = store.paused.contains(g.id)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                cover(g.art, g.name, 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(g.name).font(.ui(18, .bold)).lineLimit(2)
                    TimelineView(.everyMinute) { _ in
                        Text(paused ? L("Angehalten") : L("\(playtimeText(max(store.minutesPlaying(g.id), 1))) gespielt")).font(.ui(13)).foregroundStyle(QuietStyle())
                    }
                }
            }
            HStack(spacing: 10) {
                if paused { Button("Weiterspielen", icon: "play.fill") { store.resume(g.id); store.bringForward(g.id); dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()) }
                else {
                    Button("Zurück ins Spiel", icon: "play.fill") { store.bringForward(g.id); dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle())
                    if store.usesRosetta { ArtCircleButton(title: L("Anhalten"), systemImage: "pause.fill") { store.pause(g.id) } }
                }
                ArtCircleButton(title: L("Beenden"), systemImage: "stop.fill") { store.stop(g.id) }
            }
        }
    }

    private func next(_ e: CatalogEntry) -> some View {
        HStack(spacing: 14) {
            cover(e.art, e.name, 68)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.name).font(.ui(18, .bold)).lineLimit(2)
                Text(e.detail).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(1)
                Button(e.installed ? L("Spielen") : L("Ansehen"), icon: e.installed ? "play.fill" : "arrow.right") { start(e) }
                    .buttonStyle(PrimaryCapsuleButtonStyle()).padding(.top, 6)
            }
        }
    }

    private func cover(_ art: ArtSource, _ name: String, _ width: CGFloat) -> some View {
        PosterArt(source: art, name: name) { tint = $0 }.frame(width: width, height: width * 1.5).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func small(_ e: CatalogEntry) -> some View {
        Button { start(e) } label: {
            PosterArt(source: e.art, name: e.name).juniorLock(e).frame(width: 69, height: 103).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .scaleEffect(hovered?.id == e.id ? 1.05 : 1).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(e.installed ? L("\(e.name) spielen") : e.name).accessibilityLabel(e.name)
        .onHover { on in withAnimation(.smooth(duration: 0.15)) { if on { hovered = e } else if hovered?.id == e.id { hovered = nil } } }
    }

    private func download(_ name: String, _ fraction: Double?) -> some View {
        Button { show { nav.go(.downloads) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(name).lineLimit(1)
                    Spacer()
                    if let fraction { Text(fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().foregroundStyle(QuietStyle()) }
                }
                .font(.ui(14, .semibold))
                ProgressBar(fraction: fraction, moving: false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The window shows how the start goes; what is not installed or locked opens its page.
    private func start(_ e: CatalogEntry) {
        show { if e.installed { store.play(e) } else { nav.open(e) } }
    }

    private func show(_ action: () -> Void) {
        dismiss()
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        action()
    }
}

/// A game's colour behind Medium's small windows: dark enough for white words, never plain black.
struct TintSurface: View {
    var tint: Color?
    var body: some View {
        let c = tint ?? .indigo
        LinearGradient(colors: [c.mix(with: .black, by: 0.42), c.mix(with: .black, by: 0.68)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .animation(.smooth(duration: 0.3), value: tint)
    }
}

extension Preferences.Key { static let menuBar = "menuBar" }
