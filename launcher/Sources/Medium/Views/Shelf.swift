import AppKit
import SwiftUI

extension View {
    /// A row that scrolls sideways runs out softly in the page margin instead of being cut off.
    func fadesAtSides() -> some View {
        mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: ShelfMetrics.margin - 6)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: ShelfMetrics.margin - 6)
            }
        }
    }
}

/// A titled row of covers, scrolled sideways. The whole row is one focus target: left and right move
/// through it, Return or Space opens, up and down are left to the page.
/// It runs to the window's edges and brings the page margin itself: pages give it no horizontal padding.
struct PosterShelf<Menu: View>: View {
    var title: String
    var entries: [CatalogEntry]
    /// "Alle anzeigen", when there is more than the row shows.
    var all: (() -> Void)?
    var open: (CatalogEntry) -> Void
    var menu: (CatalogEntry) -> Menu

    @State private var choice = ShelfChoice()
    @FocusState private var focused: Bool
    @Environment(\.lessMotion) private var reduceMotion

    /// `menu`: what a right click on a cover offers.
    init(title: String, entries: [CatalogEntry], all: (() -> Void)? = nil, open: @escaping (CatalogEntry) -> Void,
         @ViewBuilder menu: @escaping (CatalogEntry) -> Menu) {
        self.title = title; self.entries = entries; self.all = all; self.open = open; self.menu = menu
    }

    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ShelfHeader(title: title, all: all).padding(.horizontal, ShelfMetrics.margin)
                ScrollViewReader { proxy in row(proxy) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
    }

    private func row(_ proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: ShelfMetrics.gap) {
                ForEach(entries) { e in
                    ShelfItem(entry: e, state: choice.state(e.id), hover: { choice.hover(e.id, $0) },
                              open: { choice.choose(e.id, in: title); open(e) }, menu: menu)
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, ShelfMetrics.room)   // for the chosen cover, which is a little larger
        }
        .contentMargins(.horizontal, ShelfMetrics.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .scrollIndicators(.never)
        .onScrollGeometryChange(for: ShelfChoice.Span.self) { ShelfChoice.Span($0) } action: { choice.scrolled($1) }
        .onScrollPhaseChange { _, phase in if phase == .interacting { choice.target = nil } }
        .fadesAtSides()
        .overlay(alignment: .top) {
            ShelfArrows(choice: choice) { step in show(choice.first + step * max(choice.fitting - 1, 1), proxy) }
        }
        .onPointer { choice.pointerInside($0) }
        .keyRow($focused)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
            move(press.key == .leftArrow ? -1 : 1, proxy, held: press.phase == .repeat)
            return .handled
        }
        .onKeyPress(keys: [.return, .space], phases: [.down, .repeat]) { press in
            guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
            if press.phase == .down, let e = entries.first(where: { $0.id == choice.current }) {
                choice.choose(e.id, in: title)
                open(e)
            }
            return .handled
        }
        .onChange(of: focused) { _, now in
            if now, let i = KeyAim.enter(first: choice.first, fitting: choice.fitting, count: entries.count) { choice.byKeys(entries[i].id, in: title) }
            // Up and down go on from the chosen cover, not from the middle of the row.
            if now, KeyAim.x == nil, let i = index(of: choice.current) { KeyAim.x = KeyAim.middle(of: max(i - choice.first, 0)) }
            choice.setActive(now)
            // Not under a pointer: the cover being clicked must stay where it is.
            if now, choice.hovered == nil, let i = index(of: choice.id) { reveal(i, proxy) }
        }
        .onChange(of: entries.map(\.id), initial: true) { old, new in
            choice.settle(new, title: title)
            // Back on a page: the row stands where it was.
            if old == new, let i = index(of: choice.id), i > 0 { reveal(i, proxy, nil) }
        }
    }

    private func index(of id: String?) -> Int? { entries.firstIndex { $0.id == id } }

    private func move(_ step: Int, _ proxy: ScrollViewProxy, held: Bool) {
        let from = index(of: choice.current) ?? 0, to = min(max(from + step, 0), entries.count - 1)
        guard entries.indices.contains(to) else { return }
        choice.byKeys(entries[to].id, in: title)
        // A held key: short, even steps that run two covers ahead, else the chosen one leaves the window.
        if held { reveal(to, proxy, .linear(duration: 0.07), ahead: min(2, (choice.fitting - 1) / 2)) } else { reveal(to, proxy) }
        KeyAim.x = KeyAim.middle(of: to - choice.first)
    }

    /// Scrolls by whole covers, and only as far as needed to show this one.
    private func reveal(_ i: Int, _ proxy: ScrollViewProxy, _ animation: Animation? = .smooth(duration: 0.28), ahead: Int = 0) {
        let first = choice.first
        if i - ahead < first { show(i - ahead, proxy, animation) }
        else if i + ahead > first + choice.fitting - 1 { show(i + ahead - choice.fitting + 1, proxy, animation) }
    }

    /// Puts cover `i` at the page margin.
    private func show(_ i: Int, _ proxy: ScrollViewProxy, _ animation: Animation? = .smooth(duration: 0.28)) {
        let i = min(max(i, 0), max(entries.count - choice.fitting, 0))
        guard entries.indices.contains(i) else { return }
        choice.target = i
        withAnimation(reduceMotion ? nil : animation) { proxy.scrollTo(entries[i].id, anchor: .leading) }
    }
}

extension PosterShelf where Menu == EmptyView {
    init(title: String, entries: [CatalogEntry], all: (() -> Void)? = nil, open: @escaping (CatalogEntry) -> Void) {
        self.init(title: title, entries: entries, all: all, open: open) { _ in EmptyView() }
    }
}

/// The column the keys are in, from the window's left edge. Up and down keep it, also through shelves and short rows.
@MainActor
enum KeyAim {
    static var x: CGFloat?
    /// The next shelf to get the keys gets them from above or below.
    static var entering = false

    static func middle(of place: Int) -> CGFloat { ShelfMetrics.margin + CGFloat(place) * (ShelfMetrics.cover + ShelfMetrics.gap) + ShelfMetrics.cover / 2 }

    /// The cover straight below or above; nil: the shelf stays on its own choice.
    static func enter(first: Int, fitting: Int, count: Int) -> Int? {
        defer { entering = false }
        guard entering, let x, count > 0 else { return nil }
        let place = Int(((x - middle(of: 0)) / (ShelfMetrics.cover + ShelfMetrics.gap)).rounded())
        return min(first + min(max(place, 0), max(fitting - 1, 0)), count - 1)
    }
}

enum ShelfMetrics {
    static let margin: CGFloat = 40
    static let gap: CGFloat = 18
    static let cover: CGFloat = 150
    static let room: CGFloat = 8
}

/// Which cover of a row is chosen, and where the row stands. Each cover has a small state of its own,
/// so a step redraws the two covers it concerns and nothing else.
@MainActor @Observable
final class ShelfChoice {
    @MainActor @Observable
    final class CoverState { fileprivate(set) var lit = false }

    /// The part of a row that shows.
    struct Span: Equatable {
        var first = 0, fitting = 1
        var before = false, after = false

        init() {}
        init(_ g: ScrollGeometry) {
            let step = ShelfMetrics.cover + ShelfMetrics.gap
            let x = g.contentOffset.x + g.contentInsets.leading
            let width = g.containerSize.width   // without the margins
            first = max(Int((x / step).rounded()), 0)
            fitting = max(Int((width + ShelfMetrics.gap) / step), 1)
            before = x > 4
            after = x + width < g.contentSize.width - 4
        }
    }

    /// Only the arrow buttons read these.
    private(set) var pointer = false
    private(set) var before = false
    private(set) var after = false

    @ObservationIgnored private(set) var id: String?
    @ObservationIgnored private(set) var hovered: String?
    @ObservationIgnored private(set) var fitting = 1
    /// Where a running scroll will end: a held key counts from there.
    @ObservationIgnored var target: Int?
    @ObservationIgnored private var standing = 0
    @ObservationIgnored private var active = false
    @ObservationIgnored private var states: [String: CoverState] = [:]
    @ObservationIgnored private var lit: String?
    /// The pointer rested here while keys were used: covers passing beneath it don't count as hovered.
    @ObservationIgnored private var parked: CGPoint?

    /// The last choice per row, for the way back to a page.
    private static var remembered: [String: String] = [:]

    var first: Int { target ?? standing }
    /// What Return opens and the arrow keys start from: the cover that is lit.
    var current: String? { hovered ?? id }

    func state(_ id: String) -> CoverState {
        if let s = states[id] { return s }
        let s = CoverState()
        states[id] = s
        return s
    }

    func scrolled(_ s: Span) {
        standing = s.first; fitting = s.fitting
        if before != s.before { before = s.before }
        if after != s.after { after = s.after }
    }

    func pointerInside(_ on: Bool) {
        withAnimation(.smooth(duration: 0.2)) { pointer = on }
        if !on { hovered = nil; light() }
    }

    func hover(_ id: String, _ on: Bool) {
        if on {
            guard hovered != id, parked != NSEvent.mouseLocation else { return }
            parked = nil; hovered = id
        } else {
            guard hovered == id else { return }
            hovered = nil
        }
        light()
    }

    func setActive(_ on: Bool) {
        active = on
        if on, let hovered { id = hovered }
        light()
    }

    func choose(_ id: String, in title: String) {
        self.id = id
        Self.remembered[title] = id
        light()
    }

    func byKeys(_ id: String, in title: String) {
        hovered = nil; parked = NSEvent.mouseLocation
        choose(id, in: title)
    }

    /// The list is new or changed: stay on the cover, or start at the first one.
    func settle(_ ids: [String], title: String) {
        let known = Set(ids)
        states = states.filter { known.contains($0.key) }
        if let h = hovered, !known.contains(h) { hovered = nil }
        if id.map(known.contains) != true { id = Self.remembered[title].flatMap { known.contains($0) ? $0 : nil } ?? ids.first }
        light()
    }

    private func light() {
        let now = hovered ?? (active ? id : nil)
        guard now != lit else { return }
        if let lit { states[lit]?.lit = false }
        if let now { state(now).lit = true }
        lit = now
    }
}

private struct ShelfHeader: View {
    var title: String
    var all: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.ui(20, .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 20)
            if let all {
                Button("Alle anzeigen", action: all)
                    .buttonStyle(.plain)
                    .font(.ui(14))
                    .foregroundStyle(hovering ? .primary : .secondary)
                    .onPointer { hovering = $0 }.animation(.smooth(duration: 0.15), value: hovering)
                    .accessibilityHint(title)
            }
        }
    }
}

/// Arrows at both ends for people with a mouse, while the pointer is over the row.
private struct ShelfArrows: View {
    var choice: ShelfChoice
    var page: (Int) -> Void

    var body: some View {
        HStack {
            if choice.pointer, choice.before { arrow("chevron.left", L("Zurückblättern"), -1) }
            Spacer(minLength: 0)
            if choice.pointer, choice.after { arrow("chevron.right", L("Weiterblättern"), 1) }
        }
        .padding(.horizontal, 10)
        .frame(height: ShelfMetrics.cover * 1.5 + 2 * ShelfMetrics.room)
        .accessibilityHidden(true)   // VoiceOver walks through the covers themselves
    }

    private func arrow(_ symbol: String, _ title: String, _ step: Int) -> some View {
        ArtCircleButton(title: title, systemImage: symbol) { page(step) }
            .focusable(false)
            .transition(.opacity)
    }
}

/// A cover in a row. Reads only its own state.
private struct ShelfItem<Menu: View>: View {
    var entry: CatalogEntry
    var state: ShelfChoice.CoverState
    var hover: (Bool) -> Void
    var open: () -> Void
    var menu: (CatalogEntry) -> Menu

    var body: some View {
        let cover = ShelfCover(entry: entry, chosen: state.lit, onHover: hover, open: open)
        if Menu.self == EmptyView.self { cover } else { cover.contextMenu { menu(entry) } }
    }
}

/// One cover, 2:3. The chosen or hovered one grows a little, gets a ring and shows its name; the space
/// for the name is always there. For rows and grids alike.
struct ShelfCover: View {
    var entry: CatalogEntry
    /// Chosen with the keyboard.
    var chosen = false
    /// nil: as wide as the grid's column.
    var width: CGFloat? = ShelfMetrics.cover
    /// In a grid without keys of its own: the arrow keys go from cover to cover.
    var isStop = false
    /// Set when the parent decides which cover is lit; else the cover lights up under the pointer itself.
    var onHover: ((Bool) -> Void)? = nil
    var open: () -> Void

    @State private var hovering = false
    /// The arrow keys stand on it.
    @State private var keyed = false
    @Environment(\.lessMotion) private var reduceMotion

    var body: some View {
        let lit = chosen || hovering || keyed
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 11) {
                Color.clear
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { PosterArt(source: entry.art, name: entry.name) }
                    .juniorLock(entry)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.12)) }
                    .scaleEffect(lit ? 1.07 : 1)
                    .shadow(color: .black.opacity(lit ? 0.45 : 0), radius: 14, y: 8)
                VStack(alignment: .leading, spacing: 1) {
                    GlidingName(entry.name, on: lit).font(.ui(14, .semibold))
                    if let tag = entry.tag {
                        HStack(spacing: 6) {
                            PriceText(tag: tag)
                            Spacer(minLength: 0)
                            Icon(tag.level.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                .help(tag.level.title).accessibilityHidden(true)
                        }
                    } else {
                        Text(note).font(.ui(12)).foregroundStyle(QuietStyle())
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(lit || entry.tag != nil ? 1 : 0)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)   // the row or grid has the focus
        .background { if isStop { KeyStopAnchor(corner: nil, look: .grow, enabled: true) { keyed = $0 }.accessibilityHidden(true) } }
        .animation(.smooth(duration: 0.18), value: lit)
        .onContinuousHover { phase in
            let on = if case .active = phase { !KeyInput.shared.leads } else { false }
            if let onHover { onHover(on) } else if hovering != on { hovering = on }
        }
        .onChange(of: KeyInput.shared.leads) { _, leads in if leads { if let onHover { onHover(false) } else { hovering = false } } }
        .help(entry.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.name)
        .accessibilityValue(note)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { open() }
    }

    private var note: String { if let t = entry.tag { return "\(t.price), \(t.level.title)" }; return entry.owned && !entry.installed ? L("Nicht installiert") : entry.detail }
}
