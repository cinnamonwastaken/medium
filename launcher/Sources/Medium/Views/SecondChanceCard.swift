import SwiftUI

/// One calm card on the start page: a game that deserves another go this week.
struct SecondChanceCard: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var entry: CatalogEntry
    @Environment(\.lessMotion) private var reduceMotion

    private enum Part: CaseIterable { case open, play, skip, never }

    var body: some View {
        let installed = entry.installed || entry.gameID != nil
        VStack(alignment: .leading, spacing: 12) {
            Text("Zweite Chance").font(.ui(20, .bold)).accessibilityAddTraits(.isHeader)
            // One row for the keys: left and right choose, Return presses. What is chosen grows a little.
            ArrowRow(ids: Part.allCases) { run($0, installed) } content: { chosen in
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 24) { picture(chosen); words(installed, chosen).frame(minWidth: 300, alignment: .leading) }
                    VStack(alignment: .leading, spacing: 16) { picture(chosen); words(installed, chosen) }
                }
                .padding(18)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: chosen)
            }
        }
        .padding(.horizontal, HomeLayout.margin)
    }

    private func run(_ part: Part, _ installed: Bool) {
        switch part {
        case .open: nav.open(entry)
        case .play:
            Haptics.thump()
            if installed { store.play(entry) }
            else if let id = entry.appID, let b = store.steamHome {
                if store.canRunWindows { Task { await store.installSteamGame(id, in: b.id) } } else { nav.open(settings: .runtime) }
            }
        case .skip: Haptics.tick(); withAnimation(.smooth(duration: 0.3)) { store.skipSecondChance() }
        case .never: Haptics.tick(); withAnimation(.smooth(duration: 0.3)) { store.neverSecondChance() }
        }
    }

    private func picture(_ chosen: Part?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { run(.open, false) } label: {
            Color.white.opacity(0.06).frame(width: 300, height: 140)
                .overlay { SteamArtImage(source: entry.art) }
                .clipShape(shape)
                .scaleEffect(chosen == .open ? 1.04 : 1)
        }
        .buttonStyle(.plain).accessibilityLabel(entry.name)
    }

    private func words(_ installed: Bool, _ chosen: Part?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.name).font(.ui(22, .bold)).lineLimit(2)
            Text(store.secondChance.reason).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { buttons(installed, chosen) }
                VStack(alignment: .leading, spacing: 10) { buttons(installed, chosen) }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: 520, alignment: .leading)
    }

    @ViewBuilder private func buttons(_ installed: Bool, _ chosen: Part?) -> some View {
        Button(installed ? L("Spielen") : L("Installieren"), icon: installed ? "play.fill" : "tray.and.arrow.down") { run(.play, installed) }
            .buttonStyle(PrimaryCapsuleButtonStyle()).fixedSize().scaleEffect(chosen == .play ? 1.08 : 1)
        Button("Lieber nicht") { run(.skip, installed) }.buttonStyle(SoftButtonStyle()).fixedSize().scaleEffect(chosen == .skip ? 1.08 : 1)
        Button("Nie wieder") { run(.never, installed) }.buttonStyle(QuietButtonStyle(chosen: chosen == .never)).fixedSize()
    }
}
