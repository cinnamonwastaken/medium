import AppKit
import SwiftUI

/// The card after a round: what was played, what it brought.
struct RecapSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var recap: Recap
    @State private var marked = false

    var body: some View {
        if let game = store.games.first(where: { $0.id == recap.game }) {
            let entry = store.entry(game), small = recap.isSmall, done = store.stage(of: entry) == .finished
            SheetFrame("", width: small ? 420 : 500) {
                HStack(spacing: 18) {
                    PosterArt(source: game.art, name: game.name).frame(width: small ? 64 : 84, height: small ? 96 : 126)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(game.name).font(.ui(22, .bold)).lineLimit(3).accessibilityAddTraits(.isHeader)
                        Text(L("\(Self.length(recap.minutes)) gespielt")).font(.ui(15)).monospacedDigit().foregroundStyle(QuietStyle())
                    }
                    Spacer(minLength: 0)
                }
                .padding(.trailing, 36)   // clear of the cross
                if !recap.achievements.isEmpty {
                    SettingsCard(L("Neue Erfolge")) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(recap.achievements.prefix(3)) { AchievementRow(item: $0) }
                            if recap.achievements.count > 3 { Text("und \(recap.achievements.count - 3) weitere").font(.ui(13)).foregroundStyle(QuietStyle()) }
                        }
                        .padding(.vertical, 8)
                    }
                }
                if let s = recap.session {
                    SettingsCard {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.rating.title).font(.ui(15, .semibold))
                            Text(Self.numbers(s)).font(.ui(13)).monospacedDigit().foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .combine)
                    }
                }
                let pictures = recap.pictures.filter { FileManager.default.fileExists(atPath: $0.path) }
                if !pictures.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Deine Bilder").font(.ui(14.5, .semibold)).foregroundStyle(QuietStyle()).accessibilityAddTraits(.isHeader)
                        ScrollView(.horizontal) {
                            HStack(spacing: 10) { ForEach(pictures, id: \.self) { RecapPicture(url: $0) } }.padding(3)
                        }
                        .scrollIndicators(.never)
                    }
                }
            } footer: {
                if marked {
                    Label("Als durchgespielt gemerkt", icon: "checkmark").font(.ui(14, .semibold)).transition(.opacity)
                    Spacer()
                } else if !done {
                    Button("Durchgespielt") { Haptics.tick(); withAnimation(.smooth(duration: 0.25)) { store.setStage(.finished, for: entry); marked = true } }
                        .buttonStyle(SoftButtonStyle())
                }
                Button("Schließen") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
    }

    static func length(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? L("\(m) Min.") : m == 0 ? L("\(h) Std.") : L("\(h) Std. \(m) Min.")
    }

    private static func numbers(_ s: PlaySession) -> String {
        let stutters = s.stuttersPerMinute.formatted(.number.precision(.fractionLength(s.stuttersPerMinute < 10 ? 1 : 0)))
        return L("Im Schnitt \(Int(s.averageFPS.rounded())) FPS · langsamste Momente \(Int(s.onePercentLow.rounded())) FPS · \(stutters) Ruckler pro Minute")
    }
}

/// A picture of this round; a click shows it in the Finder.
private struct RecapPicture: View {
    var url: URL
    @State private var image: CGImage?

    var body: some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
            Color.white.opacity(0.08)
                .overlay { if let image { Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false) } }
                .frame(width: 136, height: 78)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
                .keyStop(corner: 10, look: .grow)
        }
        .buttonStyle(.plain)
        .help("Im Finder zeigen").accessibilityLabel("Im Finder zeigen")
        .task(id: url) {
            let file = url
            image = await Task.detached(priority: .utility) {
                CGImageSourceCreateWithURL(file as CFURL, nil).flatMap {
                    CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 300] as CFDictionary)
                }
            }.value
        }
    }
}
