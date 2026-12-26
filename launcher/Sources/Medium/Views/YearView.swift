import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What a year looked back on is made of. Steam counts only totals, so hours are "in all"; the year decides
/// which games count.
struct YearReview: Equatable {
    struct Line: Equatable, Identifiable { var entry: CatalogEntry; var minutes: Int; var id: String { entry.id } }
    var year: Int
    var top: [Line] = []
    var games = 0
    /// Counted by Medium itself, in this year only.
    var measured = 0

    init(year: Int, stats: PlayStats, days: [String: [String: Int]], calendar: Calendar = .western()) {
        self.year = year
        // Played again in January, a game still belongs to the year before.
        let counted = Set(days.filter { $0.key.hasPrefix("\(year)-") }.values.flatMap(\.keys))
        let mine = stats.recent.filter { counted.contains($0.entry.playKey) || ($0.last.map { calendar.component(.year, from: $0) == year } ?? false) }
        games = mine.count
        top = mine.filter { $0.minutes > 0 }.sorted { $0.minutes > $1.minutes }.prefix(5).map { Line(entry: $0.entry, minutes: $0.minutes) }
        measured = days.filter { $0.key.hasPrefix("\(year)-") }.values.reduce(0) { $0 + $1.values.reduce(0, +) } / 60
    }
}

/// The review as one picture, to look at and to pass on.
struct YearSheet: View {
    @Environment(LibraryStore.self) private var store
    var review: YearReview
    @State private var covers: [String: NSImage] = [:]
    @State private var picture: NSImage?
    @State private var problem: String?

    var body: some View {
        SheetFrame(L("Dein \(String(review.year))"), width: 520) {
            ZStack {
                if let picture {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).transition(.opacity)
                        .accessibilityLabel(review.top.map { "\($0.entry.name), \(playtimeText($0.minutes))" }.joined(separator: ", "))
                } else { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: .infinity).frame(height: 520)
            if let problem { Text(problem).foregroundStyle(QuietStyle()) }
        } footer: {
            Button("Kopieren", icon: "square.stack") { copy() }.buttonStyle(SoftButtonStyle()).disabled(picture == nil)
            Button("Bild sichern …", icon: "tray.and.arrow.down") { save() }.buttonStyle(PrimaryCapsuleButtonStyle()).disabled(picture == nil)
        }
        .task { await draw() }
    }

    private func draw() async {
        for l in review.top {
            let art = await SteamArt.assets(l.entry.art)
            if let p = await ArtworkCache.shared.first(of: art.portrait + art.header, .cover) { covers[l.id] = p.image }
        }
        let r = ImageRenderer(content: YearPoster(review: review, covers: covers, name: store.taste.name))
        r.scale = 2   // 1080 × 1350
        let made = r.nsImage
        withAnimation(.smooth(duration: 0.4)) { picture = made }
    }

    private var png: Data? { picture?.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.representation(using: .png, properties: [:]) }

    private func copy() {
        guard let picture else { return }
        Haptics.tick()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([picture])
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Medium \(review.year).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try png?.write(to: url) } catch { problem = error.localizedDescription }
    }
}

/// 540 × 675 points; drawn once, so nothing here moves or loads.
private struct YearPoster: View {
    var review: YearReview
    var covers: [String: NSImage]
    var name: String

    var body: some View {
        let first = review.top.first
        ZStack {
            Color(white: 0.06)
            if let first, let c = covers[first.id] {
                Image(nsImage: c).resizable().aspectRatio(contentMode: .fill).frame(width: 540, height: 675).blur(radius: 60, opaque: true).opacity(0.75)
            }
            LinearGradient(colors: [.black.opacity(0.35), .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(String(review.year)).font(.ui(76, .heavy, fixed: true))
                    Spacer()
                    Text(name.isEmpty ? "" : L("von \(name)")).font(.ui(18, .semibold, fixed: true)).opacity(0.85).lineLimit(1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(facts).font(.ui(17, .medium, fixed: true)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    Text("Medium").font(.ui(17, .bold, fixed: true)).opacity(0.7).fixedSize()
                }
                Spacer(minLength: 0)
                if let first {
                    HStack(alignment: .bottom, spacing: 24) {
                        cover(first, 186)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Am meisten gespielt").font(.ui(14, .medium, fixed: true)).opacity(0.75)
                            Text(first.entry.name).font(.ui(30, .bold, fixed: true)).lineLimit(3).minimumScaleFactor(0.6)
                            Text("Insgesamt \(playtimeText(first.minutes))").font(.ui(21, .semibold, fixed: true))
                        }
                        .padding(.bottom, 4)
                    }
                }
                Spacer(minLength: 0)
                Text("Spielzeit insgesamt, nicht nur in diesem Jahr").font(.ui(13, .medium, fixed: true)).opacity(0.7).padding(.bottom, 12)
                HStack(alignment: .top, spacing: 28) {
                    ForEach(review.top.dropFirst()) { l in
                        VStack(alignment: .leading, spacing: 7) {
                            cover(l, 98)
                            Text(playtimeText(l.minutes)).font(.ui(14, .semibold, fixed: true))
                        }
                    }
                }
            }
            .padding(32)
        }
        .foregroundStyle(.white)
        .frame(width: 540, height: 675)
        .environment(\.colorScheme, .dark)
    }

    private var facts: String {
        let n = review.games == 1 ? L("1 Spiel gespielt") : L("\(review.games) Spiele gespielt")
        let hours = review.measured / 60
        return hours == 0 ? n : n + " · " + (hours == 1 ? L("1 Stunde mit Medium") : L("\(hours.formatted()) Stunden mit Medium"))
    }

    private func cover(_ l: YearReview.Line, _ w: CGFloat) -> some View {
        ZStack {
            Color(white: 0.16)
            if let c = covers[l.id] { Image(nsImage: c).resizable().aspectRatio(contentMode: .fill) }
            else { Text(l.entry.name).font(.ui(w * 0.1, .bold, fixed: true)).multilineTextAlignment(.center).padding(8) }
        }
        .frame(width: w, height: w * 1.5).clipShape(RoundedRectangle(cornerRadius: w * 0.07, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
    }
}
