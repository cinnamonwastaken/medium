import AppKit
import SwiftUI

/// "Steam" button on a game page: the game's pages on Steam, opened in the browser.
struct SteamLinksMenu: View {
    var appID: Int
    /// Set for a suggestion: it can be sent away.
    var dislike: (() -> Void)?

    var body: some View {
        ArtCircleMenu(title: L("Auf Steam"), systemImage: "globe", items: [
            link(L("Shop-Seite"), "bag", "https://store.steampowered.com/app/\(appID)"),
            link(L("Neuigkeiten"), "newspaper", "https://store.steampowered.com/news/app/\(appID)"),
            .separator,
            link(L("Community-Hub"), "person.3", "https://steamcommunity.com/app/\(appID)"),
            link(L("Erfolge"), "trophy", "https://steamcommunity.com/stats/\(appID)/achievements"),
            link(L("Guides"), "book", "https://steamcommunity.com/app/\(appID)/guides"),
            link(L("Diskussionen"), "bubble.left.and.bubble.right", "https://steamcommunity.com/app/\(appID)/discussions"),
        ] + (dislike.map { [.separator, ArtMenuItem(title: L("Nicht mehr vorschlagen"), symbol: "xmark.circle", action: $0)] } ?? []))
    }

    private func link(_ title: String, _ symbol: String, _ url: String) -> ArtMenuItem {
        ArtMenuItem(title: title, symbol: symbol) { if let url = URL(string: url) { Links.open(url, "Steam") } }
    }
}

/// Everything that changes how this game looks on the shelf, with its name on the button.
struct CustomizeButton: View {
    var entry: CatalogEntry
    @Environment(LibraryStore.self) private var store
    @State private var side: DesignSheet.Side?
    @State private var searches = false
    @State private var anchor = AnchorView.Box()

    var body: some View {
        Button("Gestalten", icon: "wand.and.stars") { ArtMenuPopup.show(items, below: anchor.view) }
            .buttonStyle(SoftButtonStyle()).help(L("Titelbild, Sticker und Hülle"))
            .background(AnchorView(box: anchor))
            .sheet(isPresented: Binding { side != nil } set: { if !$0 { side = nil } }) { DesignSheet(game: entry, side: side ?? .shape, searches: searches) }
    }

    private var items: [ArtMenuItem] {
        (!store.takesCover(entry) ? [] : [ArtMenuItem(title: L("Titelbild online suchen …"), symbol: "magnifyingglass") { searches = true; side = .front },
                                            ArtMenuItem(title: L("Eigenes Titelbild …"), symbol: "photo") { searches = false; side = .front }])
            + [ArtMenuItem(title: L("Sticker aufkleben …"), symbol: "sticker") { side = .stickers }, ArtMenuItem(title: L("Hülle gestalten …"), symbol: "wand.and.stars") { side = .shape }]
    }
}

/// A game nobody has a picture of: Medium offers to look for one.
struct CoverOffer: View {
    var entry: CatalogEntry
    @State private var searching = false

    var body: some View {
        HStack(spacing: 14) {
            Label("Dieses Spiel hat noch kein Titelbild.", icon: "photo").font(.ui(15)).foregroundStyle(QuietStyle())
            Button("Titelbild suchen") { searching = true }.buttonStyle(SoftButtonStyle())
        }
        .sheet(isPresented: $searching) { DesignSheet(game: entry, side: .front, searches: true) }
    }
}

/// "…" button: folder, log, file check and uninstall. Items that do not apply are left out.
struct MoreActionsMenu: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int?
    var folder: URL?
    var log: URL?
    /// Set on library pages: collections and the log check.
    var game: Game?
    var onUninstall: (() -> Void)?
    @State private var hasLog = false
    @State private var newCollection = false
    @State private var mods = false
    @State private var telling = false

    var body: some View {
        ArtCircleMenu(title: L("Mehr"), systemImage: "ellipsis", items: items)
            // Looked up off the main thread, again after every session.
            .task(id: "\(log?.path ?? "") \(running)") {
                let path = log?.path
                hasLog = await Task.detached { path.map(FileManager.default.fileExists) ?? false }.value
            }
            .sheet(isPresented: $telling) { ProblemSheet(game: game) }
            .sheet(isPresented: $mods) { if let game { ModsSheet(game: game) } }
            .sheet(isPresented: $newCollection) { NewCollectionSheet(entry: game.map { store.entry($0) }) }
    }

    private var running: Bool { game.map { store.isRunning($0.id) } ?? false }

    private var items: [ArtMenuItem] {
        var list: [ArtMenuItem] = []
        if let game {
            let store = store
            if store.family.isOn {   // locking needs no PIN, opening does
                list.append(ArtMenuItem(title: L("Für Medium Mini sperren"), symbol: "lock.fill") { store.family.block(store.entry(game)); store.refreshJunior() })
            }
            let own = store.collections.filter { $0.rule == nil }.map { c in
                ArtMenuItem(title: c.name, checked: c.gameIDs.contains(game.id)) { store.toggle(store.entry(game), in: c.id) }
            }
            list.append(ArtMenuItem(title: L("Sammlungen"), symbol: "folder.badge.plus",
                                    children: own + [.separator, ArtMenuItem(title: L("Neue Sammlung …")) { newCollection = true }]))
            if !store.family.isOn, folder != nil, !game.isMacProgram { list.append(ArtMenuItem(title: "Mods …", symbol: "puzzlepiece") { mods = true }) }
            list.append(.separator)
            if !game.isMacProgram { list.append(ArtMenuItem(title: L("Startproblem suchen"), symbol: "stethoscope",
                                    help: L("Liest das Protokoll des letzten Starts und schlägt eine Lösung vor")) {
                Task { await store.diagnose(game.id, asked: true) }
            }) }
            if !store.family.isOn, CrashReports.mayAsk { list.append(ArtMenuItem(title: L("Problem melden …"), symbol: "flag") { telling = true }) }
        }
        if let folder, !store.family.isOn {   // the files could go to the Trash from there
            list.append(ArtMenuItem(title: L("Spielordner im Finder zeigen"), symbol: "folder") {
                Finder.show(folder)
            })
        }
        if let log, hasLog {
            list.append(ArtMenuItem(title: L("Protokoll des letzten Starts"), symbol: "doc.text") { NSWorkspace.shared.open(log) })
        }
        if let appID, store.steamInstalled[appID] != nil {
            let store = store
            list.append(.separator)
            list.append(ArtMenuItem(title: L("Dateien prüfen"), symbol: "checkmark.shield",
                                    help: L("Steam prüft die Spieldateien und lädt fehlende oder beschädigte neu")) {
                Task { await store.validateSteamGame(appID) }
            })
            if let onUninstall {
                list.append(ArtMenuItem(title: L("Deinstallieren …"), symbol: "trash", action: onUninstall))
            }
        }
        return list
    }
}

extension View {
    /// Asks before a game's files go.
    func uninstallConfirmation(_ name: String, isPresented: Binding<Bool>, uninstall: @escaping () -> Void) -> some View {
        confirmationDialog("„\(name)“ deinstallieren?", isPresented: isPresented) {
            Button("Deinstallieren", role: .destructive, action: uninstall)
        } message: {
            Text("Steam entfernt die Spieldateien und fragt vorher noch einmal nach. Spielstände in der Steam Cloud und in deinem Benutzerordner bleiben erhalten.")
        }
    }
}

extension AchievementProgress {
    var infoItem: InfoItem {
        InfoItem(title: L("Erfolge"), symbol: "trophy", value: L("\(unlocked) von \(total)"))
    }
}

/// "Gespielt gestern".
func playedText(_ date: Date) -> String { L("Gespielt \(date.formatted(.relative(presentation: .named)))") }

/// "2 Std." / "45 Min." / "Noch nie".
/// To the minute, where an hour more or less matters.
func exactTime(_ minutes: Int) -> String {
    let (h, m) = minutes.quotientAndRemainder(dividingBy: 60)
    return h == 0 ? L("\(m) Min.") : m == 0 ? L("\(h) Std.") : L("\(h) Std. \(m) Min.")
}

func playtimeText(_ minutes: Int) -> String {
    if minutes == 0 { return L("Noch nie") }
    return minutes >= 60 ? L("\(minutes / 60) Std.") : L("\(minutes) Min.")
}
