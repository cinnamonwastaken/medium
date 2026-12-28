import AppKit
import SwiftUI

/// One page of the settings, in the order of the list. Links name a page.
enum SettingsPage: String, CaseIterable, Identifiable {
    case performance, trackpad, controllers
    case look, accessibility, taste, stats, junior
    case steam, windows, runtime, bottles, check, storage, privacy, general, help
    var id: String { rawValue }

    var title: String {
        switch self {
        case .performance: L("Leistung")
        case .trackpad: "Trackpad"
        case .controllers: L("Controller")
        case .look: L("Aussehen und Töne")
        case .accessibility: L("Bedienungshilfen")
        case .taste: L("Dein Geschmack")
        case .stats: L("Statistik")
        case .junior: "Medium Mini"
        case .steam: "Steam"
        case .windows: "Windows"
        case .runtime: L("Laufzeit")
        case .bottles: L("Flaschen")
        case .check: L("Systemcheck")
        case .storage: L("Speicher")
        case .privacy: L("Datenschutz")
        case .general: L("Allgemein")
        case .help: L("Hilfe")
        }
    }

    /// With Medium Mini on, a child changes how Medium looks and feels, nothing else.
    var isForParents: Bool { ![.trackpad, .controllers, .look, .accessibility, .taste, .stats].contains(self) }

    /// What Windows games need is one topic; links to its parts lead there.
    var topic: SettingsPage { [.runtime, .bottles, .check].contains(self) ? .windows : self }

    /// The list on the left: playing, yours, accounts and Mac.
    static let groups: [[SettingsPage]] = [[.performance, .trackpad, .controllers], [.look, .accessibility, .taste, .stats, .junior], [.steam], [.windows, .storage, .privacy, .general, .help]]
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

    private var topic: SettingsPage { (nav.settingsPage ?? .performance).topic }

    var body: some View {
        let topic = topic
        // With the keys on the list its panel is white, as everywhere; once they are on the right it steps back.
        let hasKeys = KeyInput.shared.leads && !KeyInput.shared.onControl
        HStack(alignment: .top, spacing: 60) {
            VStack(alignment: .leading, spacing: 16) {
                SettingsField(text: $text, move: pick,
                              open: openChosen, leave: { text = ""; focused = true })
                    .padding(.bottom, 2)
                ForEach(SettingsPage.groups, id: \.self) { group in
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(group) { p in
                            TopicWord(title: p.title, problem: problem(p), selected: p == topic && !isSearching, hasKeys: hasKeys, space: space) { text = ""; show(p) }
                        }
                    }
                }
            }
            .frame(width: 212, alignment: .leading)
            .padding(.top, 17)   // the field level with the title
            ZStack {
                if !SearchName(text).isEmpty { SettingsHits(hits: hits, chosen: chosen, text: text, open: open).transition(.opacity) } else {
                SettingsTopic(page: topic, asksParents: store.family.isOn && !parentHere && topic.isForParents) { withAnimation(.smooth(duration: 0.3)) { parentHere = true } }
                    .id(topic).transition(.opacity)
                }
            }
            .frame(maxWidth: 700, maxHeight: .infinity)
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
        let all = SettingsPage.groups.flatMap { $0 }
        guard let i = all.firstIndex(of: topic), all.indices.contains(i + n) else { return n < 0 ? .ignored : .handled }
        show(all[i + n])
        return .handled
    }

    /// Sets the page directly: changing the topic is no step on the way back.
    private func show(_ p: SettingsPage) {
        guard p != topic else { return }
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
        .padding(.horizontal, 12).frame(height: 36)
        .background(.white.opacity(text.isEmpty ? 0.08 : 0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .animation(.smooth(duration: 0.15), value: text.isEmpty)
        .padding(.leading, -14)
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
            .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(lit ? 0.18 : 0)).padding(.horizontal, -12).padding(.vertical, -8) }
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
    var problem: String?
    var selected: Bool
    var hasKeys: Bool
    var space: Namespace.ID
    var action: () -> Void
    @State private var hovering = false
    @Environment(\.moreContrast) private var contrast

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.ui(16, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(selected && hasKeys ? .black : .white.opacity(selected ? 1 : hovering ? 0.95 : contrast ? 0.88 : 0.66))
                if problem != nil { Circle().fill(.orange).frame(width: 7, height: 7) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(height: 36)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(hasKeys ? 1 : 0.16))
                        .matchedGeometryEffect(id: "topic", in: space)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .padding(.leading, -14)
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
    var parentCame: () -> Void = {}
    @Environment(Navigation.self) private var nav

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(page.title).font(.ui(32, .bold)).accessibilityAddTraits(.isHeader)
                if asksParents { ParentGate(title: L("Dieser Teil ist für Eltern"), passed: parentCame).padding(.top, 20) } else { content }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 14).padding(.bottom, 48).padding(.horizontal, 20)   // room for the panel of the keys
        }
        .keyScrolls()
        .scrollIndicators(.never)
        .softEdges(top: 64, bottom: 30)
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
        case .accessibility: AccessibilitySettings()
        case .taste: TasteQuestions()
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

/// A group of rows, directly on the art.
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Group(subviews: content) { rows in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    row.padding(.vertical, 12)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Title, one plain sentence, and the control on the right.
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
            VStack(alignment: .leading, spacing: 3) {
                if let tapped { HStack(spacing: 9) { Text(title).font(.ui(15, .semibold)); beside }.contentShape(Rectangle()).onTapGesture(perform: tapped) } else { Text(title).font(.ui(15, .semibold)) }
                if let text { Text(text).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(minWidth: 190, alignment: .leading)
            .layoutPriority(text == nil ? 1 : 0)   // a title alone never breaks, its control gives way; a sentence may
            Spacer(minLength: 24)
            control.layoutPriority(text == nil ? 0 : 1)
        }
        .isSetting(title)
    }
}

struct SettingsToggle: View {
    var title: String
    var text: String? = nil
    @Binding var isOn: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        // The whole row is the switch: easier to hit, and the keys light up what they mean.
        Button { Haptics.tick(); withAnimation(.smooth(duration: 0.2)) { isOn.toggle() } } label: {
            SettingsRow(title: title, text: text) { SwitchPicture(isOn: isOn) }
                .contentShape(Rectangle())
                .keyStop(corner: 14, look: .soft)
        }
        .buttonStyle(.plain)
        .background { if hovering { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)).padding(.horizontal, -12).padding(.vertical, -8) } }
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityRepresentation { Toggle(title, isOn: $isOn).accessibilityHint(text ?? "") }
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
    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var lens

    var body: some View {
        // With large text all words get smaller together.
        ViewThatFits(in: .horizontal) { row(1); row(0.88); row(0.76); row(0.66) }
    }

    private func row(_ scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.value) { c in
                let on = c.value == selection
                Button { if !on { Haptics.tick() }; selection = c.value } label: {
                    Text(c.title).font(.ui(13.5 * scale, .medium)).lineLimit(1)
                        .opacity(on ? 1 : 0.6)
                        .padding(.horizontal, 13 * scale).padding(.vertical, 6)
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
        .fixedSize()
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
                .padding(.horizontal, -9)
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

    var body: some View {
        let now = choices.first { $0.value == selection }?.title ?? ""
        Menu {
            Picker(title, selection: $selection) { ForEach(choices, id: \.value) { Text($0.title).tag($0.value) } }
                .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(now)
                Icon("chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .menuStyle(.button).buttonStyle(SoftButtonStyle()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(title).accessibilityValue(now)
    }
}
