import SwiftUI

/// Settings → Statistics: the time you played as one sentence, and the games it went into.
struct StatsPage: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @State private var stats: PlayStats?
    @State private var review: YearReview?
    @State private var showsYear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            if let stats {
                if stats.minutes > 0 { total(stats) } else { empty }
                PlayedLately(title: L("Diese Woche"))
                if let review, review.top.count >= 3 {
                    SetupRow(title: L("Dein Rückblick auf \(String(review.year))"), text: L("Deine meistgespielten Spiele als Bild zum Teilen.")) {
                        Button("Ansehen", icon: "photo") { showsYear = true }.buttonStyle(SoftButtonStyle())
                    }
                }
                if let most = stats.played.first?.minutes {
                    part(L("Meistgespielt"), spacing: 4) {
                        ForEach(stats.played.prefix(8)) { l in
                            GameLine(entry: l.entry, value: playtimeText(l.minutes), fraction: Double(l.minutes) / Double(most))
                        }
                    }
                }
                if !stats.recent.isEmpty {
                    part(L("Zuletzt gespielt"), spacing: 4) {
                        ForEach(stats.recent.prefix(5)) { l in
                            GameLine(entry: l.entry, value: l.last?.formatted(.relative(presentation: .named)) ?? "")
                        }
                    }
                }
                if stats.shares.count > 1 {
                    part(L("So verteilt sich die Zeit"), spacing: 16) {
                        ForEach(stats.shares) { ShareLine(share: $0, total: stats.minutes) }
                    }
                }
                if !stats.unplayed.isEmpty { unplayed(stats.unplayed) }
                if stats.minutes > 0 {
                    Text("Die Zeiten kommen von Steam. Bei anderen Spielen zählt Medium selbst mit, seit Dezember 2026.")
                        .font(.ui(.callout)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showsYear) { if let review { YearSheet(review: review) } }
        .onChange(of: store.steamOwned, initial: true) { refresh() }
        .onChange(of: store.games) { refresh() }
        .onChange(of: store.sessions) { refresh() }
    }

    private func refresh() {
        let s = PlayStats(games: store.games, steam: store.steamOwned, sessions: store.sessions, counted: store.countedMinutes)
        stats = s
        // Early in January the last year is the one to look back on.
        let now = Calendar.western().dateComponents([.year, .month], from: .now)
        review = YearReview(year: (now.year ?? 0) - (now.month == 1 ? 1 : 0), stats: s, days: store.playLog.days)
    }

    /// "Du hast bisher / 1.234 Stunden / mit 87 Spielen verbracht."
    private func total(_ s: PlayStats) -> some View {
        let hours = s.minutes / 60
        return VStack(alignment: .leading, spacing: 2) {
            Text("Du hast bisher").font(.ui(17)).foregroundStyle(QuietStyle())
            Text(hours == 0 ? s.minutes == 1 ? L("1 Minute") : L("\(s.minutes) Minuten") : hours == 1 ? L("1 Stunde") : L("\(hours.formatted()) Stunden"))
                .font(.ui(60, .bold)).lineLimit(1).minimumScaleFactor(0.5)
            Text(rest(s)).font(.ui(17)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func rest(_ s: PlayStats) -> String {
        let games = s.played.count == 1 ? L("mit einem Spiel verbracht.") : L("mit \(s.played.count) Spielen verbracht.")
        let days = s.minutes / 1440
        return days < 2 ? games : games + " " + L("Das sind \(days.formatted()) ganze Tage.")
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Noch keine Spielzeit").font(.ui(15, .semibold))
            Text("Verbinde Steam oder spiel eine Runde. Dann siehst du hier, wohin deine Stunden gehen.")
                .font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func unplayed(_ games: [CatalogEntry]) -> some View {
        SetupRow(title: games.count == 1 ? L("Ein Spiel hast du noch nie gestartet") : L("\(games.count) Spiele hast du noch nie gestartet"),
                 text: L("Vielleicht ist heute eines davon dran.")) {
            Button("Zufälliges Spiel öffnen") { if let e = games.randomElement() { nav.open(e) } }.buttonStyle(SoftButtonStyle())
        }
    }

    private func part<C: View>(_ title: String, spacing: CGFloat, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.ui(17, .bold)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: spacing) { rows() }
        }
    }
}

/// Cover, name and a number; with `fraction` a thin bar below. Opens the game's page.
private struct GameLine: View {
    @Environment(Navigation.self) private var nav
    var entry: CatalogEntry
    var value: String
    var fraction: Double?
    @State private var hovering = false

    var body: some View {
        Button { nav.open(entry) } label: {
            HStack(spacing: 14) {
                PosterArt(source: entry.art, name: "", size: .row)
                    .frame(width: 34, height: 50).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 16) {
                        GlidingName(entry.name, on: hovering).font(.ui(15, .semibold))
                        Spacer(minLength: 0)
                        Text(value).font(.ui(14)).foregroundStyle(hovering ? .primary : .secondary).monospacedDigit().lineLimit(1).fixedSize()
                    }
                    if let fraction { ProgressLine(fraction: fraction, color: .white.opacity(hovering ? 1 : 0.75)) }
                }
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle()).keyStop(corner: 14, look: .soft)
        }
        .buttonStyle(.plain)
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
        .accessibilityElement(children: .combine)
    }
}

/// One store's part of the whole time.
private struct ShareLine: View {
    var share: PlayStats.Share
    var total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Text(share.store?.title ?? L("Andere Spiele")).font(.ui(15, .semibold))
                Spacer(minLength: 0)
                Text(playtimeText(share.minutes))
                    .font(.ui(14)).foregroundStyle(QuietStyle()).monospacedDigit()
            }
            ProgressLine(fraction: Double(share.minutes) / Double(max(total, 1)), color: .white.opacity(0.75))
        }
        .accessibilityElement(children: .combine)
    }
}
