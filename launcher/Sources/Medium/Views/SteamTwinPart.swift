import SwiftUI

/// What Steam knows about a game that came from another store: text, pictures, news and similar games.
struct SteamTwinPart: View {
    @Environment(LibraryStore.self) private var store
    var name: String
    var game: Game?
    @State private var id: Int?
    @State private var details: SteamStoreDetails?

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            if let id {
                VStack(alignment: .leading, spacing: 8) {
                    AboutGame(appID: id, game: game, text: details?.shortDescription, facts: details?.facts ?? [])
                    Text("Beschreibung und Bilder kommen von Steam.").font(.ui(12.5)).foregroundStyle(QuietStyle())
                }
                if let media = details?.media { MediaGallery(media: media) }
                NewsPart(appID: id, lastPlayed: game?.lastPlayed)
                AlikePart(appID: id)
            }
        }
        .task(id: name) {
            id = nil; details = nil
            guard let found = await SteamTwin.find(name), !Task.isCancelled else { return }
            if let game, game.twin != found { store.modify(game.id) { $0.twin = found } }   // it lends its pictures from now on
            let d = await store.details(for: found)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.3)) { id = found; details = d }
        }
    }
}
