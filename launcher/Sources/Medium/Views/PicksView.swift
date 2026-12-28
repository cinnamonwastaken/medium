import SwiftUI

/// Home: games that fit the user's answers. Without answers one line invites to give some, until it is hidden.
/// Like every shelf it runs to the window's edges and brings the page margin itself.
struct PicksShelf: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @AppStorage(Preferences.Key.hidesPicksInvite) private var hidden = false

    /// Whether there is anything to show, for pages that leave out empty rows.
    static func hasContent(_ store: LibraryStore, inviteHidden: Bool) -> Bool {
        !store.picks.isEmpty || (store.taste.isEmpty && !inviteHidden)
    }

    var body: some View {
        if !store.picks.isEmpty {
            PosterShelf(title: L("Für dich"), entries: store.picks) { nav.open($0) }
                .overlay(alignment: .topTrailing) {
                    Button("Geschmack ändern") { nav.open(settings: .taste) }
                        .buttonStyle(QuietButtonStyle(stops: false))
                        .padding(.top, 4).padding(.trailing, ShelfMetrics.margin)
                }
        } else if store.taste.isEmpty, !hidden {
            invitation
        }
    }

    private var invitation: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Für dich").font(.ui(20, .bold)).accessibilityAddTraits(.isHeader)
                Text("Sag Medium, was du gern spielst, dann stehen hier Spiele, die zu dir passen.").font(.ui(14)).foregroundStyle(QuietStyle())
            }
            Spacer(minLength: 20)
            Button("Nicht mehr zeigen") { withAnimation(.smooth(duration: 0.3)) { hidden = true } }.buttonStyle(QuietButtonStyle())
            Button("Fragen beantworten") { nav.open(settings: .taste) }.buttonStyle(SoftButtonStyle())
        }
        .padding(.horizontal, ShelfMetrics.margin)
        .focusable()
        .onKeyPress(.return) { nav.open(settings: .taste); return .handled }
    }
}

extension Preferences.Key {
    static let hidesPicksInvite = "hidesPicksInvite"
}

/// The answers from the welcome screen as compact rows (Settings → Your taste). Changes count at once.
struct TasteQuestions: View {
    @Environment(LibraryStore.self) private var store
    @State private var update: Task<Void, Never>?
    /// One kind of tags at a time.
    @State private var group = TasteTag.groups[0].id

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 24) {
        SettingsCard(L("Dein Geschmack")) {
            SettingsRow(title: L("Dein Name")) {
                TextField("Dein Name", text: $store.taste.name, prompt: Text("Freiwillig"))
                    .textFieldStyle(.plain).labelsHidden().font(.ui(15)).multilineTextAlignment(.trailing).frame(maxWidth: 260)
            }
            question(L("Was du gern spielst"), store.taste.genres.isEmpty ? [] : Taste.Genre.allCases.filter(store.taste.genres.contains).map(\.title)) {
                Choices(options: Taste.Genre.allCases, arrangement: .row, filled: true, title: \.title) { store.taste.genres.contains($0) } pick: { g, _ in
                    store.taste.genres.formSymmetricDifference([g])
                }
            }
            question(L("Was genau"), TasteTag.groups.flatMap(\.tags).filter { store.taste.tags.contains($0.id) }.map(\.title)) {
                VStack(alignment: .leading, spacing: 14) {
                    ChoiceChips(selection: $group, choices: TasteTag.groups.map { ($0.id, $0.title) })
                    if let g = TasteTag.groups.first(where: { $0.id == group }) ?? TasteTag.groups.first {
                        Choices(options: g.tags, arrangement: .row, filled: true, title: \.title) { store.taste.tags.contains($0.id) } pick: { t, _ in
                            store.taste.tags.formSymmetricDifference([t.id])
                        }
                    }
                }
            }
            single(L("Mit wem"), Taste.Company.allCases, \.title, store.taste.company) { store.taste.company = $0 }
            single(L("Wie lange am Stück"), Taste.Pace.allCases, \.title, store.taste.pace) { store.taste.pace = $0 }
            single(L("Worauf du Lust hast"), Taste.Mood.allCases, \.title, store.taste.mood) { store.taste.mood = $0 }
            single(L("Womit du spielst"), Taste.Input.allCases, \.title, store.taste.input) { store.taste.input = $0 }
        }
        if !store.taste.unwanted.isEmpty {
            let n = store.taste.unwanted.count
            SettingsCard {
                SettingsLink(title: n == 1 ? L("Ein Spiel schlägt Medium nicht mehr vor") : L("\(n) Spiele schlägt Medium nicht mehr vor"), text: L("Du hast sie weggeschickt."), value: L("Wieder vorschlagen")) { store.taste.unwanted = [] }
            }
        }
        }
        .onChange(of: store.taste) { old, new in
            if old.input != new.input { Taste.matchTrackpad(from: old.input, to: new.input) }
            var renamed = old
            renamed.name = new.name
            guard renamed != new else { return }   // the name changes no suggestion
            // Goes on when the page closes: the answers are given.
            update?.cancel()
            update = Task {
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { await store.refreshPicks() }
            }
        }
    }

    private func single<O: Identifiable & Equatable>(_ title: String, _ options: [O], _ name: @escaping (O) -> String, _ now: O?,
                                                     _ set: @escaping (O) -> Void) -> some View {
        question(title, now.map { [name($0)] } ?? []) {
            Choices(options: options, arrangement: .row, single: true, filled: true, title: name) { now == $0 } pick: { v, _ in set(v) }
        }
    }

    private func question<A: View>(_ title: String, _ now: [String], @ViewBuilder _ answers: () -> A) -> some View {
        SettingsFold(title: title, value: now.isEmpty ? L("Noch offen") : now.prefix(3).joined(separator: ", ") + (now.count > 3 ? " +\(now.count - 3)" : "")) { answers() }
    }
}

extension Taste {
    /// Who plays on the trackpad gets games adjusted for it; taking the answer back takes that back too.
    /// A layout chosen by hand stays.
    @MainActor static func matchTrackpad(from old: Input?, to new: Input?) {
        guard old != new else { return }
        if new == .trackpad, TrackpadMode.standard.preset == .off { TrackpadMode.standard = TrackpadMode(preset: .auto) }
        if old == .trackpad, TrackpadMode.standard.preset == .auto { TrackpadMode.standard = TrackpadMode(preset: .off) }
    }
}
