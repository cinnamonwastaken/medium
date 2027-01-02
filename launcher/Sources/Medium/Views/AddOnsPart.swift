import SwiftUI

/// A game's add-ons and soundtracks with their prices. A click opens their page in Steam's shop.
struct AddOnsPart: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int
    /// appdetails' list; nil until the page has it.
    var dlc: [Int]?
    @State private var items: [ShopItem] = []
    @State private var owned: Set<Int> = []
    @State private var all = false
    @State private var buying: CatalogEntry?

    var body: some View {
        let shown = !items.isEmpty && !store.family.isOn
        ZStack(alignment: .topLeading) {
            if shown {
                VStack(alignment: .leading, spacing: 10) {
                    PartTitle(title: L("Erweiterungen"))
                    LazyVStack(spacing: 0) {
                        ForEach(all ? items : Array(items.prefix(6))) { row($0) }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    if (dlc?.count ?? 0) > 6, !all {
                        Button("Alle anzeigen") { withAnimation(.smooth(duration: 0.3)) { all = true } }.buttonStyle(QuietButtonStyle())
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, shown ? 0 : -34)
        .sheet(item: $buying) { SteamShopSheet($0) }
        .task(id: "\(appID) \(dlc?.count ?? 0) \(all)") { await load() }
    }

    private func load() async {
        guard !store.family.isOn, let dlc, !dlc.isEmpty else { items = []; return }
        // One request's worth until all are asked for.
        guard let found = await SteamShop.items(Array(all ? dlc : Array(dlc.prefix(50)))), !Task.isCancelled else { return }
        let manifest = store.steamInstalled[appID].map { $0.installDir.deletingLastPathComponent().deletingLastPathComponent().appending(path: "appmanifest_\(appID).acf") }
        let installed = await Task.detached { manifest.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(Self.installed) ?? [] }.value
        guard !Task.isCancelled else { return }
        owned = installed.union(found.map(\.appID).filter { store.steamApp($0) != nil })
        withAnimation(.smooth(duration: 0.3)) { items = Self.ordered(found) }
    }

    /// Soundtracks last.
    nonisolated static func ordered(_ list: [ShopItem]) -> [ShopItem] {
        list.filter { $0.facts.type != 11 } + list.filter { $0.facts.type == 11 }
    }
    /// The add-ons Steam's record of an installed game names: only those are known to be the user's.
    nonisolated static func installed(_ manifest: String) -> Set<Int> {
        Set((VDF.parse(manifest)["AppState"]?["InstalledDepots"]?.pairs ?? []).compactMap { $0.1["dlcappid"]?.string }.compactMap(Int.init))
    }

    private func row(_ i: ShopItem) -> some View {
        let mine = owned.contains(i.appID)
        return Button {
            Haptics.tick()
            var e = CatalogEntry(SteamApp(appID: i.appID, name: i.name), detail: "", installed: false)
            e.owned = false
            buying = e
        } label: {
            HStack(spacing: 14) {
                SteamArtImage(source: ArtSource(appID: i.appID), size: .row)
                    .frame(width: 92, height: 43)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(i.name).font(.ui(14, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 10)
                if mine {
                    Text("Hast du").font(.ui(13)).foregroundStyle(QuietStyle())
                } else if let p = i.price {
                    PriceText(tag: ShopTag(price: p.text, before: p.before, discount: p.discount, level: .unsure), size: 14)
                } else {
                    Text(i.priceText).font(.ui(13)).foregroundStyle(QuietStyle())
                }
            }
            .frame(minHeight: 55)
            .contentShape(Rectangle())
            .keyStop(corner: 12, look: .soft)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Beside the price of a game the user does not have: its demo, loaded through Steam like any game.
struct DemoButton: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var demo: Int

    var body: some View {
        let installed = store.steamInstalled[demo] != nil
        let busy = store.download(for: demo) != nil || store.busy.contains("steam-install") || store.busy.contains("install-\(demo)")
        Button(installed ? L("Demo spielen") : busy ? L("Demo wird geladen") : L("Demo ausprobieren"), icon: installed ? "play.fill" : "tray.and.arrow.down") {
            Haptics.thump()
            if installed {
                var e = CatalogEntry(SteamApp(appID: demo, name: store.steamApp(demo)?.name ?? ""), detail: "", installed: true)
                if let g = store.games.first(where: { $0.steamAppID == demo }) { e.gameID = g.id }
                store.play(e)
            } else if !store.canRunWindows {
                nav.open(settings: .runtime)
            } else if let b = store.steamHome {
                Task {
                    await store.shop.item(demo)   // its name, for Steam's list
                    await store.installSteamGame(demo, in: b.id)
                }
            }
        }
        .buttonStyle(SoftButtonStyle()).disabled(busy && !installed)
    }
}
