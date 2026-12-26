import AVKit
import SwiftUI

// The parts every game page shares, whether the game is installed, owned or only in the shop.

/// "Will it run?" in one line; the pill beside it shows why.
struct RunLine: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int?
    var game: Game?
    @State private var rating: RunRating?
    @State private var open = false
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Icon(rating?.level.symbol ?? "ellipsis").foregroundStyle(.white).accessibilityHidden(true)
                Text(rating?.level.title ?? L("Medium schaut nach, wie gut es läuft …")).font(.ui(17, .bold))
                // One reason stands there anyway.
                if let rating, rating.reasons.count > 1 {
                    Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { open.toggle() } } label: {
                        HStack(spacing: 5) {
                            Text(open ? "Weniger" : "Warum?")
                            Icon("chevron.down").rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(SmallPillStyle())
                    .padding(.leading, 7)
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .frame(minHeight: 26)
            .contentTransition(.opacity)
            if let rating {
                ForEach(open ? rating.reasons : Array(rating.reasons.prefix(1)), id: \.self) {
                    Text($0).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity)
            }
        }
        .font(.ui(14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.smooth(duration: 0.25), value: rating)
        .task(id: "\(appID ?? 0) \(game?.id.uuidString ?? "") \(game?.analysis != nil)") { rating = await store.rating(appID: appID, game: game) }
    }
}

/// A small capsule for a detail beside a heading.
private struct SmallPillStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(12.5, .semibold))
            .padding(.leading, 11).padding(.trailing, 8).frame(height: 26)
            .keyStop()
            .background(.white.opacity(configuration.isPressed ? 0.26 : hovering ? 0.2 : 0.12), in: Capsule())
            .contentShape(Capsule())
            .onPointer { hovering = $0 }
            .animation(.smooth(duration: 0.15), value: hovering)
    }
}

extension RunRating.Level {
    /// Always next to a symbol and words.
    var color: Color {
        switch self {
        case .native, .proven, .good: .green
        case .likely: .mint
        case .unsure: .yellow
        case .no: .orange
        }
    }
}

/// Text on the left, facts in a quiet table on the right; one under the other in a narrow window.
struct AboutGame: View {
    var appID: Int?
    var game: Game?
    var text: String?
    var facts: [InfoItem]
    @Environment(LibraryStore.self) private var store
    @State private var item: ShopItem?
    @State private var width = PageSize.width

    var body: some View {
        let beside = width > 700
        let layout = beside ? AnyLayout(HStackLayout(alignment: .top, spacing: 64)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 28))
        layout {
            words.frame(maxWidth: .infinity, alignment: .leading)
            table.frame(width: beside ? 320 : nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: appID) {
            guard let appID else { return }
            item = store.shop.items[appID]
            let fresh = await store.shop.item(appID)
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { item = fresh } }
        }
    }

    private var rows: [InfoItem] {
        guard let f = item?.facts, f.reviews > 0 else { return facts }
        return [InfoItem(title: L("Bewertung"), symbol: "hand.thumbsup", value: L("\(f.percentPositive) % von \(f.reviews.formatted(.number.notation(.compactName)))"))] + facts
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 24) {
            RunLine(appID: appID, game: game)
            if let text, !text.isEmpty {
                Text(text).font(.ui(15)).lineSpacing(4).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var table: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, f in
                if i > 0 { Rectangle().fill(.white.opacity(0.1)).frame(height: 1) }
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(f.title).foregroundStyle(QuietStyle())
                    Spacer(minLength: 0)
                    if f.warns { Icon(f.symbol).foregroundStyle(.white).accessibilityHidden(true) }
                    Text(f.value).fontWeight(.semibold).multilineTextAlignment(.trailing).lineLimit(2)
                }
                .font(.ui(14)).padding(.vertical, 9)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A heading inside a game page, with a quiet button on the right when there is more.
struct PartTitle: View {
    var title: String
    var note = ""
    var more: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.ui(20, .bold)).accessibilityAddTraits(.isHeader)
            if !note.isEmpty { Text(note).font(.ui(14)).foregroundStyle(QuietStyle()) }
            Spacer(minLength: 12)
            if let more { Button(more, action: action).buttonStyle(QuietButtonStyle()) }
        }
    }
}

// MARK: - Pictures

/// Trailer and screenshots: one large picture, the others below it. A click on the large one fills the window.
struct MediaGallery: View {
    var media: ShopMedia
    @Environment(\.lessMotion) private var reduceMotion
    @State private var at = 0
    @State private var playing = false
    @State private var full = false
    @FocusState private var focused: Bool

    private struct Item: Identifiable, Hashable { var small: URL; var large: URL; var stream: URL?; var id: URL { stream ?? large } }
    private var items: [Item] {
        media.trailers.prefix(2).enumerated().map { i, t in
            // Steam's still of a trailer is small: a screenshot stands in for it.
            Item(small: t.still, large: media.shots.indices.contains(i) ? media.shots[i].full : t.still, stream: t.stream)
        } + media.shots.prefix(12).map { Item(small: $0.small, large: $0.full) }
    }

    var body: some View {
        let items = items
        if items.indices.contains(at) {
            VStack(spacing: 12) {
                stage(items[at], count: items.count)
                    .scaleEffect(focused && KeyInput.shared.leads && !KeyInput.shared.onControl && !playing ? 1.02 : 1).animation(reduceMotion ? nil : .smooth(duration: 0.2), value: focused)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(Array(items.enumerated()), id: \.element) { i, item in thumb(item, i).id(i) }
                        }
                        .padding(.vertical, 3)
                    }
                    .contentMargins(.horizontal, ShelfMetrics.margin, for: .scrollContent)
                    .scrollIndicators(.never)
                    .fadesAtSides()
                    .padding(.horizontal, -ShelfMetrics.margin)
                    .onChange(of: at) { withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo(at, anchor: .center) } }
                }
            }
            .keyRow($focused)
            .focusable().focusEffectDisabled().focused($focused)
            .onKeyPress(.leftArrow) { go(at - 1, items.count); return .handled }
            .onKeyPress(.rightArrow) { go(at + 1, items.count); return .handled }
            .onKeyPress(keys: [.space, .return], phases: .down) { _ in items[at].stream != nil ? (playing.toggle()) : (full = true); return .handled }
            .sheet(isPresented: $full) { FullPicture(urls: media.shots.map(\.full), start: items[at].large) }
        }
    }

    private func go(_ i: Int, _ count: Int) {
        guard (0..<count).contains(i), i != at else { return }
        Haptics.tick()
        withAnimation(.smooth(duration: 0.3)) { playing = false; at = i }
    }

    private func stage(_ item: Item, count: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Color.black.opacity(0.3)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                ZStack {
                    if playing, let stream = item.stream {
                        TrailerView(url: stream).transition(.opacity)
                    } else {
                        SteamArtImage(source: ArtSource(cover: item.large), size: .hero).id(item.large).transition(.opacity)
                            .onTapGesture { if item.stream != nil { withAnimation { playing = true } } else { full = true } }
                        if item.stream != nil {
                            Button { Haptics.thump(); withAnimation { playing = true } } label: {
                                Icon("play.fill").font(.system(size: 26)).foregroundStyle(.black)
                                    .offset(x: 2).frame(width: 72, height: 72).background(.white, in: Circle())
                            }
                            .buttonStyle(.plain).accessibilityLabel("Trailer abspielen")
                        }
                    }
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.12)).allowsHitTesting(false) }
    }

    private func thumb(_ item: Item, _ i: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Button { go(i, items.count) } label: {
            SteamArtImage(source: ArtSource(cover: item.small), size: .row)
                .frame(width: 128, height: 72)
                .overlay { if item.stream != nil { Icon("play.fill").foregroundStyle(.white).shadow(radius: 4) } }
                .clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(0.12)) }
                .opacity(i == at ? 1 : 0.45)
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel(item.stream != nil ? L("Trailer") : L("Bild \(i + 1)"))
    }
}

private struct TrailerView: NSViewRepresentable {
    var url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.controlsStyle = .inline
        v.showsFullScreenToggleButton = true
        v.videoGravity = .resizeAspect
        let p = AVPlayer(url: url)
        p.volume = 0.6
        v.player = p
        p.play()
        return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) {}
    static func dismantleNSView(_ v: AVPlayerView, coordinator: ()) { v.player?.pause(); v.player = nil }
}

/// One picture as large as the window allows; arrow keys go through the others.
private struct FullPicture: View {
    @Environment(\.dismiss) private var dismiss
    var urls: [URL]
    @State var start: URL
    @FocusState private var focused: Bool

    var body: some View {
        SteamArtImage(source: ArtSource(cover: start), size: .hero)
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(minWidth: 880, idealWidth: 1280, maxWidth: 1600)
            .overlay(alignment: .topTrailing) { ArtCircleButton(title: L("Schließen"), systemImage: "xmark") { dismiss() }.padding(14) }
            .onTapGesture { dismiss() }
            .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }
            .onKeyPress(.leftArrow) { step(-1) }.onKeyPress(.rightArrow) { step(1) }
            .onExitCommand { dismiss() }
    }

    private func step(_ by: Int) -> KeyPress.Result {
        if let i = urls.firstIndex(of: start), urls.indices.contains(i + by) { start = urls[i + by]; Haptics.tick() }
        return .handled
    }
}

// MARK: - Achievements

/// How far the user is, and the achievements themselves; all of them in a sheet.
struct AchievementsPart: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int
    @State private var list: [SteamAchievement] = []
    @State private var all = false

    var body: some View {
        let done = list.count { $0.isUnlocked }
        ZStack(alignment: .topLeading) {   // a Group without content would never start its task
            if !list.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    PartTitle(title: L("Erfolge"), note: done > 0 ? L("\(done) von \(list.count)") : L("\(list.count) zu holen"), more: L("Alle anzeigen")) { all = true }
                    if done > 0 { ProgressBar(fraction: Double(done) / Double(list.count), moving: false) }
                    let goals = store.goals(appID, list), next = SteamAchievement.easiest(list, without: goals)
                    if !goals.isEmpty { AchievementGroup(title: L("Deine Ziele"), items: goals, appID: appID) }
                    AchievementGroup(title: next.isEmpty ? nil : L("Als Nächstes am leichtesten"), items: next.isEmpty ? Array(list.prefix(6)) : next, appID: appID)
                }
                .transition(.opacity)
            }
        }
        .padding(.bottom, list.isEmpty ? -34 : 0)   // empty: no gap on the page
        .sheet(isPresented: $all) { AchievementsSheet(list: list, appID: appID) }
        .task(id: appID) {
            list = []
            let found = await store.achievementList(for: appID) ?? []
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { list = found } }
        }
    }
}

/// A few achievements under a small heading.
private struct AchievementGroup: View {
    var title: String?
    var items: [SteamAchievement]
    var appID: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.ui(14, .semibold)).foregroundStyle(QuietStyle()) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 28, alignment: .topLeading)], alignment: .leading, spacing: 16) {
                ForEach(items) { AchievementRow(item: $0, appID: appID) }
            }
        }
    }
}

extension SteamAchievement {
    /// Still locked, and most players have it. Secret ones say nothing about how to get them.
    static func easiest(_ list: [SteamAchievement], without goals: [SteamAchievement] = [], count: Int = 3) -> [SteamAchievement] {
        Array(list.filter { a in !a.isUnlocked && !a.hidden && !goals.contains { $0.id == a.id } }.sorted { $0.share > $1.share }.prefix(count))
    }
}

extension LibraryStore {
    /// The achievements the user picked for a game, as long as they are not done.
    func goals(_ appID: Int, _ list: [SteamAchievement]) -> [SteamAchievement] {
        let ids = games.first { $0.steamAppID == appID }?.goals ?? []
        return list.filter { ids.contains($0.id) && !$0.isUnlocked }
    }
}

struct AchievementRow: View {
    @Environment(LibraryStore.self) private var store
    var item: SteamAchievement
    /// Set where the user can make it a goal.
    var appID: Int?

    var body: some View {
        HStack(spacing: 14) {
            SteamArtImage(source: ArtSource(cover: item.isUnlocked ? item.icon : item.iconGray ?? item.icon), size: .row)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .opacity(item.isUnlocked ? 1 : 0.6)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.ui(14, .semibold)).foregroundStyle(.white.opacity(item.isUnlocked ? 1 : 0.8))
                Text(note).font(.ui(12.5)).foregroundStyle(QuietStyle())
            }
            .lineLimit(1)
            if !item.isUnlocked, let g = store.games.first(where: { $0.steamAppID == appID && appID != nil }) {
                let on = g.goals.contains(item.id)
                Spacer(minLength: 4)
                ArtCircleButton(title: on ? L("Kein Ziel mehr") : L("Als Ziel merken (bis zu drei)"), systemImage: on ? "flag.fill" : "flag") {
                    Haptics.tick(); withAnimation(.smooth(duration: 0.25)) { store.toggleGoal(item.id, in: g.id) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(item.detail)
        .accessibilityElement(children: .contain)
    }

    private var note: String {
        if let d = item.unlocked { return L("Geschafft am \(d.formatted(date: .abbreviated, time: .omitted))") }
        let share = (item.share / 100).formatted(.percent.precision(.fractionLength(item.share < 10 ? 1 : 0)))
        return item.hidden && !item.isUnlocked ? L("Geheim · \(share) haben ihn") : item.detail.isEmpty ? L("\(share) haben ihn") : item.detail
    }
}

struct AchievementsSheet: View {
    var list: [SteamAchievement]
    var appID: Int?

    var body: some View {
        SheetFrame(L("Erfolge"), subtitle: L("\(list.count { $0.isUnlocked }) von \(list.count)"), width: 720, height: 640) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 28), GridItem(.flexible())], alignment: .leading, spacing: 18) {
                ForEach(list) { AchievementRow(item: $0, appID: appID) }
            }
        }
    }
}

// MARK: - Friends and similar games

/// Friends who are in this game right now.
struct FriendsPart: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int
    @State private var chosen: SteamFriend?

    var body: some View {
        let here = store.shop.playing.filter { $0.gameID == appID }
        ZStack(alignment: .topLeading) {
            if !here.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    PartTitle(title: L("Freunde spielen das gerade"))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 28, alignment: .leading)], alignment: .leading, spacing: 14) {
                        ForEach(here) { f in Button { chosen = f } label: { FriendRow(friend: f) }.buttonStyle(.plain) }
                    }
                }
            }
        }
        .padding(.bottom, here.isEmpty ? -34 : 0)
        .sheet(item: $chosen) { FriendSheet(friend: $0) }
        .task(id: appID) { await store.shop.refreshFriends(store) }
    }
}

/// Games like this one, by what Steam's players say it is.
struct AlikePart: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var appID: Int
    @State private var alike: [CatalogEntry] = []

    var body: some View {
        ZStack(alignment: .topLeading) {
            if alike.count > 3 {
                PosterShelf(title: L("Ähnliche Spiele"), entries: alike) { nav.open($0) }
                    .padding(.horizontal, -ShelfMetrics.margin)
                    .transition(.opacity)
            }
        }
        .padding(.bottom, alike.count > 3 ? 0 : -34)
        .task(id: appID) {
            alike = []
            guard let item = await store.shop.item(appID) else { return }
            let found = await store.shop.alike(item).map { $0.shopEntry(store) }
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { alike = found } }
        }
    }
}
