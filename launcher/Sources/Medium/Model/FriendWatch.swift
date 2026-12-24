import Foundation

/// Friends the user keeps on top, and those whose playing is worth a message.
@MainActor @Observable final class FriendWatch {
    static let shared = FriendWatch()
    private(set) var favorites: Set<String>
    private(set) var watched: Set<String>
    /// What they played when last looked at; nil before the first look, which tells nothing.
    @ObservationIgnored private var playing: [String: String]?

    private init() {
        favorites = Set(UserDefaults.standard.stringArray(forKey: "friendFavorites") ?? [])
        watched = Set(UserDefaults.standard.stringArray(forKey: "friendWatched") ?? [])
    }

    func toggleFavorite(_ id: String) { favorites.formSymmetricDifference([id]); UserDefaults.standard.set(favorites.sorted(), forKey: "friendFavorites") }
    func toggleWatched(_ id: String) { watched.formSymmetricDifference([id]); UserDefaults.standard.set(watched.sorted(), forKey: "friendWatched") }

    /// Who began to play since the last look.
    nonisolated static func news(_ before: [String: String]?, _ now: [SteamFriend], watched: Set<String>) -> [SteamFriend] {
        guard let before else { return [] }
        return now.filter { f in watched.contains(f.id) && f.presence == .playing && f.game != nil && before[f.id] != f.game }
    }

    func look(_ friends: [SteamFriend]) async {
        let news = Self.news(playing, friends, watched: watched)
        playing = Dictionary(friends.compactMap { f in f.presence == .playing ? f.game.map { (f.id, $0) } : nil }, uniquingKeysWith: { a, _ in a })
        for f in news { await Notices.send("friend-\(f.id)", L("\(f.name) spielt"), f.game ?? "", to: .friends) }
    }

    /// While Medium is open. Asks Steam only when somebody is watched, and never during a game.
    func run(_ store: LibraryStore) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(180), tolerance: .seconds(30))
            guard !watched.isEmpty, !store.anyGameRunning, store.hasSteamSignIn else { continue }
            await store.shop.refreshFriends(store)
            if !store.shop.friends.isEmpty { await look(store.shop.friends) }
        }
    }
}
