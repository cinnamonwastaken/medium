import SwiftUI

/// All games of the series in the order they came out, with where the user stands in it.
struct SeriesPart: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var appID: Int
    @State private var games: [ShopItem] = []

    var body: some View {
        let shown = games.count > 1 && !store.family.isOn
        ZStack(alignment: .topLeading) {
            if shown {
                let played = played, next = Series.next(games.filter { !$0.comingSoon }.map(\.appID), played: played)
                VStack(alignment: .leading, spacing: 10) {
                    PartTitle(title: L("Die Reihe"))
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 18) {
                            ForEach(games) { cell($0, played: played.contains($0.appID), next: $0.appID == next) }
                        }
                        .padding(.vertical, 6).padding(.horizontal, ShelfMetrics.margin)
                    }
                    .scrollIndicators(.never)
                    .fadesAtSides()
                    .padding(.horizontal, -ShelfMetrics.margin)
                }
                .transition(.opacity)
            }
        }
        .padding(.bottom, shown ? 0 : -34)
        .task(id: appID) {
            games = []
            guard !store.family.isOn, let item = await store.shop.item(appID) else { return }
            let found = await store.shop.seriesFound(item)
            let list = Series.members(of: item, in: found, owned: Set(store.steamCatalog.map(\.appID)))
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { games = list } }
        }
    }

    /// 30 minutes or more, or finished.
    private var played: Set<Int> {
        let counted = store.countedMinutes, stages = store.appStages
        return Set(games.map(\.appID).filter { id in
            stages[id] == .finished || max(store.steamPlaytime(id) ?? 0, counted["steam/\(id)"] ?? 0) >= 30
        })
    }

    private func cell(_ i: ShopItem, played: Bool, next: Bool) -> some View {
        let current = i.appID == appID, shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let year = Series.first(i).map { $0.formatted(.dateTime.year()) }
        let state = played ? L("Gespielt") : store.steamApp(i.appID) != nil ? L("Deins") : i.comingSoon ? L("Erscheint bald") : i.priceText
        return Button { if !current { nav.open(i.shopEntry(store)) } } label: {
            VStack(alignment: .leading, spacing: 7) {
                Color.clear.frame(width: 128, height: 192)
                    .overlay { PosterArt(source: ArtSource(appID: i.appID), name: i.name) }
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.12), lineWidth: 1) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(i.name).font(.ui(13, .semibold)).lineLimit(2)
                    Text([year, state].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.ui(12)).foregroundStyle(QuietStyle()).lineLimit(1)
                    if current || next { Text(current ? L("Du bist hier") : L("Als Nächstes für dich")).font(.ui(12, .bold)).lineLimit(1) }
                }
            }
            .frame(width: 128, alignment: .leading)
            .contentShape(Rectangle())
            .keyStop(corner: 14, look: .soft)
        }
        .buttonStyle(.plain)
        .help(i.name)
        .accessibilityElement(children: .combine)
    }
}
