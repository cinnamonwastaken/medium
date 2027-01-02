import SwiftUI
import WebKit

/// What the shop adds to a cover: price and how well the game should run.
struct ShopTag: Hashable {
    var price: String
    var before: String?
    var discount = 0
    var level: RunRating.Level
    /// Not out yet, or free: neither can be bought.
    var soon = false, free = false
}

extension ShopItem {
    @MainActor func shopEntry(_ store: LibraryStore) -> CatalogEntry {
        var e = entry(store)
        e.tag = ShopTag(price: e.owned ? L("In deiner Sammlung") : priceText, before: e.owned ? nil : price?.before,
                        discount: e.owned ? 0 : price?.discount ?? 0, level: RunRating.quick(self), soon: comingSoon, free: isFree && price == nil)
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
                ShopHead().padding(.bottom, -12)
                if ShopHead.finds(nav) { ShopResults().transition(.opacity) } else { switch nav.shopPart {
                case .free: FreeGamesPart().transition(.opacity)
                case .forYou: ForYouPart().transition(.opacity)
                case .discover:
                    ShopFeatured().padding(.horizontal, HomeLayout.margin)
                    topics.padding(.horizontal, HomeLayout.margin)
                    if let topic { grid(topic) } else { ShopShelves(runsOnly: runsOnly) }
                } }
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
        } else if list == nil { ShopGhosts(tall: true) }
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
        // Its place stays free while Steam answers, so nothing below is pushed down.
        else if store.shop.lists.isEmpty, !store.shop.offline {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.07)).frame(height: 340).accessibilityHidden(true)
        }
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
            } else if shop.lists.isEmpty { ShopGhosts(tall: true) }
            ForEach(Kind.allCases.prefix(built), id: \.self) { Row(kind: $0, runsOnly: runsOnly).transition(.opacity) }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(200))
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
    /// The game somebody is about to buy; nil for any other page.
    var entry: CatalogEntry?

    init(_ e: CatalogEntry) { entry = e; address = URL(string: "https://store.steampowered.com/app/\(e.appID ?? 0)/?l=\(Preferences.steamLanguage)")! }
    init(_ v: WebVisit) { address = v.url; shopName = v.title }

    /// With a controller in hand.
    private var byPad: Bool { Couch.shared.on && ControllerMonitor.hasPad }
    @State private var page: ShopPage?
    @State private var parentHere = false
    @State private var asksToLeave = false
    /// As large as the window behind it allows.
    @State private var size = CGSize(width: 1120, height: 760)
    @State private var room = CGSize(width: 1180, height: 816)
    /// As large as Medium's own window.
    @AppStorage("shopFills") private var fills = false
    @State private var explains = false
    private func fit() { size = fills ? CGSize(width: max(room.width - 16, 900), height: max(room.height - 12, 560)) : CGSize(width: min(max(room.width - 60, 900), 1360), height: min(max(room.height - 56, 560), 940)) }

    var body: some View {
        if store.family.isOn, !parentHere {
            SheetFrame(L("Etwas kaufen"), subtitle: L("Dafür braucht es deine Eltern."), width: 460) { ParentGate { parentHere = true } }
        } else { shop }
    }

    /// Corners that match: the page and the cover are as round as the sheet minus the space between them.
    private static let gap: CGFloat = 14, inner: CGFloat = 14
    private var step: ShopStep { page?.step ?? .shop }
    /// Esc keeps the action it was given first, so the page is looked up when it is pressed.
    private final class Now { var page: ShopPage? }
    @State private var now = Now()
    private func leave() { if now.page?.step == .payment { asksToLeave = true } else { dismiss() } }

    private var shop: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 20) {
                if let entry { side(entry).frame(width: 190) }
                VStack(spacing: 12) {
                    bar
                    if let page { ShopWeb(pages: page.pages) { leave() }.overlay {
                        if page.waits {
                            ZStack { Color(red: 27 / 255, green: 40 / 255, blue: 56 / 255); VStack(spacing: 14) { ProgressView().controlSize(.regular); Text("Die Seite wird geladen …").font(.ui(15, .medium)).foregroundStyle(QuietStyle()) } }.transition(.opacity)
                        }
                    }
                    .animation(.smooth(duration: 0.25), value: page.waits)
                    .clipShape(RoundedRectangle(cornerRadius: Self.inner, style: .continuous)) }
                    if let problem = page?.problem { Label(problem, icon: "exclamationmark.triangle").foregroundStyle(.white) }
                }
            }
            if byPad {
                HStack(spacing: 30) {
                    PadHint(key: .stick, text: L("Zeiger bewegen")); PadHint(key: .confirm, text: L("Klicken")); PadHint(key: .back, text: L("Zurück")) { PadInput.shared.click($0) }; PadHint(key: .menu, text: L("Schließen")) { _ in leave() }
                    PadHint(key: .rightStick, text: L("Blättern"))
                }
            }
        }
        .font(.ui(14)).padding(Self.gap)
        .frame(width: size.width, height: size.height)
        .presentationBackground { SheetSurface() }
        .background { RoundSheet(radius: Self.inner + Self.gap) }
        .interactiveDismissDisabled(step == .payment)
        .holdsQuitting(step == .payment) { asksToLeave = true }
        .sheet(isPresented: $explains) { BuyingHelp() }
        .confirmationDialog("Beim Bezahlen schließen?", isPresented: $asksToLeave) {
            Button("Schließen", role: .destructive) { dismiss() }
            Button("Weiter bezahlen", role: .cancel) {}
        } message: { Text("Ist die Zahlung gerade unterwegs, geht sie vielleicht nicht durch.") }
        .onAppear {
            if let w = NSApp.windows.filter({ $0.isVisible && $0.sheetParent == nil && $0.canBecomeMain }).max(by: { $0.frame.width < $1.frame.width })?.contentLayoutRect.size {
                room = w; fit()
            }
            if page == nil { page = ShopPage(address); now.page = page }
        }
        .task(id: step) { await watch() }
        .onDisappear {
            page?.end()
            Task { await store.refreshSteam() }   // what was bought shows up at once
        }
    }

    private var bar: some View {
        HStack(spacing: 14) {
            button(L("Zurück"), "chevron.left") { page?.back() }.disabled(page?.canGoBack != true).opacity(page?.canGoBack == true ? 1 : 0.35)
            button(L("Neu laden"), "arrow.clockwise") { page?.pages.last?.reload() }
            HStack(spacing: 6) {
                Icon(page?.secure == true ? "lock.fill" : "lock.open").font(.system(size: 11)).foregroundStyle(.white).accessibilityHidden(true)
                Text(page?.host ?? "").lineLimit(1).truncationMode(.head).textSelection(.enabled)
            }
            if page?.loading == true { ProgressView().controlSize(.small) }
            Spacer()
            if entry == nil { Text("Du kaufst direkt bei \(shopName). Medium sieht deine Daten nicht.").foregroundStyle(QuietStyle()).lineLimit(1) }
            button(L("Im Browser öffnen"), "globe") { NSWorkspace.shared.open(address); if step != .payment { dismiss() } }
            button(fills ? L("Kleiner") : L("So groß wie Medium"), fills ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { fills.toggle(); fit() }
            Button("Schließen", action: leave).buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
        }
    }

    /// Medium's part: the game and how far the purchase is.
    private func side(_ entry: CatalogEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterArt(source: entry.art, name: entry.name).frame(width: 190, height: 285).clipShape(RoundedRectangle(cornerRadius: Self.inner, style: .continuous)).accessibilityHidden(true)
            Text(entry.name).font(.ui(19, .bold)).lineLimit(3).fixedSize(horizontal: false, vertical: true).padding(.top, 16).padding(.leading, 6).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 11) {
                ForEach(ShopStep.allCases, id: \.self) { s in
                    let now = s == step
                    HStack(spacing: 9) {
                        ZStack { if s < step || step == .done { Icon("checkmark").font(.system(size: 13)).transition(.opacity) } }.frame(width: 16)
                        Text(s.title).font(.ui(15, now ? .bold : .medium))
                    }
                    .foregroundStyle(.white).opacity(now ? 1 : s < step ? 0.7 : 0.42)
                    .accessibilityElement(children: .combine).accessibilityAddTraits(now ? .isSelected : [])
                }
            }
            .animation(.smooth(duration: 0.25), value: step).padding(.top, 18).padding(.leading, 6)
            Spacer(minLength: 16)
            if step == .done {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Das Spiel gehört jetzt dir.").foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    InstallButton(entry: owned(entry)) { dismiss() }
                }
                .padding([.leading, .bottom], 6)
                .transition(.opacity)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Du kaufst direkt bei Steam.\nMedium sieht keine Details.").font(.ui(13)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                    Button { explains = true } label: { Label("Wie funktioniert der Kauf?", icon: "questionmark.circle").font(.ui(13, .medium)) }.buttonStyle(WordButtonStyle())
                }
                .padding([.leading, .bottom], 6)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
    private func owned(_ e: CatalogEntry) -> CatalogEntry { e.appID.flatMap(store.steamApp).map(store.entry) ?? e }

    /// While somebody pays, Medium asks Steam now and then whether the game is theirs. The page itself is never read.
    private func watch() async {
        guard step == .payment, let id = entry?.appID, store.steamApp(id) == nil else { return }
        for _ in 0..<60 {
            guard (try? await Task.sleep(for: .seconds(15))) != nil else { return }
            await store.refreshSteam()
            if Task.isCancelled { return }
            if store.steamApp(id) != nil { page?.bought(); return }
        }
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Icon(symbol).font(.system(size: 14, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(title).help(title)
    }
}

private struct ShopWeb: NSViewRepresentable {
    /// The page, and above it the windows it opened.
    var pages: [WKWebView]
    var close: () -> Void
    final class Stack: NSView {
        override func layout() { super.layout(); for v in subviews { v.frame = bounds } }
    }
    func makeCoordinator() -> PadPointer { PadPointer(pages[0], close: close) }
    func makeNSView(context: Context) -> Stack {
        if Couch.shared.on { PadInput.shared.pointer = context.coordinator }
        let v = Stack(); show(v, context); return v
    }
    func updateNSView(_ v: Stack, context: Context) { show(v, context) }
    private func show(_ v: Stack, _ context: Context) {
        for old in v.subviews where !pages.contains(where: { $0 === old }) { old.removeFromSuperview() }
        for p in pages where p.superview !== v { p.frame = v.bounds; v.addSubview(p) }
        if let top = pages.last, context.coordinator.web !== top { context.coordinator.web = top; v.window?.makeFirstResponder(top) }
    }
    func sizeThatFits(_ p: ProposedViewSize, nsView: Stack, context: Context) -> CGSize? {
        guard let w = p.width, let h = p.height, w.isFinite, h.isFinite else { return nil }
        // Steam's pages are made for about 1000 points; in a narrower frame they stand a little smaller, like a browser's own zoom.
        let zoom = min(1, max(0.75, w / 1000)); for v in pages where abs(v.pageZoom - zoom) > 0.01 { v.pageZoom = zoom }
        return CGSize(width: w, height: h)
    }
    static func dismantleNSView(_ v: Stack, coordinator: PadPointer) { coordinator.end() }
}

@MainActor @Observable
final class ShopPage: NSObject, WKNavigationDelegate, WKUIDelegate {
    /// Kept between visits, so the user signs in once; apart from everything else on the Mac. Held as long as Medium runs:
    /// pages like PayPal's only remember somebody while their store is open.
    private static var kept: WKWebsiteDataStore?
    private static var data: WKWebsiteDataStore { if let kept { return kept }; let new = WKWebsiteDataStore(forIdentifier: storeID); kept = new; return new }
    static let storeID = UUID(uuidString: "6E1B5A0C-3B0E-4B53-9C44-2F0B7C1D5A11")!
    let web: WKWebView
    /// `web`, and above it the windows it opened: PayPal and banks ask in one and tell the page below how it went.
    private(set) var pages: [WKWebView] = []
    private(set) var host = ""
    private(set) var secure = false
    private(set) var canGoBack = false
    private(set) var loading = true
    private(set) var problem: String?
    private(set) var step = ShopStep.shop
    func bought() { step = .done }
    /// Nothing of the first page has come yet.
    private(set) var waits = true

    init(_ address: URL) {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = Self.data
        web = WKWebView(frame: .zero, configuration: c)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        pages = [web]
        Task { [web] in
            if ShopSignIn.isSteam(address) { await ShopSignIn.carry(into: Self.data.httpCookieStore) }
            web.load(URLRequest(url: address))
        }
    }

    static func forget() async { await data.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) }

    private func read() {
        guard let top = pages.last else { return }
        step = top === web ? .at(web.url, was: step) : .above(top.url, was: step)
        host = top.url?.host() ?? ""; secure = top.hasOnlySecureContent; canGoBack = top !== web || web.canGoBack; loading = top.isLoading
    }
    /// Back in a window that a page opened closes it in the end, as its own cross would.
    func back() { if let top = pages.last { if top.canGoBack { top.goBack() } else { shut(top) } } }
    private func shut(_ v: WKWebView) {
        guard let n = pages.firstIndex(where: { $0 === v }), n > 0 else { return }
        for gone in pages[n...] { gone.stopLoading(); gone.navigationDelegate = nil; gone.uiDelegate = nil }
        pages.removeSubrange(n...); problem = nil; read()
    }
    func end() { if pages.count > 1 { shut(pages[1]) }; web.stopLoading() }

    /// Payment leads to other sites (PayPal, banks), so any secure page may open; the address always shows.
    func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let s = a.request.url?.scheme else { return .cancel }
        return s == "https" || s == "about" ? .allow : .cancel
    }
    func webView(_ v: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { problem = nil; read(); loading = true }
    func webView(_ v: WKWebView, didCommit n: WKNavigation!) { waits = false; read() }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { read() }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: any Error) { failed(e) }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { failed(e) }
    private func failed(_ e: any Error) {
        read()
        if (e as NSError).code != NSURLErrorCancelled { waits = false }
        let c = (e as NSError).code
        if c != NSURLErrorCancelled, c != 102 { problem = L("Die Seite konnte nicht geladen werden.") }
    }
    func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // An empty address is normal: the page fills its window afterwards.
        guard pages.count < 5, ["https", "about", ""].contains(a.request.url?.scheme ?? "") else { return nil }
        let new = WKWebView(frame: v.bounds, configuration: c)
        new.pageZoom = v.pageZoom; new.navigationDelegate = self; new.uiDelegate = self
        pages.append(new); read()
        return new
    }
    func webViewDidClose(_ v: WKWebView) { shut(v) }
}

/// macOS rounds its sheets as it likes and takes no wish from SwiftUI, so the sheet's window is cut here: its corners can match what lies in it.
private struct RoundSheet: NSViewRepresentable {
    var radius: CGFloat

    final class Cut: NSView {
        var radius: CGFloat = 0
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window, w !== FullScreen.shared.window, let frame = w.contentView?.superview else { return }
            w.isOpaque = false; w.backgroundColor = .clear
            frame.wantsLayer = true
            frame.layer?.cornerRadius = radius; frame.layer?.cornerCurve = .continuous; frame.layer?.masksToBounds = true
            w.invalidateShadow()
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Cut { let v = Cut(); v.radius = radius; return v }
    func updateNSView(_ v: Cut, context: Context) {}
}
