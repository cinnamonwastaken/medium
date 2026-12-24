import SwiftUI

/// What is new in a game: the three latest posts as plain lines, all of them in a sheet.
struct NewsPart: View {
    var appID: Int
    /// Posts after this day are new to the player.
    var lastPlayed: Date?
    @State private var list: [SteamNews] = []
    @State private var open: Start?

    private struct Start: Identifiable { var item: SteamNews?; var id: String { item?.id ?? "all" } }

    var body: some View {
        let fresh = lastPlayed.map { d in list.count { $0.date > d } } ?? 0
        ZStack(alignment: .topLeading) {
            if !list.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    PartTitle(title: L("Neuigkeiten"), note: fresh > 0 ? L("\(fresh) seit deinem letzten Spiel") : "", more: L("Alle anzeigen")) { open = Start() }
                    ForEach(list.prefix(3)) { n in
                        if n.id != list.first?.id { SheetLine() }
                        Button { open = Start(item: n) } label: { NewsRow(item: n, isNew: lastPlayed.map { n.date > $0 } ?? false) }.buttonStyle(.plain)
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.bottom, list.isEmpty ? -34 : 0)
        .sheet(item: $open) { NewsSheet(list: list, open: $0.item) }
        .task(id: appID) {
            list = []
            let found = await SteamNews.load(appID) ?? []
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { list = found } }
        }
    }
}

private struct NewsRow: View {
    var item: SteamNews
    var isNew = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if isNew { Circle().fill(.green).frame(width: 7, height: 7).accessibilityLabel("Neu") }
                    Text(item.title).font(.ui(15, .semibold)).lineLimit(1)
                }
                Text(item.summary).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(item.isPatch ? L("Update") : L("Ankündigung")).font(.ui(13)).foregroundStyle(QuietStyle()).lineLimit(1).fixedSize()
            Text(item.date.formatted(.dateTime.day().month(.abbreviated).year())).font(.ui(13)).foregroundStyle(QuietStyle())
                .lineLimit(1).fixedSize().frame(minWidth: 88, alignment: .trailing)
        }
        .padding(.vertical, 9).padding(.horizontal, 12)
        .contentShape(Rectangle())
        .keyStop(corner: 10)
        .padding(.horizontal, -12)
        .accessibilityElement(children: .combine)
    }
}

/// All posts, and one of them to read.
private struct NewsSheet: View {
    var list: [SteamNews]
    @State var open: SteamNews?

    var body: some View {
        SheetFrame(open?.title ?? L("Neuigkeiten"), subtitle: open.map { ($0.isPatch ? L("Update") : L("Ankündigung")) + " · " + $0.date.formatted(date: .long, time: .omitted) },
                   width: 760, height: 660) {
            if let open {
                NewsText(blocks: open.blocks).id(open.id)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(list) { n in
                        if n.id != list.first?.id { SheetLine() }
                        Button { withAnimation(.smooth(duration: 0.25)) { open = n } } label: { NewsRow(item: n) }.buttonStyle(.plain)
                    }
                }
            }
        } footer: {
            if open != nil, list.count > 1 {
                Button(L("Alle Neuigkeiten"), icon: "list.bullet") { withAnimation(.smooth(duration: 0.25)) { open = nil } }.buttonStyle(SoftButtonStyle())
            }
        }
        .environment(\.sheetBack, open != nil && list.count > 1 ? { withAnimation(.smooth(duration: 0.25)) { open = nil } } : nil)
    }
}

struct NewsText: View {
    var blocks: [SteamNews.Block]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b {
                case .heading(let t): Text(t).font(.ui(18, .bold)).padding(.top, 10).accessibilityAddTraits(.isHeader)
                case .text(let t): Text(t).fixedSize(horizontal: false, vertical: true)
                case .point(let t):
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Circle().fill(.white.opacity(0.5)).frame(width: 5, height: 5).offset(y: -3)
                        Text(t).fixedSize(horizontal: false, vertical: true)
                    }
                case .picture(let u):
                    SteamArtImage(source: ArtSource(cover: u), size: .hero).aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .font(.ui(15)).lineSpacing(4).foregroundStyle(.white.opacity(0.88)).tint(.white)
        .textSelection(.enabled)
    }
}
