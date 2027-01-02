import SwiftUI

/// "What fits tonight?": time, mood, who is there, and one answer.
struct PickOneSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @Environment(\.lessMotion) private var reduceMotion
    @State private var wish = PickOne()
    @State private var facts: [Int: GameFacts]?
    @State private var list: [PickOne.Choice] = []
    @State private var at = 0
    /// Friends who are online and picked to play along.
    @State private var crew: Set<SteamFriend.ID> = []
    @State private var asking = false
    /// How often the dice were thrown.
    @State private var throwsMade = 0
    @State private var seed = Int.random(in: 0..<100_000)

    private var chosen: SteamApp? { list.indices.contains(at) ? store.steamApp(list[at].appID) : nil }

    var body: some View {
        SheetFrame(L("Was passt heute?"), width: 560) {
            VStack(alignment: .leading, spacing: 16) {
                question(L("Zeit")) { ChoiceChips(selection: $wish.span, choices: PickOne.Span.allCases.map { ($0, $0.title) }) }
                question(L("Stimmung")) { ChoiceChips(selection: $wish.mood, choices: Taste.Mood.allCasesAnyFirst.map { ($0, $0.word) }) }
                if !online.isEmpty { question(L("Mit dabei")) { friends } }
                answer.frame(maxWidth: .infinity, minHeight: 216, alignment: .leading).padding(.top, 8)
            }
        } footer: {
            Button { another() } label: {
                HStack(spacing: 7) { Icon("dice").tumbles(throwsMade).accessibilityHidden(true); Text("Etwas anderes") }
            }
            .buttonStyle(SoftButtonStyle()).disabled(list.count < 2)
            if let app = chosen {
                Button(store.steamInstalled[app.appID] != nil ? L("Spielen") : L("Zum Spiel")) { take(app) }
                    .buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .task { facts = await store.pickFacts(); rank(); throwsMade += 1 }
        .task { await store.shop.refreshFriends(store) }
        .onChange(of: wish) { rank() }
        .task(id: crew) { await gather() }
    }

    private var online: [SteamFriend] { Array(store.shop.friends.filter { $0.presence != .offline }.prefix(5)) }

    private var friends: some View {
        HStack(spacing: 10) {
            ForEach(online) { f in
                let on = crew.contains(f.id)
                Button { Haptics.tick(); crew.formSymmetricDifference([f.id]) } label: {
                    FriendPicture(friend: f, size: 38).opacity(on || crew.isEmpty ? 1 : 0.45)
                        .overlay(alignment: .topTrailing) {
                            if on { Icon("checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(.white).background(.black, in: Circle()).offset(x: 5, y: -4) }
                        }
                        .keyStop(corner: 19, look: .grow)
                }
                .buttonStyle(.plain).help(f.name).accessibilityLabel(f.name).accessibilityAddTraits(on ? .isSelected : [])
            }
            if asking { ProgressView().controlSize(.small) }
        }
        .frame(height: 44)
    }

    /// Games everybody has. Someone who hides their games leaves nothing in common.
    private func gather() async {
        guard !crew.isEmpty else { if wish.shared != nil { wish.shared = nil }; return }
        asking = true
        defer { asking = false }
        var all = Set(store.steamCatalog.map(\.appID))
        for f in online where crew.contains(f.id) {
            let p = await store.profile(of: f)
            if Task.isCancelled { return }
            all.formIntersection((p?.games ?? []).map(\.appID))
        }
        wish.shared = all
    }

    private func question(_ title: String, @ViewBuilder _ choices: () -> some View) -> some View {
        HStack(spacing: 16) {
            Text(title).font(.ui(15, .semibold)).frame(width: 90, alignment: .leading)
            choices()
        }
    }

    @ViewBuilder private var answer: some View {
        if let app = chosen {
            HStack(spacing: 24) {
                PosterArt(source: ArtSource(appID: app.appID), name: app.name, size: .poster)
                    .frame(width: 144, height: 216)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text(app.name).font(.ui(24, .bold)).lineLimit(3)
                    Text(why(app)).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                }
            }
            .id(app.appID)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        } else if facts == nil {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
        } else {
            Text(wish.shared != nil ? L("Ihr habt kein Mehrspielerspiel, das alle besitzen. Oder jemand zeigt die eigenen Spiele nicht.") : store.steamCatalog.isEmpty ? L("Dafür braucht Medium deine Spiele von Steam.") : L("Steam antwortet gerade nicht. Versuch es gleich noch einmal."))
                .foregroundStyle(QuietStyle())
        }
    }

    private func why(_ app: SteamApp) -> String {
        var lines = [app.playtimeMinutes == 0 ? L("Noch nie gespielt") : L("\(playtimeText(app.playtimeMinutes)) gespielt")]
        if let f = facts?[app.appID], f.percentPositive > 0 { lines.append(L("\(f.percentPositive) % mögen es")) }
        lines.append(store.steamInstalled[app.appID] != nil ? L("Kann sofort losgehen") : L("Noch nicht installiert"))
        return lines.joined(separator: "\n")
    }

    private func rank() {
        guard let facts else { return }
        withAnimation(.smooth(duration: 0.3)) { list = wish.ranked(store.pickChoices.filter { c in !store.family.isOn || store.steamApp(c.appID).map { store.lock(store.entry($0)) == nil } == true }, facts: facts, seed: seed, stages: store.appStages); at = 0 }
    }

    /// The next best; after a dozen a new order.
    private func another() {
        Haptics.snap()
        throwsMade += 1
        guard at + 1 < min(list.count, 12) else { seed += 1; return rank() }
        withAnimation(.smooth(duration: 0.3)) { at += 1 }
    }

    private func take(_ app: SteamApp) {
        let entry = store.entry(app), ready = store.steamInstalled[app.appID] != nil
        dismiss()
        nav.open(entry)
        if ready { store.play(entry) }
    }
}

extension Taste.Mood {
    static var allCasesAnyFirst: [Taste.Mood] { [.any] + allCases.filter { $0 != .any } }
}
