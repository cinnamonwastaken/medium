import AppKit
import SwiftUI

/// A friend: what they play, what you both have, and how you compare.
struct FriendSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    var friend: SteamFriend
    @State private var profile: FriendProfile?
    @State private var loaded = false
    @State private var shared: [FriendProfile.Shared] = []
    @State private var all = false
    @State private var comparing: FriendProfile.Shared?
    @State private var inviting = false
    /// The compared game is not one for a single player.
    @State private var several = false
    @State private var refused = false

    var body: some View {
        SheetFrame(comparing?.name ?? friend.name, subtitle: comparing.map { _ in inviting ? L("Zusammen mit \(friend.name) spielen") : L("Du und \(friend.name)") } ?? friend.note, width: 760, height: 680, showsFooter: comparing != nil || !store.family.isOn) {
            if let c = comparing, inviting {
                InviteView(friend: friend, game: c) { dismiss() }.transition(.opacity)
            } else if let c = comparing {
                Comparison(friend: friend, game: c).transition(.opacity)
            } else {
                head
                keep
                if !loaded {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 40)
                } else if let games = profile?.games, !games.isEmpty {
                    let recent = games.filter { ($0.recentMinutes ?? 0) > 0 }.sorted { $0.recentMinutes ?? 0 > $1.recentMinutes ?? 0 }
                    row(recent.isEmpty ? L("Am meisten gespielt") : L("In den letzten zwei Wochen"), Array((recent.isEmpty ? games : recent).prefix(5)), recent: !recent.isEmpty)
                    together
                } else if profile == nil {
                    Text("Steam gibt das Profil gerade nicht heraus.").foregroundStyle(QuietStyle())
                } else {
                    Text("\(friend.name) zeigt die eigenen Spiele nicht.").foregroundStyle(QuietStyle())
                }
            }
        } footer: {
            if let c = comparing {
                Button(inviting ? c.name : friend.name, icon: "chevron.left") { withAnimation(.smooth(duration: 0.25)) { if inviting { inviting = false } else { comparing = nil } } }.buttonStyle(SoftButtonStyle())
                if !inviting, several, !store.family.isOn {
                    Button("Zusammen spielen", icon: "person.2") { withAnimation(.smooth(duration: 0.25)) { inviting = true } }.buttonStyle(PrimaryCapsuleButtonStyle())
                }
            } else if !store.family.isOn {   // both open the web
                Button("Nachricht auf Steam", icon: "arrow.up.forward") {
                    if let u = URL(string: "https://steamcommunity.com/chat/friend/\(friend.id)") { leave(to: u) }
                }
                .buttonStyle(SoftButtonStyle()).help("Öffnet Steam im Browser")
                Button("Profil auf Steam", icon: "arrow.up.forward") {
                    if let u = URL(string: "https://steamcommunity.com/profiles/\(friend.id)") { leave(to: u) }
                }
                .buttonStyle(SoftButtonStyle()).help("Öffnet Steam im Browser")
            }
        }
        .environment(\.sheetBack, comparing == nil ? nil : { withAnimation(.smooth(duration: 0.25)) { if inviting { inviting = false } else { comparing = nil } } })
        .task(id: comparing) {
            several = false
            guard let c = comparing, let i = await store.shop.item(c.appID), !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.2)) { several = i.facts.isForSeveral }
        }
        .task {
            let found = await store.profile(of: friend)
            withAnimation(.smooth(duration: 0.3)) {
                profile = found; loaded = true
                shared = FriendProfile.shared(store.steamOwned + store.steamFamily, found?.games ?? [])
            }
        }
    }

    /// A window shows one sheet at a time: inside Medium the web page waits until this one is gone.
    private func leave(to u: URL) {
        guard Couch.shared.on else { return Links.open(u, "Steam") }
        dismiss()
        Task { try? await Task.sleep(for: .milliseconds(500)); Links.open(u, "Steam") }
    }

    /// On top of the list, and a message when they play.
    private var keep: some View {
        let w = FriendWatch.shared, on = w.watched.contains(friend.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 26) {
                WordSwitch(title: L("Favorit"), isOn: Binding { w.favorites.contains(friend.id) } set: { _ in w.toggleFavorite(friend.id) })
                WordSwitch(title: L("Bescheid sagen, wenn \(friend.name) spielt"), isOn: Binding { on } set: { new in
                    w.toggleWatched(friend.id)
                    if new { Task { refused = !(await Notices.allow()) } }
                })
            }
            if refused { Text("macOS lässt Mitteilungen von Medium nicht zu. Du änderst das in den Systemeinstellungen unter Mitteilungen.").font(.ui(13)).foregroundStyle(QuietStyle()) }
        }
    }

    private var head: some View {
        HStack(spacing: 22) {
            FriendPicture(friend: friend, size: 84)
            HStack(alignment: .top, spacing: 34) {
                if let l = profile?.level { fact("\(l)", L("Level")) }
                if let g = profile?.games {
                    fact(g.count.formatted(), g.count == 1 ? L("Spiel") : L("Spiele"))
                    let hours = g.reduce(0) { $0 + $1.playtimeMinutes } / 60
                    fact(hours.formatted(), hours == 1 ? L("Stunde") : L("Stunden"))
                }
                if !shared.isEmpty { fact(shared.count.formatted(), L("Gemeinsam")) }
            }
            Spacer(minLength: 0)
            if store.canJoin(friend), !store.family.isOn {
                Button("Mitspielen", icon: "play.fill") { Task { await store.join(friend) }; dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle())
            } else if let id = friend.gameID {
                Button("Spiel ansehen", icon: "gamecontroller") { go(id) }.buttonStyle(PrimaryCapsuleButtonStyle())
            }
        }
    }

    private func fact(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.ui(24, .bold)).monospacedDigit()
            Text(title).font(.ui(13)).foregroundStyle(QuietStyle())
        }
        .lineLimit(1).fixedSize().accessibilityElement(children: .combine)
    }

    private func row(_ title: String, _ games: [SteamApp], recent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            PartTitle(title: title)
            HStack(alignment: .top, spacing: 16) {
                ForEach(games) { g in
                    Button { go(g.appID) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            PosterArt(source: ArtSource(appID: g.appID), name: g.name).aspectRatio(2 / 3, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text(playtimeText(recent ? g.recentMinutes ?? 0 : g.playtimeMinutes)).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(1)
                        }
                        .keyStop(corner: 10, look: .grow)
                    }
                    .buttonStyle(.plain).help(g.name).accessibilityLabel(g.name)
                }
                ForEach(games.count..<max(5, games.count), id: \.self) { _ in Color.clear.frame(height: 1) }
            }
        }
    }

    @ViewBuilder private var together: some View {
        if shared.isEmpty {
            Text("Ihr habt noch kein Spiel gemeinsam.").foregroundStyle(QuietStyle())
        } else {
            VStack(alignment: .leading, spacing: 6) {
                PartTitle(title: L("Gemeinsame Spiele"), more: shared.count > 8 ? all ? L("Weniger") : L("Alle anzeigen") : nil) { withAnimation(.smooth(duration: 0.3)) { all.toggle() } }
                HStack(spacing: 14) {
                    Spacer()
                    Text("Du").frame(width: 92, alignment: .trailing)
                    Text(friend.name).lineLimit(1).frame(width: 92, alignment: .trailing)
                    Color.clear.frame(width: 14, height: 1)
                }
                .font(.ui(13)).foregroundStyle(QuietStyle())
                LazyVStack(spacing: 0) {
                    ForEach(all ? shared : Array(shared.prefix(8))) { g in
                        Button { withAnimation(.smooth(duration: 0.25)) { comparing = g } } label: { SharedRow(game: g) }
                            .buttonStyle(.plain).help(L("Erfolge vergleichen"))
                    }
                }
            }
        }
    }

    private func go(_ id: Int) { dismiss(); nav.open(steam: id) }
}

private struct SharedRow: View {
    var game: FriendProfile.Shared

    var body: some View {
        HStack(spacing: 14) {
            SteamArtImage(source: ArtSource(appID: game.appID)).frame(width: 74, height: 35).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text(game.name).font(.ui(14, .semibold)).lineLimit(1)
            Spacer(minLength: 0)
            time(game.mine, leads: game.mine > game.theirs)
            time(game.theirs, leads: game.theirs > game.mine)
            Icon("chevron.right").font(.system(size: 11)).foregroundStyle(QuietStyle()).frame(width: 14)
        }
        .padding(.vertical, 7).padding(.horizontal, 10)
        .contentShape(Rectangle()).keyStop(corner: 10).padding(.horizontal, -10)
        .accessibilityElement(children: .combine)
    }

    /// Whoever played more stands out.
    private func time(_ minutes: Int, leads: Bool) -> some View {
        Text(minutes > 0 ? playtimeText(minutes) : "–").font(.ui(14, leads ? .bold : .regular)).monospacedDigit()
            .foregroundStyle(.white.opacity(leads ? 1 : 0.6)).lineLimit(1).minimumScaleFactor(0.8).frame(width: 92, alignment: .trailing)
    }
}

/// One game, both players: hours, then every achievement with a mark for each.
private struct Comparison: View {
    @Environment(LibraryStore.self) private var store
    var friend: SteamFriend
    var game: FriendProfile.Shared
    @State private var list: [ComparedAchievement]?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(spacing: 12) {
                bar(L("Du"), Double(game.mine), playtimeText(game.mine), of: Double(max(game.mine, game.theirs, 1)))
                bar(friend.name, Double(game.theirs), playtimeText(game.theirs), of: Double(max(game.mine, game.theirs, 1)))
            }
            if !loaded {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            } else if let list, !list.isEmpty {
                let mine = list.count { $0.mine }, theirs = list.count { $0.theirs }
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text("Erfolge").font(.ui(20, .bold)).accessibilityAddTraits(.isHeader)
                        Spacer()
                        head(L("Du"), mine, list.count); head(friend.name, theirs, list.count)
                    }
                    LazyVStack(spacing: 14) {
                        ForEach(list) { a in
                            HStack(spacing: 0) {
                                AchievementRow(item: show(a.item))
                                mark(a.mine); mark(a.theirs)
                            }
                        }
                    }
                }
            } else {
                Text(list == nil ? "Steam gibt die Erfolge gerade nicht heraus." : "Dieses Spiel hat keine Erfolge.").foregroundStyle(QuietStyle())
            }
        }
        .task {
            let found = await store.compareAchievements(friend, appID: game.appID)
            withAnimation(.smooth(duration: 0.3)) { list = found; loaded = true }
        }
    }

    /// Neutral: the marks at the end say who has it.
    private func show(_ a: SteamAchievement) -> SteamAchievement { var a = a; a.unlocked = nil; a.isUnlocked = true; return a }

    private func head(_ name: String, _ n: Int, _ of: Int) -> some View {
        VStack(alignment: .center, spacing: 1) {
            Text(name).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(1)
            Text("\(n)/\(of)").font(.ui(14, .bold)).monospacedDigit()
        }
        .frame(width: 84)
    }

    private func mark(_ on: Bool) -> some View {
        Icon(on ? "checkmark" : "circle").font(.system(size: on ? 16 : 9, weight: .bold)).foregroundStyle(.white.opacity(on ? 1 : 0.25)).frame(width: 84)
            .accessibilityLabel(on ? L("Geschafft") : L("Fehlt noch"))
    }

    private func bar(_ name: String, _ value: Double, _ text: String, of most: Double) -> some View {
        HStack(spacing: 14) {
            Text(name).font(.ui(14, .semibold)).lineLimit(1).frame(width: 120, alignment: .leading)
            ProgressBar(fraction: value / most, moving: value == most)
            Text(value > 0 ? text : "–").monospacedDigit().lineLimit(1).frame(width: 92, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

struct FriendPicture: View {
    var friend: SteamFriend
    var size: CGFloat = 44

    var body: some View {
        SteamArtImage(source: ArtSource(cover: friend.avatar), size: size > 60 ? .poster : .row)
            .overlay {   // no picture: the first letter
                if friend.avatar == nil { Text(friend.name.prefix(1).uppercased()).font(.ui(size * 0.42, .bold)).foregroundStyle(.white.opacity(0.8)) }
            }
            .frame(width: size, height: size).clipShape(Circle())
            .opacity(friend.presence == .offline ? 0.6 : 1)
            .overlay(alignment: .bottomTrailing) {
                if friend.presence != .offline {
                    Circle().fill(friend.presence == .playing ? .green : friend.presence == .online ? .blue : .yellow)
                        .frame(width: size * 0.24, height: size * 0.24).padding(size * 0.01)
                }
            }
            .accessibilityHidden(true)
    }
}

extension SteamFriend {
    var note: String {
        switch presence {
        case .playing: game ?? L("Spielt gerade")
        case .online: L("Online")
        case .away: L("Abwesend")
        case .offline: lastSeen.map { L("Zuletzt \($0.formatted(.relative(presentation: .named)))") } ?? L("Offline")
        }
    }
}
