import AppKit
import SwiftUI

extension SteamWebAPI {
    /// A line in Steam's chat. Works only with the QR sign-in.
    static func say(_ text: String, to friend: String, _ cred: Credential) async throws {
        try await post("IFriendMessagesService/SendMessage/v1", ["steamid": friend, "chat_entry_type": "1", "message": text], cred)
    }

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
            guard let cred = await store.steamCredential() else { throw SteamError.http(401) }
            try await SteamWebAPI.say(trimmed, to: friend.id, cred)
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
