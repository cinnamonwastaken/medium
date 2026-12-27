import SwiftUI
import WebKit

/// What the shop adds to a cover: price and how well the game should run.
struct ShopTag: Hashable {
    var price: String
    var before: String?
    var discount = 0
    var level: RunRating.Level
}

extension ShopItem {
    @MainActor func shopEntry(_ store: LibraryStore) -> CatalogEntry {
        var e = entry(store)
        e.tag = ShopTag(price: e.owned ? L("In deiner Sammlung") : priceText, before: e.owned ? nil : price?.before,
                        discount: e.owned ? 0 : price?.discount ?? 0, level: RunRating.quick(self))
        return e
    }
}

/// The shop: one large game, then Steam's lists as shelves, or one topic as a grid.
struct ShopView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var topic: Int?
    @State private var runsOnly = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                ChoiceChips(selection: Binding { nav.shopPart } set: { p in withAnimation(.smooth(duration: 0.3)) { nav.shopPart = p } }, choices: ShopPart.allCases.map { ($0, $0.title) })
                    .padding(.horizontal, HomeLayout.margin).padding(.bottom, -14)
                switch nav.shopPart {
                case .free: FreeGamesPart().transition(.opacity)
                case .search: ShopSearchPart().transition(.opacity)
                case .discover:
                    ShopFeatured().padding(.horizontal, HomeLayout.margin).arrive(0)
                    topics.padding(.horizontal, HomeLayout.margin).arrive(1)
                    if let topic { grid(topic) } else { ShopShelves(runsOnly: runsOnly) }
                }
            }
            .padding(.top, 14).padding(.bottom, 50)
        }
        .scrollIndicators(.never)
        .keyScrolls()
        .softEdges(top: 64, bottom: 30)
        .task {
            await store.shop.load(.top)
            await store.shop.load(.deals)
            await store.shop.load(.new)
            await store.shop.load(.soon)
            await store.shop.refreshWishes(store)
        }
        .task(id: topic) { if let topic { await store.shop.load(topic: topic) } }
    }

    private func entries(_ items: [ShopItem]?) -> [CatalogEntry] {
        (items ?? []).filter { !runsOnly || RunRating.quick($0) >= .good }.map { $0.shopEntry(store) }
    }

    private struct Topic: Identifiable { var id: Int; var title: String }

    private var topics: some View {
        let mine = store.taste.tags.sorted().compactMap { t in TasteTag.title(t).map { Topic(id: t, title: $0) } }
        let all = [Topic(id: 0, title: L("Alles"))] + mine.prefix(6) + Taste.Genre.allCases.compactMap { g in g.tags.first.map { Topic(id: $0, title: g.title) } }
            .filter { t in !mine.contains { $0.id == t.id } }
        return HStack(spacing: 20) {
            Choices(options: all, arrangement: .line, single: true, title: \.title) { ($0.id == 0 ? nil : $0.id) == topic } pick: { t, _ in
                withAnimation(.smooth(duration: 0.3)) { topic = t.id == 0 ? nil : t.id }
            }
            .mask {   // the row fades out where it goes on
                HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 36) }
                    .padding(.vertical, -10).padding(.leading, -10)   // room for the keys' panel
            }
            Button { Haptics.tick(); withAnimation(.smooth(duration: 0.3)) { runsOnly.toggle() } } label: {
                Label("Nur was läuft", icon: runsOnly ? "checkmark.circle.fill" : "circle")
            }
            .buttonStyle(QuietButtonStyle(chosen: runsOnly)).fixedSize().frame(height: 28)
            .help("Zeigt nur Spiele, die auf deinem Mac gut laufen sollten")
        }
    }

    @ViewBuilder private func grid(_ tag: Int) -> some View {
        let list = store.shop.topics[tag]
        if list == nil, store.shop.silent.contains(tag) {
            VStack(spacing: 16) {
                Text("Der Shop ist gerade nicht erreichbar").font(.ui(17, .semibold))
                Button("Erneut versuchen") { Task { await store.shop.load(topic: tag) } }.buttonStyle(SoftButtonStyle()).keyStop()
            }
            .frame(maxWidth: .infinity).padding(.vertical, 60)
        } else if list == nil { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 60) }
        ShopGrid(entries: entries(list)) { nav.open($0) }
    }
}

struct ShopGrid: View {
    var entries: [CatalogEntry]
    var open: (CatalogEntry) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 190), spacing: 20, alignment: .top)], alignment: .leading, spacing: 22) {
            ForEach(entries) { e in ShelfCover(entry: e, width: nil, isStop: true) { open(e) } }
        }
        .padding(.horizontal, HomeLayout.margin)
    }
}

/// Bestsellers and deals that run here and are not owned yet.
private struct ShopFeatured: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav

    var body: some View {
        var seen: Set<Int> = []
        let items = ((store.shop.lists[.top] ?? []) + (store.shop.lists[.deals] ?? []))
            .filter { RunRating.quick($0) >= .good && !$0.summary.isEmpty && store.steamApp($0.appID) == nil && seen.insert($0.appID).inserted }
        if !items.isEmpty { ShopHero(items: Array(items.prefix(6))) { nav.open($0) } }
    }
}

/// Built once the page has come in, one after another: all at once made it stutter. Each shelf works out its own
/// games, so the next one does not do the work of those above again.
private struct ShopShelves: View {
    @Environment(LibraryStore.self) private var store
    var runsOnly: Bool
    @State private var built = 0
    private enum Kind: CaseIterable { case wishes, deals, top, new, picks, soon }

    var body: some View {
        let shop = store.shop
        VStack(alignment: .leading, spacing: 34) {
            if shop.offline {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Der Shop ist gerade nicht erreichbar").font(.ui(20, .bold))
                    Text("Prüfe deine Internetverbindung und öffne die Seite noch einmal.").foregroundStyle(QuietStyle())
                }
                .font(.ui(14)).padding(.horizontal, HomeLayout.margin)
            } else if shop.lists.isEmpty {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 60)
            }
            ForEach(Kind.allCases.prefix(built), id: \.self) { Row(kind: $0, runsOnly: runsOnly).transition(.opacity) }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(380))
            for n in 1...Kind.allCases.count {
                withAnimation(.smooth(duration: 0.25)) { built = n }
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            }
        }
    }

    private struct Row: View {
        @Environment(LibraryStore.self) private var store
        @Environment(Navigation.self) private var nav
        var kind: Kind
        var runsOnly: Bool

        var body: some View {
            let shop = store.shop
            switch kind {
            case .wishes: shelf(L("Wunschliste im Angebot"), entries(shop.wished.filter { ($0.price?.discount ?? 0) > 0 }), all: { nav.go(.wishes) })
            case .deals: shelf(L("Im Angebot"), entries(shop.lists[.deals]))
            case .top: shelf(L("Gerade beliebt"), entries(shop.lists[.top]))
            case .new: shelf(L("Neu erschienen"), entries(shop.lists[.new]))
            case .picks: shelf(L("Für dich"), store.picks.filter { !$0.owned })
            case .soon: shelf(L("Erscheint bald"), entries(shop.lists[.soon]))
            }
        }

        private func entries(_ items: [ShopItem]?) -> [CatalogEntry] {
            (items ?? []).filter { !runsOnly || RunRating.quick($0) >= .good }.map { $0.shopEntry(store) }
        }

        private func shelf(_ title: String, _ list: [CatalogEntry], all: (() -> Void)? = nil) -> some View {
            PosterShelf(title: title, entries: list, all: all) { nav.open($0) }
        }
    }
}

/// One game across the page, another one every few seconds.
private struct ShopHero: View {
    var items: [ShopItem]
    var open: (CatalogEntry) -> Void
    @Environment(LibraryStore.self) private var store
    @State private var at = 0
    @State private var hovering = false
    @MotionAllowed private var motion: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            if let item = items.indices.contains(at) ? items[at] : items.first {
                HeroArt(source: ArtSource(appID: item.appID)).id(item.appID).transition(.opacity)
                LinearGradient(colors: [.black.opacity(0.82), .black.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 10) {
                    Text(item.name).font(.ui(34, .bold)).lineLimit(2).minimumScaleFactor(0.7)
                    Text(item.summary).font(.ui(14)).foregroundStyle(.white.opacity(0.8)).lineLimit(2).lineSpacing(2)
                    HStack(spacing: 16) {
                        Button("Ansehen") { Haptics.tick(); open(item.shopEntry(store)) }.buttonStyle(PrimaryCapsuleButtonStyle())
                        PriceText(tag: item.shopEntry(store).tag, size: 16)
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: 440, alignment: .leading)
                .padding(32)
                .id("text\(item.appID)").transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 340)
        .background(.white.opacity(0.05))
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.12)).allowsHitTesting(false) }
        .overlay(alignment: .bottomTrailing) { dots.padding(24) }
        .onPointer { hovering = $0 }
        .task(id: "\(items.count) \(hovering) \(motion) \(at)") {
            guard items.count > 1, motion, !hovering else { return }
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            show((at + 1) % items.count)
        }
    }

    private func show(_ i: Int) { withAnimation(.smooth(duration: 0.7)) { at = i } }

    private var dots: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { i in
                Button { Haptics.tick(); show(i) } label: {
                    Capsule().fill(.white.opacity(i == at ? 1 : 0.4)).frame(width: i == at ? 22 : 7, height: 7).frame(minWidth: 16, minHeight: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).accessibilityLabel(items[i].name)
            }
        }
    }
}

/// Steam's wide library picture; the shop's small one when there is none.
private struct HeroArt: View {
    var source: ArtSource
    @State private var image: NSImage?

    var body: some View {
        Color.clear
            // Clipping only hides what sticks out: it would still take the clicks of the row above.
            .overlay { if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false).transition(.opacity) } }
            .clipped()
            .task {
                let art = await SteamArt.assets(source)
                guard let found = await ArtworkCache.shared.first(of: art.hero + art.header, .hero), !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.4)) { image = found.image }
            }
    }
}

/// "−40 %  11,99 €", the old price crossed out.
struct PriceText: View {
    var tag: ShopTag?
    var size: CGFloat = 12

    var body: some View {
        if let tag {
            HStack(spacing: 6) {
                if tag.discount > 0 { Text(verbatim: "−\(tag.discount) %").fontWeight(.bold).foregroundStyle(.green) }
                if let b = tag.before, tag.discount > 0, size > 13 { Text(b).strikethrough().foregroundStyle(QuietStyle()) }
                Text(tag.price).foregroundStyle(size > 13 || tag.discount > 0 ? .white : .white.opacity(0.7))
            }
            .font(.ui(size, .semibold)).lineLimit(1)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Wish list

struct WishesView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @AppStorage(Preferences.Key.tellSales) private var tells = false
    @State private var refused = false
    @AppStorage("wishOrder") private var order = Order.deals

    private enum Order: String, CaseIterable {
        case deals, price, name, added
        var title: String {
            switch self { case .deals: L("Angebote zuerst"); case .price: L("Preis"); case .name: L("Name"); case .added: L("Zuletzt hinzugefügt") }
        }
    }

    private var sorted: [ShopItem] {
        let all = store.shop.wished
        return switch order {
        case .deals: all.sorted { ($0.price?.discount ?? 0) > ($1.price?.discount ?? 0) }
        case .price: all.sorted { ($0.price?.cents ?? (($0.isFree) ? 0 : .max)) < ($1.price?.cents ?? (($1.isFree) ? 0 : .max)) }
        case .name: all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .added: all
        }
    }

    private func wishSummary(_ wished: [ShopItem]) -> String {
        let sale = wished.count { ($0.price?.discount ?? 0) > 0 }
        return wished.count == 1 ? L("1 Spiel, \(sale) im Angebot") : L("\(wished.count) Spiele, \(sale) im Angebot")
    }

    var body: some View {
        let shop = store.shop
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Wunschliste").font(.ui(30, .bold)).accessibilityAddTraits(.isHeader)
                        Text(shop.wishNote ?? (shop.wished.isEmpty ? "" : wishSummary(shop.wished))).foregroundStyle(QuietStyle())
                    }
                    Spacer()
                    if shop.wishesLoading { ProgressView().controlSize(.small).padding(.top, 8) }
                    WordSwitch(title: L("Bei Angeboten Bescheid sagen"), isOn: Binding(get: { tells }, set: { on in
                        guard on else { tells = false; refused = false; return }
                        Task { tells = await Shop.askToTell(); refused = !tells }   // macOS asks here
                    }))
                    .padding(.top, 8)
                }
                .padding(.horizontal, HomeLayout.margin)
                if refused {
                    Callout(text: L("macOS lässt Mitteilungen von Medium nicht zu. Du änderst das in den Systemeinstellungen unter Mitteilungen."), symbol: "bell.slash", tint: .orange)
                        .padding(.horizontal, HomeLayout.margin)
                }
                if shop.wished.isEmpty, !shop.wishesLoading {
                    VStack(spacing: 12) {
                        Text("Noch keine Wünsche").font(.ui(20, .bold))
                        Text("Klick bei einem Spiel auf das Herz. Deine Wunschliste von Steam erscheint hier von selbst.").foregroundStyle(QuietStyle())
                        Button("Zum Shop") { nav.go(.shop) }.buttonStyle(PrimaryCapsuleButtonStyle()).padding(.top, 8)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 90)
                }
                if shop.wished.count > 3 {
                    ChoiceChips(selection: $order, choices: Order.allCases.map { ($0, $0.title) }).padding(.leading, HomeLayout.margin - 12)
                }
                ShopGrid(entries: sorted.map { $0.shopEntry(store) }) { nav.open($0) }
            }
            .font(.ui(14))
            .padding(.top, 10).padding(.bottom, 50)
        }
        .scrollIndicators(.never).keyScrolls().softEdges(top: 64, bottom: 30)
        .task { await shop.refreshWishes(store) }
    }
}

struct WishButton: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int
    @State private var asking = false
    @State private var failed = false

    var body: some View {
        let shop = store.shop, onSteam = shop.fromSteam.contains(appID), on = shop.isWished(appID)
        ArtCircleButton(title: on ? L("Von der Wunschliste nehmen") : L("Auf die Wunschliste"), systemImage: on ? "heart.fill" : "heart",
                        help: onSteam ? L("Steht auf deiner Wunschliste bei Steam") : nil) {
            Haptics.tick()
            if onSteam { asking = true } else { shop.toggleWish(appID); if !on { Lifts.shared.lift(ArtSource(appID: appID)) } }
        }
        .confirmationDialog("Auch von deiner Wunschliste bei Steam nehmen?", isPresented: $asking) {
            Button("Entfernen", role: .destructive) { Task { failed = !(await shop.removeSteamWish(appID, store)) } }
        } message: { Text("Das Spiel steht auf der Liste deines Steam-Kontos.") }
        .alert("Steam hat das nicht zugelassen", isPresented: $failed) {
            Button("Auf Steam öffnen") { Links.open(URL(string: "https://store.steampowered.com/app/\(appID)/")!, "Steam") }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Auf der Seite des Spiels bei Steam kannst du es selbst entfernen.") }
    }
}

// MARK: - Buying

/// Steam's own shop page inside Medium. The user signs in and pays there; Medium reads nothing of it.
struct SteamShopSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var address: URL
    var shopName = "Steam"

    init(appID: Int, name: String) { address = URL(string: "https://store.steampowered.com/app/\(appID)/?l=\(Preferences.steamLanguage)")! }
    init(_ v: WebVisit) { address = v.url; shopName = v.title }

    /// With a controller in hand.
    private var byPad: Bool { Couch.shared.on && ControllerMonitor.hasPad }
    @State private var page: ShopPage?

    @State private var parentHere = false

    var body: some View {
        if store.family.isOn, !parentHere {
            SheetFrame(L("Etwas kaufen"), subtitle: L("Dafür braucht es deine Eltern."), width: 460) { ParentGate { parentHere = true } }
        } else { shop }
    }

    private var shop: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                button(L("Zurück"), "chevron.left") { page?.web.goBack() }.disabled(page?.canGoBack != true)
                button(L("Neu laden"), "arrow.clockwise") { page?.web.reload() }
                HStack(spacing: 6) {
                    Icon(page?.secure == true ? "lock.fill" : "lock.open").font(.system(size: 11)).foregroundStyle(.white).accessibilityHidden(true)
                    Text(page?.host ?? "").textSelection(.enabled)
                }
                if page?.loading == true { ProgressView().controlSize(.small) }
                Spacer()
                Text("Du kaufst direkt bei \(shopName). Medium sieht deine Daten nicht.").foregroundStyle(QuietStyle()).lineLimit(1)
                Button("Fertig") { dismiss() }.buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
            }
            if let page { ShopWeb(web: page.web) { dismiss() }.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
            if byPad {
                HStack(spacing: 30) {
                    PadHint(key: .stick, text: L("Zeiger bewegen")); PadHint(key: .confirm, text: L("Klicken")); PadHint(key: .back, text: L("Zurück")) { PadInput.shared.click($0) }; PadHint(key: .menu, text: L("Schließen")) { _ in dismiss() }
                    PadHint(key: .rightStick, text: L("Blättern"))
                }
            }
            if let problem = page?.problem { Label(problem, icon: "exclamationmark.triangle").foregroundStyle(.white) }
        }
        .font(.ui(14)).padding(18)
        .frame(minWidth: 1000, idealWidth: 1120, minHeight: 600, idealHeight: 760)
        .onAppear { if page == nil { page = ShopPage(address) } }
        .onDisappear {
            page?.web.stopLoading()
            Task { await store.refreshSteam() }   // what was bought shows up at once
        }
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Icon(symbol).font(.system(size: 14, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(title).help(title)
    }
}

private struct ShopWeb: NSViewRepresentable {
    var web: WKWebView
    var close: () -> Void
    func makeCoordinator() -> PadPointer { PadPointer(web, close: close) }
    func makeNSView(context: Context) -> WKWebView {
        if Couch.shared.on { PadInput.shared.pointer = context.coordinator }
        return web
    }
    func updateNSView(_ v: WKWebView, context: Context) {}
    static func dismantleNSView(_ v: WKWebView, coordinator: PadPointer) { coordinator.end() }
}

@MainActor @Observable
final class ShopPage: NSObject, WKNavigationDelegate, WKUIDelegate {
    /// Kept between visits, so the user signs in once; apart from everything else on the Mac.
    static let storeID = UUID(uuidString: "6E1B5A0C-3B0E-4B53-9C44-2F0B7C1D5A11")!
    let web: WKWebView
    private(set) var host = ""
    private(set) var secure = false
    private(set) var canGoBack = false
    private(set) var loading = true
    private(set) var problem: String?

    init(_ address: URL) {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = WKWebsiteDataStore(forIdentifier: Self.storeID)
        web = WKWebView(frame: .zero, configuration: c)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.load(URLRequest(url: address))
    }

    static func forget() async { try? await WKWebsiteDataStore.remove(forIdentifier: storeID) }

    private func read() {
        host = web.url?.host() ?? ""; secure = web.hasOnlySecureContent; canGoBack = web.canGoBack; loading = web.isLoading
    }

    /// Payment leads to other sites (PayPal, banks), so any secure page may open; the address always shows.
    func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let s = a.request.url?.scheme else { return .cancel }
        return s == "https" || s == "about" ? .allow : .cancel
    }
    func webView(_ v: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { problem = nil; read(); loading = true }
    func webView(_ v: WKWebView, didCommit n: WKNavigation!) { read() }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { read() }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: any Error) { failed(e) }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { failed(e) }
    private func failed(_ e: any Error) {
        read()
        let c = (e as NSError).code
        if c != NSURLErrorCancelled, c != 102 { problem = L("Die Seite konnte nicht geladen werden.") }
    }
    func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if a.request.url?.scheme == "https" { v.load(a.request) }
        return nil
    }
}
