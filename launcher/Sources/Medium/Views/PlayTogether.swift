import AppKit
import SwiftUI

extension SteamWebAPI {
    /// A line in Steam's chat. Works only with the QR sign-in.
    static func say(_ text: String, to friend: String, marked: Bool = false, _ cred: Credential) async throws {
        var v = ["steamid": friend, "chat_entry_type": "1", "message": text]
        if marked { v["contains_bbcode"] = "true" }
        try await post("IFriendMessagesService/SendMessage/v1", v, cred)
    }

    /// What Steam's own window sends when it invites into a round: the friend's Steam makes a button to join of it.
    static func invitation(app: Int, lobby: String) -> String { "[lobbyinvite appid=\(app) lobbyid=\(lobby)][/lobbyinvite]" }

    /// Changes something in the account.
    static func post(_ method: String, _ values: [String: String], _ cred: Credential) async throws {
        guard case .accessToken(let t) = cred, var c = URLComponents(string: "https://api.steampowered.com/\(method)/") else { throw SteamError.http(401) }
        c.queryItems = [.init(name: "access_token", value: t)]
        var body = URLComponents()
        body.queryItems = values.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) }
        guard let url = c.url else { throw SteamError.http(0) }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data((body.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (_, r) = try await privateSession.data(for: req)
        let h = r as? HTTPURLResponse
        // Steam says 200 also when it refuses; the result stands in a header.
        guard h?.statusCode == 200, h?.value(forHTTPHeaderField: "x-eresult").map({ $0 == "1" }) ?? true else { throw SteamError.http(h?.statusCode ?? 0) }
    }
}

extension GameFacts {
    /// Steam's categories for playing with others.
    var isForSeveral: Bool { !Set(players).isDisjoint(with: [1, 9, 20, 24, 27, 36, 37, 38, 39, 44, 47, 48, 49]) }
}

extension LibraryStore {
    /// Playing it with others makes sense and friends can be asked through Steam.
    func canInvite(to g: Game) -> Bool {
        guard let id = g.steamAppID else { return false }
        return (shop.items[id]?.facts ?? ownFacts[id])?.isForSeveral == true
    }

    /// A line in the chat, and a button to join when the game has opened a round that Steam knows of.
    /// Steam's own window for this can only be drawn by its overlay, which does not work with DXMT.
    func invite(_ f: SteamFriend, app: Int, text: String) async throws {
        guard let cred = await steamCredential() else { throw SteamError.http(401) }
        try await SteamWebAPI.say(text, to: f.id, cred)
        guard let me = try? await SteamWebAPI.parseLinkDetails(SteamWebAPI.call("IPlayerService/GetPlayerLinkDetails/v1", cred, ["steamids[0]": steamID])).first,
              me.gameID == app, let lobby = me.lobby else { return }
        try? await SteamWebAPI.say(SteamWebAPI.invitation(app: app, lobby: lobby), to: f.id, marked: true, cred)
    }

    /// Where the friend's round can be joined: the game is installed here and Steam shows an open lobby.
    func canJoin(_ f: SteamFriend) -> Bool { f.lobby != nil && f.gameID.map { steamInstalled[$0] != nil } == true }

    func join(_ f: SteamFriend) async {
        guard let lobby = f.lobby, let app = f.gameID, let b = steamBottle(for: app) else { return }
        await openSteamURL("steam://joinlobby/\(app)/\(lobby)/\(f.id)", in: b)
    }

    private func steamBottle(for app: Int) -> Bottle? {
        steamInstalled[app].flatMap { bottle($0.bottleID) } ?? games.first { $0.steamAppID == app }.flatMap { bottle($0.bottleID) } ?? bottles.first { SteamLocal.hasSteam($0) }
    }
}

/// Asks a friend to play: one line, ready to send.
struct InviteView: View {
    @Environment(LibraryStore.self) private var store
    var friend: SteamFriend
    var game: FriendProfile.Shared
    var done: () -> Void
    enum Stage { case writing, sending, sent, copied }
    @State private var stage = Stage.writing
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 26) {
            HStack(spacing: 26) {
                FriendPicture(friend: friend, size: 92)
                PosterArt(source: ArtSource(appID: game.appID), name: game.name).frame(width: 120, height: 180).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            switch stage {
            case .writing, .sending:
                TextField("Nachricht", text: $text).textFieldStyle(.plain).font(.ui(19, .medium)).multilineTextAlignment(.center)
                    .focused($typing).onSubmit { Task { await send() } }
                    .padding(.vertical, 14).padding(.horizontal, 20).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button(stage == .sending ? L("Wird gesendet …") : L("An \(friend.name) senden")) { Task { await send() } }
                    .buttonStyle(PrimaryCapsuleButtonStyle()).disabled(stage == .sending || trimmed.isEmpty)
            case .sent, .copied:
                VStack(spacing: 6) {
                    Text(stage == .sent ? L("Gesendet") : L("Einladung kopiert")).font(.ui(24, .bold))
                    if stage == .copied { Text("Füge sie im Chat ein, der sich gerade geöffnet hat.").foregroundStyle(QuietStyle()) }
                }
                if let app = store.steamApp(game.appID), store.steamInstalled[game.appID] != nil {
                    Button("Schon mal starten", icon: "play.fill") { store.play(store.entry(app)); done() }.buttonStyle(PrimaryCapsuleButtonStyle())
                }
            }
        }
        .frame(maxWidth: 440).frame(maxWidth: .infinity).padding(.top, 20)
        .onAppear { text = L("Lust auf \(game.name)? Ich bin dabei."); typing = true }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send() async {
        guard stage == .writing, !trimmed.isEmpty else { return }
        stage = .sending
        do {
            try await store.invite(friend, app: game.appID, text: trimmed)
            Haptics.thump()
            withAnimation(.smooth(duration: 0.3)) { stage = .sent }
        } catch {
            // Steam refused or is away: the text goes along by hand.
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(trimmed, forType: .string)
            if let u = URL(string: "https://steamcommunity.com/chat/friend/\(friend.id)") {
                if Couch.shared.on { done(); try? await Task.sleep(for: .milliseconds(500)); Links.open(u, "Steam"); return }
                Links.open(u, "Steam")
            }
            withAnimation(.smooth(duration: 0.3)) { stage = .copied }
        }
    }
}

/// Friends in the menu over the game: chosen first, then one press invites them all.
struct QuickFriends: View {
    @Environment(LibraryStore.self) private var store
    var game: Game
    enum Stage: Equatable { case choosing, sending, sent(Int), failed }
    @State private var stage = Stage.choosing
    @State private var chosen: Set<SteamFriend.ID> = []
    @State private var open = false

    var body: some View {
        let friends = Array(store.shop.friends.filter { $0.presence != .offline }.prefix(5))
        VStack(alignment: .leading, spacing: 12) {
            if !friends.isEmpty {
                Text(open ? L("Freunde einladen") : L("Freunde online")).font(.ui(14, .semibold))
                HStack(spacing: 14) {
                    ForEach(friends) { f in
                        if open { Button { pick(f) } label: { face(f).keyStop(corner: 10, look: .grow) }.buttonStyle(.plain).accessibilityAddTraits(chosen.contains(f.id) ? .isSelected : []) } else { face(f) }
                    }
                }
                .disabled(stage == .sending)
                if open { answer(friends.filter { chosen.contains($0.id) }) }
            }
        }
        .task {
            await store.shop.refreshFriends(store)
            if let id = game.steamAppID, !store.canInvite(to: game) { _ = await store.shop.item(id) }
            withAnimation(.smooth(duration: 0.2)) { open = store.canInvite(to: game) }
        }
    }

    private func face(_ f: SteamFriend) -> some View {
        let on = chosen.contains(f.id)
        return VStack(spacing: 5) {
            FriendPicture(friend: f, size: 40).opacity(on || chosen.isEmpty ? 1 : 0.45)
                .overlay(alignment: .topTrailing) { if on { Icon("checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(.white).background(.black, in: Circle()).offset(x: 5, y: -4) } }
            Text(f.name).font(.ui(12)).lineLimit(1)
        }
        .frame(width: 66).contentShape(Rectangle()).help(f.note).accessibilityElement(children: .combine)
    }

    private func pick(_ f: SteamFriend) {
        Haptics.tick()
        withAnimation(.smooth(duration: 0.2)) { if stage != .sending { stage = .choosing }; chosen.formSymmetricDifference([f.id]) }
    }

    @ViewBuilder private func answer(_ who: [SteamFriend]) -> some View {
        switch stage {
        case .choosing, .sending:
            if let first = who.first {
                Button(stage == .sending ? L("Wird gesendet …") : who.count == 1 ? L("\(first.name) einladen") : L("\(who.count) Freunde einladen")) { Task { await send(who) } }
                    .buttonStyle(PrimaryCapsuleButtonStyle()).disabled(stage == .sending).transition(.opacity)
            }
        case .sent(let n):
            Label(n == 1 ? L("Einladung gesendet") : L("\(n) Einladungen gesendet"), icon: "checkmark").font(.ui(14, .semibold)).transition(.opacity)
        case .failed:
            VStack(alignment: .leading, spacing: 10) {
                Text("Steam nimmt die Einladung gerade nicht an. Der Text ist kopiert.").font(.ui(13)).foregroundStyle(QuietStyle())
                if let f = who.first, let u = URL(string: "https://steamcommunity.com/chat/friend/\(f.id)") { Button("Chat öffnen") { Links.open(u, "Steam"); QuickMenu.shared.close(backToGame: false) }.buttonStyle(SoftButtonStyle()) }
            }
            .transition(.opacity)
        }
    }

    private func send(_ who: [SteamFriend]) async {
        guard stage == .choosing, let app = game.steamAppID else { return }
        stage = .sending
        let text = L("Lust auf \(game.name)? Ich bin dabei.")
        var reached: Set<String> = []
        for f in who { if (try? await store.invite(f, app: app, text: text)) != nil { reached.insert(f.id) } }
        if reached.count == who.count { Haptics.thump() } else { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
        // Who was reached is not asked twice.
        withAnimation(.smooth(duration: 0.3)) { chosen.subtract(reached); stage = chosen.isEmpty ? .sent(who.count) : .failed }
    }
}
