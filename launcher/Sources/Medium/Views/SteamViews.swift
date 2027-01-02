import AppKit
import SwiftUI

/// The page of a Steam game the user owns that is not in the library.
struct SteamDetailView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var app: SteamApp
    @State private var rec: Recommendation?
    @State private var details: SteamStoreDetails?
    @State private var bottleID: Bottle.ID?
    @State private var achievements: AchievementProgress?
    @State private var confirmUninstall = false
    /// Steam for Windows has its own sign-in, apart from Medium's.
    @State private var signedIn = true

    private var installed: InstalledSteamApp? { store.steamInstalled[app.appID] }
    private var inLibrary: Game? { store.games.first { $0.steamAppID == app.appID } }
    /// The bottle a new install goes to.
    private var target: Bottle? { bottleID.flatMap(store.bottle) ?? store.steamHome }
    private var isNative: Bool { installed == nil && rec?.verdict == .native }
    private var needsSetUp: Bool { !store.canRunWindows && !isNative }

    var body: some View {
        let download = store.download(for: app.appID)
        ArtPage(art: store.entry(app).art, title: app.name) {
            primaryAction(download)
            BesidePlay(entry: store.entry(app))
            if let g = inLibrary {
                Button("Zur Spielseite") { nav.open(game: g.id) }.buttonStyle(SoftButtonStyle())
            } else if installed != nil {
                Button("Zur Mediathek hinzufügen") {
                    Task { if let id = await store.importSteamGame(app) { nav.open(game: id) } }
                }
                .buttonStyle(SoftButtonStyle())
            }
            HStack(spacing: 10) {   // one group: they never part when the window is small
                FavoriteButton(entry: store.entry(app))
                StageButton(entry: store.entry(app))
                CustomizeButton(entry: store.entry(app))
                if !store.family.isOn { ShareButton(entry: store.entry(app)); SteamLinksMenu(appID: app.appID) }
                if installed != nil {
                    MoreActionsMenu(appID: app.appID, folder: installed?.installDir) { confirmUninstall = true }
                }
            }
        } content: {
            if let download { DownloadCard(download: download, named: false).frame(maxWidth: 640) }
            if store.usesVM, store.vm.phase.isBusy { VMStatusView(showActions: false) }
            if let note { PageText(note) }
            RefundLine(appID: app.appID)
            AboutGame(appID: app.appID, text: details?.shortDescription, facts: facts)
            ComfortPart(appID: app.appID)
            SeriesPart(appID: app.appID)
            AddOnsPart(appID: app.appID, dlc: details?.dlc)
            if let media = details?.media { MediaGallery(media: media) }
            NewsPart(appID: app.appID, lastPlayed: app.lastPlayed)
            if details?.hasWorkshop == true, !store.family.isOn { WorkshopPart(appID: app.appID, name: app.name) }
            AchievementsPart(appID: app.appID)
            FriendsPart(appID: app.appID)
            AlikePart(appID: app.appID)
            if let rec, !isNative {
                MoreDetails {
                    if installed == nil, !isNative, store.bottles.count > 1 {
                        HStack(spacing: 14) {
                            Text("Installieren in").font(.ui(15, .semibold))
                            MenuChoice(title: L("Installieren in"), selection: Binding(get: { target?.id }, set: { bottleID = $0 }), choices: store.bottles.map { (Optional($0.id), $0.name) })
                        }
                    }
                    VerdictReasons(rec: rec, details: details,
                                   bottle: store.bottles.count > 1 ? installed.flatMap { store.bottle($0.bottleID)?.name } : nil)
                }
            }
        }
        .uninstallConfirmation(app.name, isPresented: $confirmUninstall) {
            Task { await store.uninstallSteamGame(app.appID) }
        }
        .task(id: store.steamOpen) { if let b = target { signedIn = await Task.detached { SteamLocal.isSignedIn(b) }.value } }
        .task(id: app.appID) { achievements = await store.achievements(for: app.appID) }
        // Again once it is installed: then the files say more than the store page.
        .task(id: "\(app.appID) \(installed != nil)") {
            rec = nil
            details = await store.details(for: app.appID)
            rec = await store.recommendation(for: app)
        }
    }

    /// The one thing that is worth knowing right now.
    private var note: String? {
        if store.steamSettingUp {
            return L("Steam lädt gerade seine eigenen Dateien. Das dauert beim ersten Mal ein paar Minuten, danach öffnet sich sein Fenster.")
        }
        if needsSetUp { return L("Zum Spielen fehlt noch die Windows-Unterstützung. Du installierst sie in den Einstellungen.") }
        if !signedIn, installed == nil, !isNative { return L("Beim ersten Mal öffnet sich Steam für Windows. Melde dich dort einmal an, dann lädt das Spiel.") }
        return nil
    }

    @ViewBuilder private func primaryAction(_ download: SteamDownload?) -> some View {
        if let lock = store.lock(store.entry(app)) {
            AskParentsButton(entry: store.entry(app), lock: lock)
        } else if store.entry(app).runsOnMac {
            PlayButton(entry: store.entry(app))
        } else if let download, installed == nil {
            Button("Download ansehen", icon: "tray.and.arrow.down") { nav.go(.downloads) }
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .help(download.title)
        } else if needsSetUp {
            Button("Windows-Unterstützung holen") { nav.open(settings: .runtime) }.buttonStyle(PrimaryCapsuleButtonStyle())
        } else if installed != nil {
            PlayButton(entry: store.entry(app))
        } else if isNative {
            if let link = URL(string: "steam://install/\(app.appID)"), NSWorkspace.shared.urlForApplication(toOpen: link) != nil {
                Button("In Steam für Mac öffnen", icon: "arrow.up.forward") { NSWorkspace.shared.open(link) }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                    .help("Die Mac-Version läuft ohne Übersetzung")
            } else if let page = URL(string: "https://store.steampowered.com/about/") {
                Button("Steam für Mac laden", icon: "arrow.up.forward") { Links.open(page, "Steam") }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                    .help("Dieses Spiel gibt es für den Mac. Dafür brauchst du Steam für Mac.")
            }
        } else {
            // Brings Steam for Windows along when the bottle has none yet.
            let steam = store.busy.contains("steam-install"), busy = steam || store.busy.contains("install-\(app.appID)")
            Button(steam ? "Steam wird installiert …" : busy ? "Wird vorbereitet …" : "Installieren", icon: "tray.and.arrow.down") {
                if let id = target?.id { Task { await store.installSteamGame(app.appID, in: id) } }
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())
            .disabled(busy || target == nil)
            .help("Öffnet den Installationsdialog von Steam für Windows")
        }
    }

    private var facts: [InfoItem] {
        var items = [InfoItem(title: L("Spielzeit"), symbol: "clock", value: playtimeText(app.playtimeMinutes))]
        if let achievements {
            items.append(InfoItem(title: L("Erfolge"), symbol: "trophy", value: L("\(achievements.unlocked) von \(achievements.total)")))
        }
        return items + (details?.facts ?? [])
    }
}

/// The page of a suggested game the user does not have: what it is, how it should run, and the way to
/// its shop page.
struct SteamSuggestionView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    var entry: CatalogEntry
    @State private var details: SteamStoreDetails?
    @State private var item: ShopItem?
    @State private var buying = false

    var body: some View {
        ArtPage(art: entry.art, title: entry.name.isEmpty ? item?.name ?? "" : entry.name, facts: line) {
            if let id = entry.appID {
                Button(buyTitle, icon: "bag") { Haptics.thump(); buying = true }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                    .help("Öffnet die Shop-Seite von Steam in Medium")
                if let p = item?.price, p.discount > 0 {
                    PriceText(tag: ShopTag(price: "", before: p.before, discount: p.discount, level: .unsure), size: 15)
                }
                if let demo = item?.facts.demos?.first, !store.family.isOn { DemoButton(demo: demo) }
                BesidePlay(entry: entry)
                WishButton(appID: id)
                if !store.family.isOn { SteamLinksMenu(appID: id, dislike: { store.dislike(id); nav.back() }) }
            }
        } content: {
            if let ends = item?.price?.ends, ends > .now {
                Callout(text: L("Im Angebot bis \(ends.formatted(date: .long, time: .omitted))"), symbol: "tag", tint: .secondary)
            }
            if let id = entry.appID, let p = item?.price { PricePart(appID: id, price: p) }
            AboutGame(appID: entry.appID, text: details?.shortDescription ?? item?.summary, facts: details?.facts ?? [])
            if let id = entry.appID {
                ComfortPart(appID: id)
                SeriesPart(appID: id)
                AddOnsPart(appID: id, dlc: details?.dlc)
            }
            if let media = details?.media { MediaGallery(media: media) }
            if let id = entry.appID {
                NewsPart(appID: id)
                AchievementsPart(appID: id)
                FriendsPart(appID: id)
                AlikePart(appID: id)
            }
        }
        .sheet(isPresented: $buying) { SteamShopSheet(entry) }
        .task(id: entry.appID) {
            details = nil; item = nil
            guard let id = entry.appID else { return }
            item = store.shop.items[id]
            async let page = store.details(for: id)
            async let fresh = store.shop.item(id)
            let (d, i) = await (page, fresh)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.3)) { details = d; item = i }
        }
    }

    private var buyTitle: String {
        guard let item else { return L("Auf Steam ansehen") }
        if let p = item.price { return L("Kaufen · \(p.text)") }
        return item.isFree ? L("Kostenlos holen") : L("Auf Steam ansehen")
    }

    private var line: String {
        guard let item else { return "" }
        return [item.developer, item.comingSoon ? L("Erscheint bald") : item.rating.isEmpty ? nil : L("\(item.rating), \(item.facts.percentPositive) % positiv")]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

extension SteamStoreDetails {
    /// What the shop page says about the game, for the row of facts.
    var facts: [InfoItem] {
        var items: [InfoItem] = []
        if !genres.isEmpty { items.append(InfoItem(title: L("Genre"), symbol: "square.grid.2x2", value: genres.prefix(2).joined(separator: ", "))) }
        if let d = releaseDate, !d.isEmpty { items.append(InfoItem(title: L("Erschienen"), symbol: "calendar", value: d)) }
        if let d = developers.first { items.append(InfoItem(title: L("Entwickler"), symbol: "person.2", value: d)) }
        return items
    }
}

/// The settings Medium would take, for those who want to know.
private struct VerdictReasons: View {
    @Environment(LibraryStore.self) private var store
    var rec: Recommendation
    var details: SteamStoreDetails?
    var bottle: String?

    var body: some View {
        if rec.verdict != .native {
            VStack(alignment: .leading, spacing: 0) {
                Text("Empfohlene Einstellungen").font(.ui(15, .semibold)).padding(.bottom, 4)
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Rectangle().fill(.white.opacity(0.1)).frame(height: 1) }
                    HStack(spacing: 16) {
                        Text(row.0).foregroundStyle(QuietStyle())
                        Spacer(minLength: 0)
                        Text(row.1).multilineTextAlignment(.trailing)
                    }
                    .font(.ui(14)).padding(.vertical, 9)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Only what the way games run on this Mac reads.
    private var rows: [(String, String)] {
        var r = [(L("Läuft mit"), store.runsWith(details?.graphicsAPI).value)]
        if !store.usesRosetta {
            r.append((L("x86-Speicherordnung"), rec.profile.tso.title))
            r.append((L("Direct3D 9–11"), rec.profile.d3d11.title))
            r.append((L("Vulkan-Treiber"), rec.profile.vulkanDriver.title))
        }
        if let a = rec.suggestedArguments { r.append((L("Startargumente"), a)) }
        if let bottle { r.append((L("Flasche"), bottle)) }
        return r
    }
}

/// A paragraph at a width that reads well.
private struct PageText: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.ui(14)).foregroundStyle(QuietStyle()).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 640, alignment: .leading)
    }
}

/// "Weitere Optionen": closed until asked for.
private struct MoreDetails<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var open = false
    @State private var hovering = false
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { open.toggle() } } label: {
                HStack(spacing: 7) {
                    Text("Weitere Optionen").font(.ui(14, .semibold))
                    Icon("chevron.right").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.white.opacity(hovering || open ? 1 : 0.6))
                .padding(.vertical, 4).padding(.horizontal, 9).contentShape(Rectangle()).keyStop(corner: 8).padding(.horizontal, -9)
            }
            .buttonStyle(.plain)
            .onPointer { hovering = $0 }
            .accessibilityValue(open ? Text("Geöffnet") : Text("Geschlossen"))
            if open { content().transition(.opacity) }
        }
        .frame(maxWidth: 640, alignment: .leading)
    }
}

struct VerdictLabel: View {
    var verdict: Recommendation.Verdict
    var title: String

    var body: some View {
        Label(title, icon: verdict.symbol).foregroundStyle(.white).fontWeight(.semibold)
    }
}

/// Multi-line reasons: icon on the first line, text wraps under itself.
struct ReasonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.ui(.callout))
            configuration.title.font(.ui(.callout)).fixedSize(horizontal: false, vertical: true)
        }
    }
}
