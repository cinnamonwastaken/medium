import SwiftUI

/// On top of the shop: its parts, one field for a name, and the filters.
struct ShopHead: View {
    @Environment(Navigation.self) private var nav
    /// Results stand below instead of a part of the shop.
    static func finds(_ nav: Navigation) -> Bool {
        let q = nav.shopQuery
        return nav.shopPart == .forYou ? !q.text.allSatisfy(\.isWhitespace) : nav.shopFilters || !q.isEmpty
    }

    var body: some View {
        @Bindable var nav = nav
        let finds = Self.finds(nav)
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ChoiceChips(selection: Binding<ShopPart?> { finds ? nil : nav.shopPart } set: { p in
                    guard let p else { return }
                    withAnimation(.smooth(duration: 0.3)) { nav.shopPart = p; nav.shopQuery = .init(); nav.shopFilters = false }
                }, choices: ShopPart.allCases.map { ($0, $0.title) })
                Spacer(minLength: 10)
                field.frame(minWidth: 170, maxWidth: 300)
                Button { Haptics.tick(); withAnimation(.smooth(duration: 0.3)) { nav.shopFilters.toggle(); if !nav.shopFilters { nav.shopQuery = .init(text: nav.shopQuery.text) } } } label: {
                    Label("Filter", icon: "slider.horizontal.3")
                }
                .buttonStyle(QuietButtonStyle(chosen: nav.shopFilters)).fixedSize()
            }
            if nav.shopFilters { filters.transition(.opacity) }
        }
        .padding(.horizontal, HomeLayout.margin)
    }

    private var field: some View {
        HStack(spacing: 8) {
            Icon("magnifyingglass").font(.ui(14)).foregroundStyle(.white.opacity(0.7)).accessibilityHidden(true)
            SearchField(text: nav.shopQuery.text, prompt: L("Im Shop suchen"), changed: { nav.shopQuery.text = $0 },
                        move: { if $0 > 0 { PadInput.front?.makeFirstResponder(nil) } }, open: {}, play: {}, close: clear, size: 14.5, starts: false)
            if !nav.shopQuery.text.isEmpty {
                Button(action: clear) { Icon("xmark").font(.ui(11, .semibold)).frame(width: 20, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(WordButtonStyle()).accessibilityLabel("Suche löschen").help("Suche löschen")
            }
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(.white.opacity(nav.shopQuery.text.isEmpty ? 0.08 : 0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
    private func clear() { withAnimation(.smooth(duration: 0.25)) { nav.shopQuery.text = "" }; PadInput.front?.makeFirstResponder(nil) }

    private struct Kind: Identifiable { var id: Int; var title: String }
    private var filters: some View {
        @Bindable var nav = nav
        let kinds = [Kind(id: 0, title: L("Alles"))] + Taste.Genre.allCases.compactMap { g in g.tags.first.map { Kind(id: $0, title: g.title) } }
        return VStack(alignment: .leading, spacing: 14) {
            line(L("Preis")) { ChoiceChips(selection: $nav.shopQuery.upTo, choices: [(nil, L("Jeder Preis")), (0, L("Kostenlos"))] + [5, 10, 20, 40].map { ($0, L("bis \(Self.money($0))")) }) }
            line(L("Reihenfolge")) { ChoiceChips(selection: $nav.shopQuery.order, choices: [(.best, L("Beste Treffer")), (.cheapest, L("Günstigste zuerst")), (.discount, L("Größter Rabatt"))]) }
            line(L("Art")) {
                Choices(options: kinds, arrangement: .line, single: true, title: \.title) { ($0.id == 0 ? nil : $0.id) == nav.shopQuery.tag } pick: { k, _ in nav.shopQuery.tag = k.id == 0 ? nil : k.id }
                    .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 36) }.padding(.vertical, -10).padding(.leading, -10) }
            }
            line(L("Nur")) {
                HStack(spacing: 22) {
                    tick(L("Im Angebot"), $nav.shopQuery.sale)
                    tick(L("Was auf deinem Mac läuft"), $nav.shopQuery.runs)
                }
            }
            line(L("Sprache")) {
                ChoiceChips(selection: $nav.shopQuery.comfort.tongue, choices: [(.off, L("Egal")), (.any, L("In meiner Sprache")), (.voices, L("Mit Sprachausgabe"))])
            }
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text(L("Passt zu mir")).font(.ui(13.5, .medium)).foregroundStyle(QuietStyle()).frame(width: 92, alignment: .leading)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 22) { features }
                    VStack(alignment: .leading, spacing: 10) { features }
                }
            }
            if nav.shopQuery.comfort.isOn {
                Text("Nur Spiele, bei denen Steam das angibt. Spiele ohne Angaben fehlen.").font(.ui(13)).foregroundStyle(QuietStyle())
                    .padding(.leading, 110).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private var features: some View {
        ForEach(Comfort.main, id: \.self) { f in
            tick(f.title, Binding { nav.shopQuery.comfort.features.contains(f) } set: { on in
                if on { nav.shopQuery.comfort.features.insert(f) } else { nav.shopQuery.comfort.features.remove(f) }
            })
        }
    }
    private func line<V: View>(_ name: String, @ViewBuilder _ what: () -> V) -> some View {
        HStack(spacing: 18) {
            Text(name).font(.ui(13.5, .medium)).foregroundStyle(QuietStyle()).frame(width: 92, alignment: .leading)
            what().frame(height: 28)
        }
    }
    private func tick(_ title: String, _ on: Binding<Bool>) -> some View {
        Button { Haptics.tick(); on.wrappedValue.toggle() } label: { Label(title, icon: on.wrappedValue ? "checkmark.circle.fill" : "circle") }
            .buttonStyle(QuietButtonStyle(chosen: on.wrappedValue)).fixedSize()
    }

    static func money(_ n: Int) -> String { n.formatted(.currency(code: PriceRegion.currency).precision(.fractionLength(0))) }
}

/// Games by name, price and kind, at Steam, Epic and GOG at once.
struct ShopResults: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    /// The last answer, for the way back from a game's page.
    private struct Answer { var query: Offers.Query, country: String, found: [Offer], missing: [GameStore], at = Date.now }
    @MainActor private static var last: Answer?
    @State private var answer: Answer?
    @State private var asking = true
    /// Steam has answered, the others have not yet.
    @State private var early = false

    var body: some View {
        let query = nav.shopQuery, found = answer?.found ?? [], missing = answer?.missing ?? []
        VStack(alignment: .leading, spacing: 24) {
            if asking, found.isEmpty { ShopGhosts() }
            else if found.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text(missing.contains(.steam) && (missing.count == 3 || query.steamOnly) ? L("Die Shops sind gerade nicht erreichbar.") : query.filters ? L("Mit diesen Filtern gibt es nichts.") : L("Nichts gefunden")).font(.ui(17, .semibold))
                    if query.filters { Button("Filter zurücksetzen") { nav.shopQuery = .init(text: query.text) }.buttonStyle(SoftButtonStyle()).keyStop() }
                }
                .padding(.horizontal, HomeLayout.margin).padding(.vertical, 20)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    if answer?.query.isEmpty == true { Text("Gerade im Angebot").font(.ui(22, .bold)) }
                    Text(query.steamOnly ? L("Nur von Steam: Die anderen Shops verraten nicht, was für ein Spiel es ist.") : L("Von Steam, Epic Games und GOG. Preise mit ≈ sind aus Dollar umgerechnet und können abweichen.")).font(.ui(13.5)).foregroundStyle(QuietStyle())
                }
                .padding(.horizontal, HomeLayout.margin)
            }
            OfferGrid(offers: found).opacity(asking && !early ? 0.4 : 1)
            if early { note(L("Epic Games und GOG antworten noch …")) }
            if !asking, !query.steamOnly, !store.family.isOn, !Offers.canLimit(answer?.query.upTo) { note(L("Die Preisgrenze lässt sich gerade nicht umrechnen, darum steht hier nur Steam.")) }
            if !missing.isEmpty, missing.count < 3, !asking, !found.isEmpty { note(L("Nicht erreichbar: \(missing.map(\.title).joined(separator: ", "))")) }
        }
        .task(id: query) {
            if let l = Self.last, l.query == query, l.country == PriceRegion.country, l.at.timeIntervalSinceNow > -900 { answer = l; asking = false; early = false; return }
            asking = true; early = false
            // Nothing asked yet: what is on sale.
            var ask = query
            if query.isEmpty { ask.sale = true } else { do { try await Task.sleep(for: .milliseconds(450)) } catch { return } }
            var (list, away) = await Offers.search(ask) { @MainActor first in
                guard !Task.isCancelled, !store.family.isOn else { return }
                withAnimation(.smooth(duration: 0.25)) { answer = Answer(query: query, country: PriceRegion.country, found: first, missing: []); early = true }
            }
            guard !Task.isCancelled else { return }
            if store.family.isOn { list = list.filter { $0.store == .steam } }
            let new = Answer(query: query, country: PriceRegion.country, found: list, missing: away)
            if away.isEmpty { Self.last = new }
            withAnimation(.smooth(duration: 0.25)) { answer = new; asking = false; early = false }
        }
    }
    private func note(_ s: String) -> some View { Text(s).font(.ui(13)).foregroundStyle(QuietStyle()).padding(.horizontal, HomeLayout.margin) }
}

/// The shop sorted by what the user likes: suggestions, what of them is cheap right now, and more of each favourite kind.
struct ForYouPart: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var ready = false

    struct Row: Identifiable { var title: String; var items: [ShopItem]; var id: String { title } }

    /// The user's kinds of games, the first ones they named in front.
    private var kinds: [(tag: Int, title: String)] {
        var seen: Set<Int> = []
        let all = Taste.Genre.allCases.filter(store.taste.genres.contains).compactMap { g in g.tags.first.map { ($0, g.title) } } + store.taste.tags.sorted().compactMap { t in TasteTag.title(t).map { (t, $0) } }
        return all.filter { seen.insert($0.0).inserted }.prefix(6).map { (tag: $0.0, title: $0.1) }
    }

    private var rows: [Row] {
        let q = nav.shopQuery, shop = store.shop
        func good(_ i: ShopItem) -> Bool { i.isShown && !i.comingSoon && store.steamApp(i.appID) == nil && !store.taste.unwanted.contains(i.appID) && q.lets(i) }
        func known(_ e: [CatalogEntry]) -> [ShopItem] { e.filter { !$0.owned }.compactMap { $0.appID.flatMap { shop.items[$0] } } }
        return Self.rows(picks: known(store.picks), more: store.pickRows.map { ($0.title, known($0.entries)) },
                         kinds: kinds.map { (L("Mehr aus: \($0.title)"), shop.topics[$0.tag] ?? []) }, limit: 10, upTo: L("Für dich bis \(ShopHead.money(10))"), good: good, sort: q.sorted)
    }

    /// Rows with fewer than three games are left out; the cheap ones do not repeat the first row.
    static func rows(picks: [ShopItem], more: [(String, [ShopItem])], kinds: [(String, [ShopItem])], limit: Int, upTo: String, good: (ShopItem) -> Bool, sort: ([ShopItem]) -> [ShopItem]) -> [Row] {
        let first = Set(picks.map(\.appID)); var seen = first
        // By turns, so that no kind fills a row alone.
        let lists = more.map(\.1) + kinds.map(\.1)
        let pool = (0..<(lists.map(\.count).max() ?? 0)).flatMap { i in lists.compactMap { $0.indices.contains(i) ? $0[i] : nil } }.filter { seen.insert($0.appID).inserted }
        let sale = (picks + pool).filter { ($0.price?.discount ?? 0) > 0 }.sorted { ($0.price?.discount ?? 0) > ($1.price?.discount ?? 0) }
        let cheap = pool.filter { i in i.price.map { $0.cents > 0 && $0.cents <= limit * 100 } ?? false }
        let all = [(L("Für dich"), picks), (L("Für dich im Angebot"), sale), (upTo, cheap)] + more + kinds
        return all.map { Row(title: $0.0, items: Array(sort($0.1.filter(good)).prefix(24))) }.filter { $0.items.count >= 3 }
    }

    var body: some View {
        let rows = rows, ids = (store.picks + store.pickRows.flatMap(\.entries)).filter { !$0.owned }.compactMap(\.appID)
        VStack(alignment: .leading, spacing: 34) {
            if store.taste.isEmpty, store.picks.isEmpty {
                message(L("Sag Medium, was du gern spielst, dann stehen hier Spiele, die zu dir passen."), L("Fragen beantworten")) { nav.open(settings: .taste) }
            } else if rows.isEmpty, !ready { ShopGhosts(tall: true) }
            else if rows.isEmpty, nav.shopQuery.filters { message(L("Mit diesen Filtern gibt es nichts."), L("Filter zurücksetzen")) { nav.shopQuery = .init() } }
            else if rows.isEmpty { message(L("Der Shop ist gerade nicht erreichbar"), L("Erneut versuchen")) { ready = false; Task { await load(ids) } } }
            else {
                ForEach(rows) { r in PosterShelf(title: r.title, entries: r.items.map { $0.shopEntry(store) }) { nav.open($0) }.transition(.opacity) }
                Button("Geschmack ändern") { nav.open(settings: .taste) }.buttonStyle(SoftButtonStyle()).keyStop().padding(.horizontal, HomeLayout.margin)
            }
        }
        .task(id: ids) { await load(ids) }
    }
    private func load(_ ids: [Int]) async {
        await store.shop.load(ids)
        for k in kinds { await store.shop.load(topic: k.tag); if Task.isCancelled { return } }
        withAnimation(.smooth(duration: 0.25)) { ready = true }
    }
    private func message(_ text: String, _ button: String, _ act: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(text).font(.ui(17, .semibold)).fixedSize(horizontal: false, vertical: true)
            Button(button, action: act).buttonStyle(SoftButtonStyle()).keyStop()
        }
        .padding(.horizontal, HomeLayout.margin).padding(.vertical, 20)
    }
}

/// Where games will stand in a moment, so that a page never lies empty while a store answers. They breathe a little, with less motion they rest.
struct ShopGhosts: View {
    var tall = false
    @Environment(\.lessMotion) private var lessMotion
    @State private var dim = false
    var body: some View {
        Group {
            if tall {
                VStack(alignment: .leading, spacing: 34) {
                    ForEach(0..<2, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 16) {
                            bar(150, 18)
                            HStack(spacing: 18) { ForEach(0..<14, id: \.self) { _ in card(150, 225) } }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 380), spacing: 24, alignment: .top)], alignment: .leading, spacing: 28) {
                    ForEach(0..<12, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 9) { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.09)).aspectRatio(460 / 215, contentMode: .fit); bar(150, 12); bar(90, 10) }
                    }
                }
            }
        }
        .padding(.horizontal, HomeLayout.margin).opacity(dim ? 0.55 : 1)
        .onAppear { if !lessMotion { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { dim = true } } }
        .allowsHitTesting(false).accessibilityElement().accessibilityLabel("Wird geladen …")
    }
    private func card(_ w: CGFloat, _ h: CGFloat) -> some View { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.09)).frame(width: w, height: h) }
    private func bar(_ w: CGFloat, _ h: CGFloat) -> some View { RoundedRectangle(cornerRadius: h / 2.5, style: .continuous).fill(.white.opacity(0.09)).frame(width: w, height: h) }
}
