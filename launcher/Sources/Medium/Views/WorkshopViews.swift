import SwiftUI

extension SteamStoreDetails {
    /// Steam names it the same in every language.
    var hasWorkshop: Bool { categories.contains { $0.localizedCaseInsensitiveContains("Workshop") } }
}

/// A look into the Workshop on a game's page; everything else in a sheet.
struct WorkshopPart: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int
    var name: String
    @State private var items: [WorkshopItem] = []
    @State private var refused = false
    @State private var open: Start?

    struct Start: Identifiable { var item: WorkshopItem?; var id: String { item?.id ?? "all" } }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    PartTitle(title: "Workshop", note: L("Von Spielern gemacht"), more: L("Alle anzeigen")) { open = Start() }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .top), count: 4), alignment: .leading, spacing: 18) {
                        ForEach(items.prefix(4)) { i in Button { open = Start(item: i) } label: { WorkshopCard(item: i) }.buttonStyle(.plain) }
                    }
                }
                .transition(.opacity)
            } else if refused {
                VStack(alignment: .leading, spacing: 12) {
                    PartTitle(title: "Workshop")
                    Text("Steam gibt den Workshop gerade nicht heraus.").font(.ui(14)).foregroundStyle(QuietStyle())
                    Button("Auf Steam ansehen") { Links.open(URL(string: "https://steamcommunity.com/app/\(appID)/workshop/")!, "Workshop") }.buttonStyle(SoftButtonStyle())
                }
                .transition(.opacity)
            }
        }
        .padding(.bottom, items.isEmpty && !refused ? -34 : 0)
        .sheet(item: $open) { WorkshopSheet(appID: appID, name: name, open: $0.item) }
        .task(id: "\(appID) \(store.steamID)") {
            items = []; refused = false
            guard !store.steamID.isEmpty, let cred = await store.steamCredential() else { return }
            let found = try? await Workshop.page(appID, .popular, search: "", number: 1, cred)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.3)) { items = found?.items ?? []; refused = found == nil }
        }
    }
}

private struct WorkshopCard: View {
    var item: WorkshopItem
    var subscribed = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                .overlay { SteamArtImage(source: ArtSource(cover: item.picture), size: .poster) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if subscribed { Icon("checkmark").font(.ui(12, .bold)).frame(width: 26, height: 26).background(.black.opacity(0.62), in: Circle()).padding(8).accessibilityLabel("Abonniert") }
                }
                .brightness(hovering ? 0.06 : 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.ui(14, .semibold)).lineLimit(1)
                Text("\(item.subscribers.formatted(.number.notation(.compactName))) Abonnenten").font(.ui(12.5)).foregroundStyle(QuietStyle()).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .keyStop(corner: 12, look: .grow)
        .onPointer { hovering = $0 }.animation(.smooth(duration: 0.15), value: hovering)
        .accessibilityElement(children: .combine)
    }
}

/// The whole Workshop of a game: search it, open one, subscribe.
struct WorkshopSheet: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int
    var name: String
    @State var open: WorkshopItem?
    @State private var order = Workshop.Order.popular
    @State private var text = ""
    @State private var items: [WorkshopItem] = []
    @State private var mine: [WorkshopItem]?
    @State private var number = 1
    @State private var more = false
    @State private var busy = true
    @State private var problem: String?
    @State private var changing: Set<String> = []

    var body: some View {
        SheetFrame(open?.title ?? "Workshop", subtitle: open == nil ? name : nil, width: 880, height: 680, showsFooter: open != nil) {
            if let open { page(open).id(open.id) } else { shelf }
        } footer: {
            if let open {
                Button("Auf Steam ansehen") { Links.open(open.page, open.title) }.buttonStyle(SoftButtonStyle())
                Spacer(minLength: 0)
                let on = isMine(open)
                if on { Button("Abo beenden") { change(open, false) }.buttonStyle(SoftButtonStyle()).disabled(changing.contains(open.id)) }
                else { Button("Abonnieren") { change(open, true) }.buttonStyle(PrimaryCapsuleButtonStyle()).disabled(changing.contains(open.id) || mine == nil) }
            }
        }
        .environment(\.sheetBack, open == nil ? nil : { withAnimation(.smooth(duration: 0.25)) { open = nil; problem = nil } })
        .task { await loadMine() }
        .task(id: "\(order) \(text)") { await load() }
    }

    private func isMine(_ i: WorkshopItem) -> Bool { mine?.contains { $0.id == i.id } == true }

    /// What stands in the grid: the own ones are searched here, the others by Steam.
    private var shown: [WorkshopItem] {
        guard order == .mine else { return items }
        let t = SearchName(text)
        return t.isEmpty ? mine ?? [] : (mine ?? []).filter { t.rank(in: SearchName($0.title)) != nil }
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    Icon("magnifyingglass").font(.ui(14)).foregroundStyle(.white.opacity(0.7)).accessibilityHidden(true)
                    SearchField(text: text, prompt: L("Im Workshop suchen"), changed: { text = $0 }, move: { _ in }, open: {}, play: {}, close: { text = "" }, size: 14.5, starts: false)
                }
                .padding(.horizontal, 12).frame(height: 36)
                .background(.white.opacity(text.isEmpty ? 0.08 : 0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                ChoiceChips(selection: $order, choices: [(.popular, L("Beliebt")), (.new, L("Neu")), (.best, L("Am besten bewertet")), (.mine, L("Abonniert"))]).fixedSize()
            }
            if let problem { Callout(text: problem, symbol: "exclamationmark.triangle", tint: .orange) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: 3), alignment: .leading, spacing: 24) {
                ForEach(shown) { i in
                    Button { withAnimation(.smooth(duration: 0.25)) { open = i } } label: { WorkshopCard(item: i, subscribed: order != .mine && isMine(i)) }.buttonStyle(.plain)
                }
            }
            if busy { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 20) }
            else if shown.isEmpty, problem == nil {
                Text(order == .mine && text.isEmpty ? L("Du hast hier noch nichts abonniert.") : L("Nichts gefunden.")).font(.ui(15)).foregroundStyle(QuietStyle())
            } else if more, order != .mine {
                Button("Mehr laden") { Task { await loadMore() } }.buttonStyle(SoftButtonStyle()).frame(maxWidth: .infinity)
            }
        }
    }

    private func page(_ i: WorkshopItem) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 26) {
                Color.clear.frame(width: 420, height: 262)
                    .overlay { SteamArtImage(source: ArtSource(cover: i.picture), size: .cover) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 11) {
                    fact(L("Abonnenten"), i.subscribers.formatted())
                    if let l = i.liked { fact(L("Bewertung"), L("\(l) % positiv")) }
                    if i.bytes > 0 { fact(L("Größe"), i.bytes.formatted(.byteCount(style: .file))) }
                    if let d = i.updated { fact(L("Aktualisiert"), d.formatted(date: .abbreviated, time: .omitted)) }
                    if !i.tags.isEmpty { fact(L("Art"), i.tags.prefix(3).joined(separator: ", ")) }
                }
            }
            if let problem { Callout(text: problem, symbol: "exclamationmark.triangle", tint: .orange) }
            VStack(alignment: .leading, spacing: 6) {
                if isMine(i) { Text("Abonniert. Steam lädt es, sobald Steam läuft.") }
                if i.needsOthers, !isMine(i) { Text("Braucht weitere Inhalte aus dem Workshop. Steam lädt sie mit.") }
            }
            .font(.ui(14)).foregroundStyle(QuietStyle())
            Text(i.text).font(.ui(15)).lineSpacing(4).foregroundStyle(.white.opacity(0.88)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ what: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(what).foregroundStyle(QuietStyle())
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).multilineTextAlignment(.trailing).lineLimit(2)
        }
        .font(.ui(14))
    }

    // MARK: Asking Steam

    private func credential() async -> SteamWebAPI.Credential? { store.steamID.isEmpty ? nil : await store.steamCredential() }

    private func loadMine() async {
        guard mine == nil, let cred = await credential() else { return }
        mine = try? await Workshop.mine(appID, steamID: store.steamID, cred)
    }

    private func load() async {
        problem = nil
        if order == .mine {
            busy = true; await loadMine()
            guard !Task.isCancelled else { return }
            busy = false; if mine == nil { problem = L("Steam gibt den Workshop gerade nicht heraus.") }
            return
        }
        if !text.isEmpty { do { try await Task.sleep(for: .milliseconds(350)) } catch { return } }   // still typing
        items = []; busy = true; number = 1; more = false
        await add(1)
    }

    private func loadMore() async { guard !busy else { return }; busy = true; await add(number + 1) }

    private func add(_ n: Int) async {
        let (o, t) = (order, text)
        let found: Workshop.Page? = if let cred = await credential() { try? await Workshop.page(appID, o, search: t, number: n, cred) } else { nil }
        guard !Task.isCancelled, o == order, t == text else { return }
        busy = false
        guard let found else { problem = L("Steam gibt den Workshop gerade nicht heraus."); return }
        number = n; more = n * Workshop.perPage < found.total
        let had = Set(items.map(\.id))
        withAnimation(.smooth(duration: 0.25)) { items += found.items.filter { !had.contains($0.id) } }
    }

    private func change(_ i: WorkshopItem, _ on: Bool) {
        changing.insert(i.id); problem = nil
        Task {
            defer { changing.remove(i.id) }
            guard let cred = await credential() else { return }
            do {
                try await Workshop.subscribe(i.id, app: appID, on: on, cred)
                Haptics.tick()
                withAnimation(.smooth(duration: 0.25)) { if on { mine = [i] + (mine ?? []).filter { $0.id != i.id } } else { mine?.removeAll { $0.id == i.id } } }
            } catch { problem = on ? L("Steam hat das Abo nicht angenommen. Auf Steams Seite geht es vielleicht.") : L("Steam hat das Abo nicht beendet. Auf Steams Seite geht es vielleicht.") }
        }
    }
}
