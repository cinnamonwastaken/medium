import SwiftUI

/// "Fits my life" and "Speaks my language", two short lines below the description. Nothing at all when Steam says nothing.
struct ComfortPart: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage(Comfort.languageKey) private var chosen = ""
    var appID: Int
    @State private var facts: GameFacts?
    @State private var all = false
    @State private var languages = false
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        let language = Comfort.own(chosen: chosen, medium: Preferences.language, system: Locale.preferredLanguages)
        let features = Comfort.features(facts?.features), main = features.filter(Comfort.main.contains)
        let shown = all ? features : main
        let speech = facts.flatMap { Comfort.speech($0, language: language) }
        let empty = features.isEmpty && speech == nil
        ZStack(alignment: .topLeading) {   // a Group without content would never start its task
            if !empty {
                VStack(alignment: .leading, spacing: 8) {
                    if !features.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            if !shown.isEmpty {
                                Text(shown.map(\.title).joined(separator: " · ")).fixedSize(horizontal: false, vertical: true)
                            }
                            if features.count > main.count { more(all ? L("Weniger anzeigen") : L("Alle anzeigen"), open: $all) }
                        }
                    }
                    if let facts, let speech {
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(Comfort.line(speech, language: language)).fixedSize(horizontal: false, vertical: true)
                            if !Comfort.listed(facts).isEmpty { more(languages ? L("Weniger anzeigen") : L("Alle Sprachen"), open: $languages) }
                        }
                        if languages {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 28, alignment: .topLeading)], alignment: .leading, spacing: 5) {
                                ForEach(Comfort.listed(facts), id: \.self) { l in
                                    if let s = Comfort.speech(facts, language: l) {
                                        Text(Comfort.line(s, language: l)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.2).delay(0.18)), removal: .opacity.animation(.smooth(duration: 0.1))))
                        }
                    }
                }
                .font(.ui(14)).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, empty ? -34 : 0)   // empty: no gap on the page
        .task(id: appID) {
            facts = nil; all = false; languages = false
            let found = await store.shop.item(appID)?.facts
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { facts = found } }
        }
    }

    private func more(_ title: String, open: Binding<Bool>) -> some View {
        Button(title) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { open.wrappedValue.toggle() } }
            .buttonStyle(QuietButtonStyle()).fixedSize()
    }
}

/// On a paid game of one's own, while Steam would usually still take it back.
struct RefundLine: View {
    @Environment(LibraryStore.self) private var store
    var appID: Int
    @State private var paid = false

    var body: some View {
        let clock = store.refundClock(appID)
        ZStack(alignment: .topLeading) {
            if let clock, paid {
                Button { Links.open(Refund.page(appID), "Steam") } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Icon(clock.urgent ? "hourglass.bottomhalf.filled" : "arrow.uturn.backward").accessibilityHidden(true)
                        Text(L("Rückgabe normalerweise bis etwa \(clock.day) · noch \(exactTime(clock.left)) Spielzeit"))
                            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        Icon("arrow.up.forward").font(.system(size: 11)).accessibilityHidden(true)
                    }
                    .font(.ui(14, clock.urgent ? .bold : .regular))
                }
                .buttonStyle(QuietButtonStyle(chosen: clock.urgent))
                .help("Öffnet die Hilfeseite von Steam. Ob du dein Geld zurückbekommst, entscheidet Steam.")
            }
        }
        .padding(.bottom, clock != nil && paid ? 0 : -34)
        .task(id: "\(appID) \(clock != nil)") {
            paid = false
            guard clock != nil, let item = await store.shop.item(appID), !Task.isCancelled else { return }
            paid = !item.isFree
        }
    }
}
