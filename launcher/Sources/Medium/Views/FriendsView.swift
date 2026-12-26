import SwiftUI

/// Who is online on Steam and what they play.
struct FriendsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var signsIn = false
    @State private var chosen: SteamFriend?
    @State private var text = ""
    private var watch: FriendWatch { .shared }

    var body: some View {
        let shop = store.shop
        let list = text.isEmpty ? shop.friends : shop.friends.filter { $0.name.localizedCaseInsensitiveContains(text) || $0.game?.localizedCaseInsensitiveContains(text) == true }
        let rest = list.filter { !watch.favorites.contains($0.id) }
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                HStack(alignment: .center, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Freunde").font(.ui(30, .bold)).accessibilityAddTraits(.isHeader)
                        Text(store.hasSteamSignIn ? shop.friendsNote ?? summary : "").foregroundStyle(QuietStyle())
                    }
                    Spacer(minLength: 0)
                    if shop.friends.count > 8 || !text.isEmpty { PlainTextField(title: L("Suchen"), prompt: L("Freund oder Spiel"), text: $text).frame(width: 240) }
                    if !store.family.isOn { Button("Von einem Freund …", icon: "tray.and.arrow.down") { nav.receiving = true }.buttonStyle(SoftButtonStyle()).help("Eine Disc auspacken, die dir ein Freund geschickt hat") }
                }
                if !store.hasSteamSignIn {
                    VStack(spacing: 22) {
                        Text("Melde dich bei Steam an, dann siehst du hier, wer gerade spielt.").font(.ui(20, .bold)).multilineTextAlignment(.center)
                        Button("Mit Steam verbinden") { signsIn = true }.buttonStyle(PrimaryCapsuleButtonStyle())
                    }
                    .frame(maxWidth: .infinity).padding(.top, 76)
                } else if shop.friends.isEmpty, shop.friendsLoading {
                    ProgressView().controlSize(.small)
                } else if shop.friends.isEmpty, shop.friendsNote == nil {
                    Text("Hier stehen deine Freunde von Steam, sobald Steam sie schickt.").font(.ui(15)).foregroundStyle(QuietStyle())
                }
                if !text.isEmpty, list.isEmpty { Text("Niemand gefunden.").font(.ui(15)).foregroundStyle(QuietStyle()) }
                group(L("Favoriten"), list.filter { watch.favorites.contains($0.id) })
                group(L("Spielen gerade"), rest.filter { $0.presence == .playing })
                group(L("Online"), rest.filter { $0.presence == .online || $0.presence == .away })
                group(L("Offline"), rest.filter { $0.presence == .offline })
            }
            .font(.ui(14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeLayout.margin).padding(.top, 10).padding(.bottom, 50)
        }
        .scrollIndicators(.never).keyScrolls().softEdges(top: 64, bottom: 30)
        .sheet(isPresented: $signsIn) { SteamSignInSheet() }
        .sheet(item: $chosen) { FriendSheet(friend: $0) }
        // Fresh while the page is open.
        .task {
            while !Task.isCancelled {
                await shop.refreshFriends(store)
                do { try await Task.sleep(for: .seconds(75)) } catch { return }
            }
        }
    }

    private var summary: String {
        let on = store.shop.friends.count { $0.presence != .offline }
        return store.shop.friends.isEmpty ? "" : L("\(on) von \(store.shop.friends.count) online")
    }

    @ViewBuilder private func group(_ title: String, _ list: [SteamFriend]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                PartTitle(title: title, note: "\(list.count)")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 28, alignment: .leading)], alignment: .leading, spacing: 16) {
                    ForEach(list) { f in
                        Button { Haptics.tick(); chosen = f } label: { FriendRow(friend: f) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct FriendRow: View {
    var friend: SteamFriend

    var body: some View {
        HStack(spacing: 14) {
            FriendPicture(friend: friend)
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.name).font(.ui(15, .semibold))
                Text(friend.note).font(.ui(13)).foregroundStyle(QuietStyle())
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8).contentShape(Rectangle()).keyStop(corner: 12).padding(-8)
        .accessibilityElement(children: .combine)
    }
}
