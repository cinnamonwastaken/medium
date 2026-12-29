import AppKit
import SwiftUI

/// One page of the settings, in the order of the list. Links name a page.
enum SettingsPage: String, CaseIterable, Identifiable {
    case look, accessibility
    case performance, controllers, trackpad
    case steam
    case windows, runtime, bottles, check
    case you, taste, stats, junior
    case privacy
    case general, storage, help
    var id: String { rawValue }

    var title: String {
        switch self {
        case .performance: L("Beim Spielen")
        case .trackpad: "Trackpad"
        case .controllers: L("Controller")
        case .look: L("Aussehen")
        case .accessibility: L("Bedienungshilfen")
        case .you: L("Du")
        case .taste: L("Dein Geschmack")
        case .stats: L("Statistik")
        case .junior: "Medium Mini"
        case .steam: L("Shops")
        case .windows: "Windows"
        case .runtime: L("Laufzeit")
        case .bottles: L("Flaschen")
        case .check: L("Systemcheck")
        case .storage: L("Speicher")
        case .privacy: L("Datenschutz")
        case .general: "Medium"
        case .help: L("Hilfe")
        }
    }
    var symbol: String {
        switch topic {
        case .performance: "gamecontroller"; case .steam: "storefront"; case .windows: "macwindow"
        case .you: "person"; case .privacy: "lock.open"; case .general: "info.circle"; default: "sparkles"
        }
    }

    /// With Medium Mini on, a child changes how Medium looks and feels, nothing else.
    var isForParents: Bool { ![.trackpad, .controllers, .look, .accessibility, .you, .taste, .stats].contains(self) }

    /// The word in the list a page belongs to.
    var topic: SettingsPage {
        switch self {
        case .accessibility: .look
        case .controllers, .trackpad: .performance
        case .runtime, .bottles, .check: .windows
        case .taste, .stats, .junior: .you
        case .storage, .help: .general
        default: self
        }
    }
    /// Stands on its topic's page as a panel; the others open as a page of their own, one step further in.
    var shown: SettingsPage { [.accessibility, .taste, .runtime, .bottles, .check].contains(self) ? topic : self }
    var isInside: Bool { shown != topic }

    static let topics: [SettingsPage] = [.look, .performance, .steam, .windows, .you, .privacy, .general]
}

/// Settings inside the window: the topics on the left, one topic at a time on the right.
struct SettingsPageView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @FocusState private var focused: Bool
    /// Until the settings close.
    @State private var parentHere = false
    @Namespace private var space
    @State private var text = ""
    @State private var index = SearchIndex<SettingEntry>()
    @State private var chosen = 0

    private var isSearching: Bool { !SearchName(text).isEmpty }
    private func pick(_ by: Int) { chosen = min(max(chosen + by, 0), max(hits.count - 1, 0)) }
    private func openChosen() { if hits.indices.contains(chosen) { open(hits[chosen]) } }
    private var hits: [SettingEntry] { let t = SearchName(text); return t.isEmpty ? [] : index.find(t, limit: 12) }
    private func open(_ s: SettingEntry) { text = ""; focused = true; nav.open(setting: s) }

    private var page: SettingsPage { (nav.settingsPage ?? .look).shown }
    private var topic: SettingsPage { page.topic }

    var body: some View {
        let topic = topic
        // With the keys on the list its panel is white, as everywhere; once they are on the right it steps back.
        let hasKeys = KeyInput.shared.leads && !KeyInput.shared.onControl
        HStack(alignment: .top, spacing: 48) {
            VStack(alignment: .leading, spacing: 16) {
                SettingsField(text: $text, move: pick,
                              open: openChosen, leave: { text = ""; focused = true })
                    .padding(.bottom, 2)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(SettingsPage.topics) { p in
                        TopicWord(title: p.title, symbol: p.symbol, problem: problem(p), selected: p == topic && !isSearching, hasKeys: hasKeys, space: space) { text = ""; show(p) }
                    }
                }
            }
            .frame(width: 226, alignment: .leading)
            .padding(.top, 17)   // the field level with the title
            ZStack {
                if !SearchName(text).isEmpty { SettingsHits(hits: hits, chosen: chosen, text: text, open: open).transition(.opacity) } else {
                SettingsTopic(page: page, asksParents: store.family.isOn && !parentHere && page.isForParents, back: { show(topic) }) { withAnimation(.smooth(duration: 0.3)) { parentHere = true } }
                    .id(page).transition(.opacity)
                }
            }
            .frame(maxWidth: 780, maxHeight: .infinity)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable().focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true; index = SettingsSearch.index(store) }
        .onChange(of: text) { chosen = 0 }
        .animation(.smooth(duration: 0.18), value: SearchName(text).isEmpty)
        .onKeyPress(.upArrow) { if isSearching { pick(-1); return .handled } else { return step(-1) } }
        .onKeyPress(.downArrow) { if isSearching { pick(1); return .handled } else { return step(1) } }
        .onKeyPress(.return) {   // into the topic
            if isSearching { openChosen(); return .handled }
            guard let w = PadInput.front, PageKeys.existing(w)?.walk(.right) == true else { return .ignored }
            return .handled
        }
    }

    /// What needs the user's attention, for the mark next to its word.
    private func problem(_ p: SettingsPage) -> String? {
        switch p {
        case .steam: store.steamSignInExpired ? L("Bitte neu anmelden") : nil
        case .windows:
            if store.checks.contains(where: { $0.state == .fail }) { L("Problem gefunden") }
            else if !store.canRunWindows, !store.rosetta.isBusy { L("Fehlt noch") }
            else { nil }
        default: nil
        }
    }

    /// Past the first topic the key goes on to the bar.
    private func step(_ n: Int) -> KeyPress.Result {
        let all = SettingsPage.topics
        guard let i = all.firstIndex(of: topic), all.indices.contains(i + n) else { return n < 0 ? .ignored : .handled }
        show(all[i + n])
        return .handled
    }

    /// Sets the page directly: changing the topic is no step on the way back.
    private func show(_ p: SettingsPage) {
        guard p != page else { return }
        Haptics.tick()
        withAnimation(.smooth(duration: 0.25)) { nav.settingsPage = p }
    }
}

/// The field above the topics.
private struct SettingsField: View {
    @Binding var text: String
    var move: (Int) -> Void
    var open: () -> Void
    var leave: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Icon("magnifyingglass").font(.ui(14)).foregroundStyle(.white.opacity(0.7)).accessibilityHidden(true)
            SearchField(text: text, prompt: L("Suchen"), changed: { text = $0 }, move: move, open: open, play: open, close: leave, size: 14.5, starts: false)
            if !text.isEmpty {
                Button(action: leave) { Icon("xmark").font(.ui(11, .semibold)).frame(width: 20, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(WordButtonStyle()).accessibilityLabel("Suche löschen").help("Suche löschen")
            }
        }
        .padding(.horizontal, 16).frame(height: 42)
        .background(.white.opacity(text.isEmpty ? 0.08 : 0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(.smooth(duration: 0.15), value: text.isEmpty)
    }
}

/// What the typed words lead to.
private struct SettingsHits: View {
    var hits: [SettingEntry]
    var chosen: Int
    var text: String
    var open: (SettingEntry) -> Void
    @State private var hovering: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(hits.enumerated()), id: \.element.id) { n, s in
                        Button { open(s) } label: {
                            HStack(spacing: 14) {
                                Text(s.title).font(.ui(16, .semibold)).lineLimit(1)
                                Spacer(minLength: 16)
                                Text(s.place).font(.ui(14)).foregroundStyle(QuietStyle()).lineLimit(1)
                            }
                            .padding(.horizontal, 16).frame(height: 46)
                            .background(.white.opacity(n == chosen ? 0.16 : hovering == s.id ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(s.id)
                        .onPointer { hovering = $0 ? s.id : hovering == s.id ? nil : hovering }
                        .accessibilityAddTraits(n == chosen ? .isSelected : [])
                    }
                    if hits.isEmpty { Text("Keine Einstellung passt zu „\(text)“.").font(.ui(16)).foregroundStyle(QuietStyle()).padding(.horizontal, 16).padding(.top, 8) }
                }
                .animation(.smooth(duration: 0.15), value: hovering)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 14).padding(.bottom, 48)
            }
            .scrollIndicators(.never)
            .onChange(of: chosen) { if hits.indices.contains(chosen) { proxy.scrollTo(hits[chosen].id) } }
        }
    }
}

/// Lights a row up once when a search led to it.
private struct SoughtRow: ViewModifier {
    @Environment(Navigation.self) private var nav: Navigation?
    var title: String
    @State private var lit = false
    func body(content: Content) -> some View {
        content
            .background { RoundedRectangle(cornerRadius: SettingsStyle.row, style: .continuous).fill(.white.opacity(lit ? 0.18 : 0)).padding(.horizontal, -SettingsStyle.inset) }
            .background { Color.clear.id("setting " + title) }
            .task(id: nav?.sought) {
                guard let s = nav?.sought, s.row == title else { return }
                // The page is still being built and may begin this anew: only the last one lights up and ends it.
                do { try await Task.sleep(for: .milliseconds(320)) } catch { return }   // the page has scrolled there
                withAnimation(.smooth(duration: 0.25)) { lit = true }
                do { try await Task.sleep(for: .milliseconds(1300)) } catch { lit = false; return }
                nav?.found(s)
                withAnimation(.smooth(duration: 0.7)) { lit = false }
            }
    }
}
extension View {
    /// A place in the settings that the search can lead to. `SettingsRow` and `SettingsToggle` are ones by themselves.
    func isSetting(_ title: String) -> some View { modifier(SoughtRow(title: title)) }
}

private struct TopicWord: View {
    var title: String
    var symbol: String
    var problem: String?
    var selected: Bool
    var hasKeys: Bool
    var space: Namespace.ID
    var action: () -> Void
    @State private var hovering = false
    @Environment(\.moreContrast) private var contrast

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Icon(symbol).font(.ui(18)).frame(width: 24).accessibilityHidden(true)
                    .foregroundStyle(selected && hasKeys ? .black : .white.opacity(selected || hovering ? 1 : 0.7))
                Text(title).font(.ui(16, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(selected && hasKeys ? .black : .white.opacity(selected ? 1 : hovering ? 0.95 : contrast ? 0.88 : 0.66))
                if problem != nil { Circle().fill(.orange).frame(width: 7, height: 7) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 15).frame(height: 46)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(hasKeys ? 1 : 0.16))
                        .matchedGeometryEffect(id: "topic", in: space)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .animation(.smooth(duration: 0.18), value: hasKeys)
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
        .help(problem ?? "")
        .accessibilityLabel(title)
        .accessibilityValue(problem ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SettingsTopic: View {
    var page: SettingsPage
    var asksParents = false
    var back: () -> Void = {}
    var parentCame: () -> Void = {}
    @Environment(Navigation.self) private var nav

    var body: some View {
        ScrollViewReader { proxy in
        VStack(spacing: 0) {   // the explanation has a place of its own: nothing scrolls behind it
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 10) {
                    if page.isInside {
                        Button(action: back) { Icon("chevron.left").font(.ui(20, .semibold)).frame(width: 34, height: 40).contentShape(Rectangle()).keyStop(corner: 10) }
                            .buttonStyle(.plain).accessibilityLabel(page.topic.title).help(page.topic.title).padding(.leading, -8)
                    }
                    Text(page.title).font(.ui(36, .bold)).accessibilityAddTraits(.isHeader)
                }
                .padding(.bottom, -4)
                // A child still reaches the controller and the trackpad.
                if asksParents, page == .performance { SettingsDevices() }
                if asksParents { ParentGate(title: L("Dieser Teil ist für Eltern"), passed: parentCame).padding(.top, 20) } else { content }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 14).padding(.bottom, 48).padding(.horizontal, 20)   // room for the panel of the keys
            .environment(\.hintsBelow, true)
        }
        .keyScrolls()
        .scrollIndicators(.never)
        .softEdges(top: 64, bottom: 30)
        SettingsHintLine()
        }
        .padding(.horizontal, -20)
        .task(id: nav.sought) {
            guard let row = nav.sought?.row else { return }
            // Its rows have to stand first; under "More options" they come a moment later.
            for wait in [60, 200] {
                do { try await Task.sleep(for: .milliseconds(wait)) } catch { return }
                withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo("setting " + row, anchor: .center) }
            }
        }
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .performance: PerformanceSettings()
        case .trackpad: TrackpadSettings()
        case .controllers: ControllerSettings()
        case .look: LookSettings()
        case .you, .taste, .accessibility: YouSettings()
        case .stats: StatsPage()
        case .junior: JuniorSettings()
        case .steam: SteamSettings()
        case .windows, .runtime, .bottles, .check: WindowsSettings()
        case .storage: StorageSettings()
        case .privacy: PrivacySettings()
        case .general: GeneralSettings()
        case .help: HelpSettings()
        }
    }
}

// MARK: - Building blocks

/// One measure for every panel. The highlight of a row is rounder by as much as it stands inside its panel.
enum SettingsStyle {
    static let gap: CGFloat = 6, inset: CGFloat = 14, height: CGFloat = 46
    static let panel: CGFloat = 20, row: CGFloat = panel - gap
}

extension EnvironmentValues {
    /// Explanations stand in the line at the bottom of the settings, for the row the mouse or the keys are on, not under every row.
    @Entry var hintsBelow = false
    /// Buttons in a panel are words with an arrow, so that they all end at the same edge.
    @Entry var inPanel = false
}

/// The explanation of the row one is on.
@MainActor @Observable final class SettingsHint {
    static let shared = SettingsHint()
    private(set) var text = ""
    @ObservationIgnored private var leaving: Task<Void, Never>?
    func show(_ new: String) { leaving?.cancel(); if text != new { text = new } }
    /// Waits a moment: on the way to the next row nothing blinks.
    func leave(_ old: String) {
        guard text == old else { return }
        leaving?.cancel()
        leaving = Task { try? await Task.sleep(for: .milliseconds(220)); if !Task.isCancelled { text = "" } }
    }
}

private struct SettingsHintLine: View {
    var body: some View {
        let text = SettingsHint.shared.text
        Text(text.isEmpty ? " " : text).font(.ui(14)).foregroundStyle(QuietStyle()).lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
            .padding(.horizontal, 20 + SettingsStyle.gap + SettingsStyle.inset).padding(.top, 8).padding(.bottom, 10)
            .animation(.smooth(duration: 0.15), value: text)
            .accessibilityHidden(true)   // every row says it by itself
            .onDisappear { SettingsHint.shared.show("") }
    }
}

extension View {
    /// Something other than a row, in a panel.
    func inRow() -> some View { padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: SettingsStyle.height, alignment: .leading) }
}

/// A soft panel with its rows; the title stands above it.
struct SettingsCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title {
                Text(title).font(.ui(14.5, .semibold)).foregroundStyle(QuietStyle()).accessibilityAddTraits(.isHeader)
                    .padding(.leading, SettingsStyle.gap + SettingsStyle.inset)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SettingsStyle.inset + SettingsStyle.gap).padding(.vertical, SettingsStyle.gap)
                .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: SettingsStyle.panel, style: .continuous))
                .environment(\.inPanel, true)
        }
    }
}

/// The arrow at the end of a row, its tip exactly where a switch ends.
struct RowArrow: View {
    var turned = false
    var body: some View {
        Icon("chevron.right").font(.ui(13, .semibold)).foregroundStyle(QuietStyle()).rotationEffect(.degrees(turned ? 90 : 0))
            .frame(width: 14).padding(.trailing, -3).accessibilityHidden(true)
    }
}

/// Title and what stands at the end of its row. `text` is a state worth seeing at once.
struct SettingsRow<Control: View>: View {
    var title: String
    var text: String? = nil
    var symbol: String? = nil
    /// Told about clicks on the title.
    var tapped: (() -> Void)? = nil
    var beside: AnyView? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 14) {
            if let symbol { Icon(symbol).font(.ui(17)).foregroundStyle(.white).frame(width: 24) }
            VStack(alignment: .leading, spacing: 2) {
                if let tapped { HStack(spacing: 9) { Text(title).font(.ui(15, .semibold)); beside }.contentShape(Rectangle()).onTapGesture(perform: tapped) } else { Text(title).font(.ui(15, .semibold)) }
                if let text { Text(text).font(.ui(13.5)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(minWidth: 190, alignment: .leading)
            .layoutPriority(text == nil ? 1 : 0)   // a title alone never breaks, its control gives way; a sentence may
            Spacer(minLength: 24)
            control.layoutPriority(text == nil ? 0 : 1)
        }
        .padding(.vertical, text == nil ? 0 : 10)
        .frame(minHeight: SettingsStyle.height)
        .isSetting(title)
    }
}

/// A row that is one button as a whole: easier to hit, and the keys light up what they mean.
struct SettingsPress<Label: View>: View {
    var hint: String?
    var action: () -> Void
    @ViewBuilder var label: Label
    @State private var hovering = false
    @State private var chosen = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            label
                .padding(.horizontal, SettingsStyle.inset)
                .contentShape(Rectangle())
                .keyStop(corner: SettingsStyle.row, look: .soft, chosen: $chosen)
        }
        .buttonStyle(.plain)
        .background { RoundedRectangle(cornerRadius: SettingsStyle.row, style: .continuous).fill(.white.opacity(hovering && isEnabled ? 0.07 : 0)) }
        .padding(.horizontal, -SettingsStyle.inset)
        .onPointer { hovering = $0; tell($0) }
        .onChange(of: chosen) { tell(chosen) }
        .animation(.smooth(duration: 0.15), value: hovering)
        .opacity(isEnabled ? 1 : 0.4)
    }
    private func tell(_ on: Bool) { guard let hint else { return }; if on { SettingsHint.shared.show(hint) } else { SettingsHint.shared.leave(hint) } }
}

struct SettingsToggle: View {
    var title: String
    var text: String? = nil
    /// Worth seeing at once, under the title.
    var state: String? = nil
    @Binding var isOn: Bool
    @Environment(\.hintsBelow) private var below
    var body: some View {
        SettingsPress(hint: below ? text : nil) { Haptics.tick(); withAnimation(.smooth(duration: 0.2)) { isOn.toggle() } } label: {
            SettingsRow(title: title, text: state ?? (below ? nil : text)) { SwitchPicture(isOn: isOn) }
        }
        .accessibilityRepresentation { Toggle(title, isOn: $isOn).accessibilityHint(text ?? "") }
    }
}

/// Leads somewhere or does something: the whole row is the button. `state` is worth seeing, `text` explains.
struct SettingsLink: View {
    var title: String
    var state: String? = nil
    var text: String? = nil
    var value: String = ""
    var action: () -> Void
    @Environment(\.hintsBelow) private var below

    var body: some View {
        SettingsPress(hint: below ? text : nil, action: action) {
            SettingsRow(title: title, text: state ?? (below ? nil : text)) {
                HStack(spacing: 10) {
                    Text(value.replacingOccurrences(of: " …", with: "").replacingOccurrences(of: "…", with: "")).font(.ui(15, .medium)).foregroundStyle(QuietStyle()).lineLimit(1)
                    RowArrow()
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel(title).accessibilityValue(state ?? value).accessibilityHint(text ?? "")
        .accessibilityAction { action() }
    }
}

/// A row that opens what belongs to it right below.
struct SettingsFold<Content: View>: View {
    var title: String
    var text: String? = nil
    var state: String? = nil
    var value: String = ""
    var starts = false
    @ViewBuilder var content: Content
    @State private var pressed: Bool?
    @Environment(\.hintsBelow) private var below
    @Environment(\.lessMotion) private var lessMotion

    var body: some View {
        let open = pressed ?? starts
        VStack(alignment: .leading, spacing: 0) {
            SettingsPress(hint: below ? text : nil) { toggle() } label: {
                SettingsRow(title: title, text: state ?? (below ? nil : text)) {
                    HStack(spacing: 10) {
                        Text(value).font(.ui(15, .medium)).foregroundStyle(QuietStyle()).lineLimit(1)
                        RowArrow(turned: open)
                    }
                }
            }
            .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel(title).accessibilityValue(state ?? value).accessibilityHint(text ?? "")
            .accessibilityAction { toggle() }
            if open { content.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2).padding(.bottom, 14).transition(.opacity) }
        }
    }
    private func toggle() { Haptics.tick(); withAnimation(lessMotion ? nil : .smooth(duration: 0.25)) { pressed = !(pressed ?? starts) } }
}

/// One of a few: the row shows what is chosen, a press opens the choices right below it.
struct SettingsChoice<Value: Hashable>: View {
    var title: String
    var text: String? = nil
    var state: String? = nil
    @Binding var selection: Value
    var choices: [(value: Value, title: String)]

    var body: some View {
        SettingsFold(title: title, text: text, state: state, value: choices.first { $0.value == selection }?.title ?? "") {
            ChoiceChips(selection: $selection, choices: choices, fills: true)
        }
    }
}

/// One of many: the list opens as a menu.
struct SettingsPicker<Value: Hashable>: View {
    var title: String
    var text: String? = nil
    @Binding var selection: Value
    var choices: [(value: Value, title: String)]
    var body: some View {
        SettingsRow(title: title) { MenuChoice(title: title, selection: $selection, choices: choices) }
            .help(text ?? "")
            .onPointer { if let text { if $0 { SettingsHint.shared.show(text) } else { SettingsHint.shared.leave(text) } } }
    }
}

/// A switch in white, without its label: the row already names it.
struct PlainSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button { Haptics.tick(); withAnimation(.smooth(duration: 0.2)) { configuration.isOn.toggle() } } label: {
            SwitchPicture(isOn: configuration.isOn)
                .contentShape(Capsule())
                .keyStop(look: .soft)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A switch with its words, for a page's corner.
struct WordSwitch: View {
    var title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { Haptics.tick(); withAnimation(.smooth(duration: 0.2)) { isOn.toggle() } } label: {
            HStack(spacing: 10) { Text(title).font(.ui(14, .medium)).lineLimit(1).fixedSize(); SwitchPicture(isOn: isOn) }
                .contentShape(Capsule())
                .keyStop(look: .soft)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
    }
}

private struct SwitchPicture: View {
    @AppStorage(Preferences.Key.accent) private var accent = Accent.game
    var isOn: Bool

    var body: some View {
        Capsule().fill(isOn ? accent.fill.opacity(0.94) : .white.opacity(0.16))
            .frame(width: 42, height: 25)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(isOn ? accent.ink.opacity(accent.ink == .black ? 0.85 : 1) : .white).padding(3.5)
            }
    }
}

/// A few choices side by side, the chosen one a little lighter.
struct ChoiceChips<Value: Hashable>: View {
    @Binding var selection: Value
    var choices: [(value: Value, title: String)]
    /// As wide as its row, every choice the same width.
    var fills = false
    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var lens

    var body: some View {
        // With large text all words get smaller together.
        if fills { row(1).frame(maxWidth: .infinity) } else { ViewThatFits(in: .horizontal) { row(1); row(0.88); row(0.76); row(0.66) } }
    }

    private func row(_ scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.value) { c in
                let on = c.value == selection
                Button { if !on { Haptics.tick() }; selection = c.value } label: {
                    Text(c.title).font(.ui(13.5 * scale, .medium)).lineLimit(1).minimumScaleFactor(fills ? 0.7 : 1)
                        .opacity(on ? 1 : 0.6)
                        .padding(.horizontal, fills ? 6 : 13 * scale).padding(.vertical, fills ? 8 : 6)
                        .frame(maxWidth: fills ? .infinity : nil)
                        .keyStop(corner: 7)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.2))
                                    .matchedGeometryEffect(id: "lens", in: lens)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .opacity(isEnabled ? 1 : 0.4)
        .animation(.smooth(duration: 0.25), value: selection)
        .fixedSize(horizontal: !fills, vertical: true)
    }
}

/// Rarely used options, closed until asked for.
struct MoreOptions<Content: View>: View {
    @State private var open = false
    @State private var hovering = false
    @Environment(Navigation.self) private var nav: Navigation?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { withAnimation(.smooth(duration: 0.3)) { open.toggle() } } label: {
                HStack(spacing: 7) {
                    Text("Weitere Optionen").font(.ui(14, .medium))
                    Icon("chevron.right").font(.ui(11, .semibold)).foregroundStyle(.white).rotationEffect(.degrees(open ? 90 : 0))
                }
                .foregroundStyle(hovering ? .primary : .secondary)
                .padding(.vertical, 4).padding(.horizontal, 9)
                .contentShape(Rectangle())
                .keyStop(corner: 8)
                .padding(.leading, SettingsStyle.gap + SettingsStyle.inset - 9)
            }
            .buttonStyle(.plain)
            .onPointer { hovering = $0 }
            .accessibilityValue(open ? L("Geöffnet") : L("Geschlossen"))
            if open { SettingsCard { content }.padding(.top, 8).transition(.opacity) }
        }
        .onChange(of: nav?.sought, initial: true) { if nav?.sought?.isRare == true { open = true } }
    }
}

/// A choice among many: a soft button with the chosen words, the list opens as a menu.
struct MenuChoice<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var choices: [(value: Value, title: String)]
    @Environment(\.inPanel) private var inPanel

    var body: some View {
        let now = choices.first { $0.value == selection }?.title ?? ""
        Menu {
            Picker(title, selection: $selection) { ForEach(choices, id: \.value) { Text($0.title).tag($0.value) } }
                .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(now)
                if !inPanel { Icon("chevron.down").font(.system(size: 9, weight: .semibold)) }
            }
        }
        .menuStyle(.button).buttonStyle(SoftButtonStyle(opensMenu: true)).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(title).accessibilityValue(now)
    }
}
