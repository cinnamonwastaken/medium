import AppKit
import SwiftUI

/// The three parts of the shop.
enum ShopPart: String, CaseIterable {
    case discover, free, search
    var title: String { switch self { case .discover: L("Entdecken"); case .free: L("Gerade kostenlos"); case .search: L("Suchen") } }
}

/// Wide picture, name, store and price. A Steam game opens inside Medium, the others on their store's page.
struct OfferCard: View {
    var offer: Offer
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button { offer.open(store, nav) } label: {
            VStack(alignment: .leading, spacing: 11) {
                Color.white.opacity(0.06).aspectRatio(460 / 215, contentMode: .fit)
                    .overlay { SteamArtImage(source: offer.art) }
                    .clipShape(shape).overlay { shape.strokeBorder(.white.opacity(0.12)) }
                    .scaleEffect(hovering ? 1.03 : 1).shadow(color: .black.opacity(hovering ? 0.4 : 0), radius: 14, y: 8)
                VStack(alignment: .leading, spacing: 3) {
                    Text(offer.name).font(.ui(15, .semibold))
                    HStack(spacing: 7) {
                        if offer.discount > 0, offer.discount < 100 { Text(verbatim: "−\(offer.discount) %").foregroundStyle(.green) }
                        if let b = offer.before { Text(b).strikethrough().foregroundStyle(QuietStyle()) }
                        Text(offer.price)
                    }
                    .font(.ui(13, .semibold))
                    Text(note).font(.ui(13)).foregroundStyle(QuietStyle())
                }
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10).contentShape(Rectangle()).keyStop(corner: 24).padding(-10)
        }
        .buttonStyle(.plain)
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.18), value: hovering)
        .contextMenu { ForEach(offer.also, id: \.self) { a in Button("Bei \(a.store.title) ansehen") { Links.open(a.link, a.store.title) } } }
        .help(offer.store == .steam ? offer.name : L("Öffnet die Seite von \(offer.store.title)"))
    }

    private var note: String {
        var parts = [offer.store.title]
        if let a = offer.also.first { parts.append(L("bei \(a.store.title) \(a.price)")) }
        else if let e = offer.ends { parts.append(L("noch \(Self.left(e))")) }
        return parts.joined(separator: " · ")
    }

    static func left(_ end: Date, now: Date = .now) -> String {
        let h = max(Int(end.timeIntervalSince(now) / 3600), 1)
        return h < 48 ? L("\(h) Std.") : L("\(h / 24) Tage")
    }

}

extension Offer {
    /// Newer Steam games keep their pictures under other addresses, found by their number.
    var art: ArtSource { appID.map { ArtSource(appID: $0) } ?? ArtSource(cover: wide ?? poster) }

    /// A Steam game opens inside Medium, the others on their store's page.
    @MainActor func open(_ library: LibraryStore, _ nav: Navigation) {
        Haptics.tick()
        guard store == .steam, let id = appID else { Links.open(link, store.title); return }
        nav.open((library.shop.items[id] ?? ShopItem(facts: GameFacts(appID: id, name: name))).shopEntry(library))
    }
}

struct OfferGrid: View {
    var offers: [Offer]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 380), spacing: 24, alignment: .top)], alignment: .leading, spacing: 28) {
            ForEach(offers) { OfferCard(offer: $0) }
        }
        .padding(.horizontal, HomeLayout.margin)
    }
}

/// One game given away: its picture in the store's own shape, its name, and how long there is left.
private struct FreeCard: View {
    var offer: Offer
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var hovering = false
    /// The arrow keys stand on it.
    @State private var keyed = false

    var body: some View {
        let lit = hovering || keyed, shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button { offer.open(store, nav) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Color.white.opacity(0.06).aspectRatio(460 / 215, contentMode: .fit)
                    .overlay { SteamArtImage(source: offer.art, size: offer.store == .epic ? .poster : .row) }
                    .clipShape(shape).overlay { shape.strokeBorder(.white.opacity(0.12)) }
                    .scaleEffect(lit ? 1.05 : 1).shadow(color: .black.opacity(lit ? 0.45 : 0), radius: 14, y: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(offer.name).font(.ui(offer.store == .epic ? 17 : 15, .semibold))
                    Text(time).font(.ui(13)).foregroundStyle(QuietStyle())
                }
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .background { KeyStopAnchor(corner: nil, look: .grow, enabled: true) { keyed = $0 }.accessibilityHidden(true) }
        }
        .buttonStyle(.plain)
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.18), value: lit)
        .help(offer.before.map { L("Kostet sonst \($0)") } ?? offer.name)
    }

    private var time: String {
        offer.ends.map { L("noch \(OfferCard.left($0))") } ?? L("Kostenlos")
    }
}

/// What a store gives away, under its name. More than two rows only when asked for.
private struct FreeStoreSection: View {
    var shop: GameStore
    var offers: [Offer]
    @State private var all = false
    @State private var width: CGFloat = 1200

    var body: some View {
        let gap: CGFloat = 24, least: CGFloat = switch shop { case .epic: 340; default: 280 }
        let columns = max(Int((width + gap) / (least + gap)), 1), fits = columns * 2
        VStack(alignment: .leading, spacing: 16) {
            Text(shop.title).font(.ui(22, .bold)).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(maximum: least * 1.35), spacing: gap, alignment: .top), count: columns), alignment: .leading, spacing: 24) {
                ForEach(all ? offers : Array(offers.prefix(fits))) { FreeCard(offer: $0) }
            }
            // Under the games, where the arrow keys come by on their way down.
            if offers.count > fits {
                Button(all ? "Weniger anzeigen" : "Alle anzeigen") { Haptics.tick(); withAnimation(.smooth(duration: 0.3)) { all.toggle() } }
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.horizontal, HomeLayout.margin)
    }
}

struct FreeGamesPart: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage(Preferences.Key.tellFree) private var tells = false
    @State private var refused = false

    /// The order of the page: the one with the best known games first.
    private static let shops: [GameStore] = [.epic, .steam, .gog]

    var body: some View {
        // Other stores name no age: Medium Mini shows Steam's only.
        let mini = store.family.isOn, f = store.free.found, shops = mini ? [.steam] : Self.shops
        let groups = shops.map { s in (shop: s, offers: f.now.filter { $0.store == s }) }.filter { !$0.offers.isEmpty }
        VStack(alignment: .leading, spacing: 44) {
            HStack(alignment: .firstTextBaseline) {
                Text("Gerade kostenlos").font(.ui(30, .bold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 20)
                WordSwitch(title: L("Bescheid sagen"), isOn: Binding { tells } set: { on in
                    guard on else { tells = false; return }
                    Task { tells = await Shop.askToTell(); refused = !tells }
                })
                .help("Medium meldet sich, wenn bei Steam, Epic Games oder GOG ein Spiel kostenlos wird")
            }
            .padding(.horizontal, HomeLayout.margin).padding(.bottom, -14)
            if refused {
                Callout(text: L("macOS lässt Mitteilungen von Medium nicht zu. Du änderst das in den Systemeinstellungen unter Mitteilungen."), symbol: "bell.slash", tint: .orange)
                    .padding(.horizontal, HomeLayout.margin)
            }
            if store.free.loading, groups.isEmpty { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 60) }
            ForEach(groups, id: \.shop) { FreeStoreSection(shop: $0.shop, offers: $0.offers) }
            if store.free.loaded, !mini {
                Button("Epic Games und GOG über CheapShark", icon: "arrow.up.forward") { Links.open(URL(string: "https://www.cheapshark.com")!, "CheapShark") }
                    .buttonStyle(QuietButtonStyle()).padding(.horizontal, HomeLayout.margin).padding(.bottom, -26)
            }
            if store.free.loaded { quiet(shops, f).font(.ui(14)).foregroundStyle(QuietStyle()).padding(.horizontal, HomeLayout.margin) }
        }
        .task { await store.free.refresh() }
    }

    /// The stores without a section, in one line at the end.
    private func quiet(_ shops: [GameStore], _ f: Offers.Free) -> some View {
        let away = shops.filter(f.missing.contains), none = shops.filter { s in !away.contains(s) && !f.now.contains { $0.store == s } }
        func names(_ s: [GameStore]) -> String { s.map(\.title).formatted(.list(type: .and)) }
        return VStack(alignment: .leading, spacing: 4) {
            if away.count == shops.count { Text("Die Shops sind gerade nicht erreichbar.") }
            else if none.count == shops.count { Text(store.family.isOn ? L("Steam verschenkt gerade nichts. Andere Läden nennen kein Alter, darum zeigt Medium Mini sie nicht.") : L("Gerade verschenkt niemand etwas. Schau bald wieder vorbei.")) }
            else {
                if !none.isEmpty { Text("Gerade nichts bei \(names(none))") }
                if !away.isEmpty { Text("Nicht erreichbar: \(names(away))") }
            }
        }
    }
}

/// Finds games by name and price, at Steam, Epic and GOG at once.
struct ShopSearchPart: View {
    @Environment(LibraryStore.self) private var store
    @State private var query = Offers.Query()
    @State private var found: [Offer] = []
    @State private var asking = false
    @State private var answered: Offers.Query?
    @State private var missing: [GameStore] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 14) {
                SearchField(text: query.text, prompt: L("Welches Spiel suchst du?"), changed: { query.text = $0 },
                            move: { if $0 > 0 { PadInput.front?.makeFirstResponder(nil) } }, open: {}, play: {}, close: { query.text = ""; PadInput.front?.makeFirstResponder(nil) })
                    .frame(height: 44)
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
            }
            ButtonRows(spacing: 28) {
                ChoiceChips(selection: $query.upTo, choices: [(nil, L("Jeder Preis")), (0, L("Kostenlos"))] + [5, 10, 20, 40].map { ($0, L("bis \(Self.money($0))")) })
                ChoiceChips(selection: $query.cheapest, choices: [(false, L("Beste Treffer")), (true, L("Günstigste zuerst"))])
                Button { Haptics.tick(); query.sale.toggle() } label: {
                    Label("Nur im Angebot", icon: query.sale ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(QuietButtonStyle(chosen: query.sale)).fixedSize().frame(height: 28)
            }
        }
        .padding(.horizontal, HomeLayout.margin)
        .task(id: query) {
            asking = true
            // Nothing asked yet: what is on sale.
            let ask = query.isEmpty ? Offers.Query(sale: true, cheapest: query.cheapest) : query
            if query != Offers.Query() { do { try await Task.sleep(for: .milliseconds(450)) } catch { return } }
            var (list, away) = await Offers.search(ask)
            guard !Task.isCancelled else { return }
            if store.family.isOn { list = list.filter { $0.store == .steam } }
            withAnimation(.smooth(duration: 0.25)) { found = list; missing = away; asking = false; answered = query }
        }
        if asking, found.isEmpty { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 50) }
        else if found.isEmpty {
            Text(missing.count == 3 ? L("Die Shops sind gerade nicht erreichbar.") : L("Nichts gefunden")).font(.ui(15)).foregroundStyle(QuietStyle()).padding(.horizontal, HomeLayout.margin)
        } else if answered?.isEmpty == true {
            VStack(alignment: .leading, spacing: 4) {
                Text("Gerade im Angebot").font(.ui(22, .bold))
                Text("Medium vergleicht Steam, Epic Games und GOG. Preise mit ≈ kommen in Dollar von CheapShark und sind umgerechnet: Im Shop können sie abweichen.").font(.ui(14)).foregroundStyle(QuietStyle())
            }
            .padding(.horizontal, HomeLayout.margin)
        }
        OfferGrid(offers: found).opacity(asking ? 0.5 : 1)
        if !asking, !store.family.isOn, !Offers.canLimit(answered?.upTo) {
            Text("Die Preisgrenze lässt sich gerade nicht umrechnen, darum steht hier nur Steam.").font(.ui(13)).foregroundStyle(QuietStyle()).padding(.horizontal, HomeLayout.margin)
        }
        if !missing.isEmpty, missing.count < 3, !asking {
            Text("Nicht erreichbar: \(missing.map(\.title).joined(separator: ", "))").font(.ui(13)).foregroundStyle(QuietStyle()).padding(.horizontal, HomeLayout.margin)
        }
    }

    static func money(_ n: Int) -> String { n.formatted(.currency(code: PriceRegion.currency).precision(.fractionLength(0))) }
}
