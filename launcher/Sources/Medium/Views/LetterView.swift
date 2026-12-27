import SwiftUI

/// How Medium is made and why, in its developer's own words: a page of the introduction, once after an update for everybody who had Medium before,
/// and under Settings → Privacy. The same words stand in windows/Medium/UI/Letter.cs and, in short, at the top of README.md.
struct Letter: View {
    static var title: String { L("Das solltest du über Medium wissen") }
    private static let key = "letterRead"
    static var isRead: Bool { get { UserDefaults.standard.bool(forKey: key) } set { UserDefaults.standard.set(newValue, forKey: key) } }
    @State private var thanks = false

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            // Two beside each other where there is room.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 40, alignment: .topLeading)], alignment: .leading, spacing: 32) {
                part("sparkles", L("Mit KI gemacht"), L("Allein hätte ich diesen ganzen Code nicht schreiben können. Das macht Claude, eine KI von Anthropic. Von mir kommen die Ideen, ich teste, was dabei entsteht, und entscheide, was in Medium landet."))
                part("person", L("Wenn das nichts für dich ist"), L("Über KI denkt jeder anders, und das ist in Ordnung. Wenn du keinen Code von einer KI nutzen möchtest, musst du Medium nicht verwenden. Mir ist nur wichtig, dass du es vorher weißt."))
                part("hammer", L("Noch immer ein Hobby"), L("Die meisten Spiele, die ich spielen wollte, liefen nur auf Windows. So fing es an. Medium ist kostenlos und noch eine Beta, und jedes Feedback macht es besser."))
                part("heart", L("Danke"), L("An alle hinter Wine, DXMT, DXVK, FEX und den vielen anderen offenen Projekten, die in Medium stecken."), people: true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Vom Entwickler von Medium").font(.ui(14, .semibold))
                Text("Der Code ist öffentlich auf GitHub. Medium gehört nicht zu Anthropic und wird nicht von Anthropic unterstützt.").font(.ui(13))
            }
            .foregroundStyle(QuietStyle())
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 900, alignment: .leading)
        .onAppear { Self.isRead = true }
        .sheet(isPresented: $thanks) {
            SheetFrame("", width: 700, height: 600) { SpecialThanks() }
        }
    }

    private func part(_ icon: String, _ title: String, _ words: String..., people: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Icon(icon).font(.system(size: 25)).frame(width: 28, height: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.ui(19, .semibold)).accessibilityAddTraits(.isHeader)
                ForEach(words, id: \.self) { Text($0).font(.ui(15)).lineSpacing(3).opacity(0.85).fixedSize(horizontal: false, vertical: true) }
                if people { Button("Die Menschen dahinter") { thanks = true }.buttonStyle(SoftButtonStyle()).padding(.top, 6) }
            }
        }
    }
}

struct LetterSheet: View {
    var body: some View { SheetFrame(L("Wie Medium entsteht"), width: 900, height: 560) { Letter() } }
}
