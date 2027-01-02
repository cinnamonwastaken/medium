import SwiftUI

/// Games that are nearly finished, with the achievement that is easiest to get.
struct AlmostDoneSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetFrame(L("Fast geschafft"), subtitle: L("Ab 60 % deiner Erfolge. Die vollsten zuerst."), width: 620, height: 600) {
            LazyVStack(spacing: 0) {
                ForEach(store.almostDone) { a in
                    if let app = store.steamApp(a.appID) { row(a, app) }
                }
                if store.almostDone.isEmpty {
                    Text("Noch nichts. Medium liest deine Erfolge nach und nach.").font(.ui(14)).foregroundStyle(QuietStyle())
                        .padding(.vertical, 20)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .task { await store.fetchAlmostDone() }
    }

    private func row(_ a: AlmostDone.Entry, _ app: SteamApp) -> some View {
        let r = a.record
        return Button { dismiss(); nav.open(store.entry(app)) } label: {
            HStack(alignment: .top, spacing: 14) {
                PosterArt(source: store.entry(app).art, name: "", size: .row)
                    .frame(width: 48, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name).font(.ui(15, .semibold)).lineLimit(1)
                    Text(L("\(r.unlocked) von \(r.total) Erfolgen")).font(.ui(13)).foregroundStyle(QuietStyle())
                    if let e = r.easiest {
                        Text(e.name).font(.ui(13, .semibold)).lineLimit(1).padding(.top, 2)
                        Text(Self.note(e)).font(.ui(12.5)).foregroundStyle(QuietStyle()).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .keyStop(corner: 12, look: .soft)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private static func note(_ e: AlmostDone.Easiest) -> String {
        let share = (e.share / 100).formatted(.percent.precision(.fractionLength(e.share < 10 ? 1 : 0)))
        let have = L("\(share) haben ihn")
        let text = e.hidden ? L("Geheim") : e.detail
        return text.isEmpty ? have : "\(text) · \(have)"
    }
}
