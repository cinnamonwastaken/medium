import Network
import SwiftUI

/// Where an arrow key leads in rows of `columns` items; nil when there is nothing in that direction.
func arrowTarget(_ key: KeyEquivalent, from i: Int?, columns: Int, count: Int) -> Int? {
    guard count > 0 else { return nil }
    guard let i, i < count else { return 0 }
    let to: Int
    switch key {
    case .leftArrow: guard columns == 0 || i % columns > 0 else { return nil }; to = i - 1
    case .rightArrow: guard columns == 0 || i % columns < columns - 1 else { return nil }; to = i + 1
    case .upArrow: guard columns > 0 else { return nil }; to = i - columns
    // Into a last row that is shorter than the others.
    case .downArrow: guard columns > 0 else { return nil }; to = i / columns < (count - 1) / columns ? min(i + columns, count - 1) : count
    default: return nil
    }
    return (0..<count).contains(to) ? to : nil
}

/// Answers as plain words; the chosen ones stand on white. A click or Space picks, arrow keys move.
/// With one answer only, the arrow keys move the answer itself.
struct Choices<Option: Identifiable>: View {
    /// `line`: one row that scrolls sideways.
    enum Arrangement { case list, grid, row, line }

    var options: [Option]
    var arrangement: Arrangement
    var single = false
    var takesFocus = false
    /// Every answer has a quiet pill of its own, so they stand in line.
    var filled = false
    var title: (Option) -> String
    /// A few more words next to the answer; lists only.
    var detail: (Option) -> String = { _ in "" }
    var isOn: (Option) -> Bool
    /// `true` when it was a click or Space, `false` when an arrow key passed over it.
    var pick: (Option, Bool) -> Void

    @State private var cursor: Int?
    /// The keys moved the mark. A click leaves none behind.
    @State private var byKeys = false
    @State private var width: CGFloat = 760
    @FocusState private var focused: Bool
    @Namespace private var space
    @Environment(\.lessMotion) private var reduceMotion

    private var columns: Int {
        switch arrangement { case .list: 1; case .row, .line: 0; case .grid: max(2, Int(width / 184)) }
    }

    var body: some View {
        layout
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .focusable(!stops)
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { move($0.key) }
            .onKeyPress(.space) {
                guard let i = place, options.indices.contains(i) else { return .ignored }
                choose(options[i])
                return .handled
            }
            .onChange(of: focused) { if !focused { cursor = nil } }
            .onAppear { if takesFocus, !stops { focused = true } }
    }

    /// Many answers: each is a control of its own, so Return and a controller's button pick it.
    private var stops: Bool { !single && arrangement == .grid }

    @ViewBuilder private var layout: some View {
        switch arrangement {
        case .list:
            VStack(alignment: .leading, spacing: 6) { items }.frame(maxWidth: .infinity, alignment: .leading)
        case .grid:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .leading), count: columns), alignment: .leading, spacing: 10) { items }
        case .row:
            WrapLayout(spacing: 6) { items }.frame(maxWidth: .infinity, alignment: .leading)
        case .line:
            ScrollView(.horizontal) { HStack(spacing: 2) { items } }.scrollIndicators(.never).scrollClipDisabled()
        }
    }

    private var items: some View {
        ForEach(Array(options.enumerated()), id: \.element.id) { i, o in
            ChoiceWord(isStop: arrangement == .line || arrangement == .row || stops, title: title(o), detail: arrangement == .list ? detail(o) : "", on: isOn(o), marked: !single && focused && byKeys && cursor == i, large: arrangement == .list || arrangement == .grid, filled: filled,
                       size: arrangement == .list ? 20 : arrangement == .grid ? 17 : 13,
                       match: single && !reduceMotion ? space : nil) {
                cursor = i; byKeys = false
                choose(o)
            }
        }
    }

    /// Where the keys stand: on the answer itself, or on the mark that moves freely.
    private var place: Int? { single ? options.firstIndex(where: isOn) ?? 0 : cursor }

    private func choose(_ o: Option) { Haptics.tick(); withAnimation(.smooth(duration: 0.25)) { pick(o, true) } }

    private func move(_ key: KeyEquivalent) -> KeyPress.Result {
        // Up and down belong to the page when the answers are one row.
        if arrangement == .row || arrangement == .line, key == .upArrow || key == .downArrow { return .ignored }
        let from = single ? options.firstIndex(where: isOn) : cursor
        guard let to = arrowTarget(key, from: from, columns: columns, count: options.count) else { return .handled }
        if single { withAnimation(.smooth(duration: 0.25)) { pick(options[to], false) } } else { cursor = to; byKeys = true }
        return .handled
    }
}

/// One line of words has no focus of its own on a page: the keys go through it.
private struct StopIf: ViewModifier {
    var on: Bool
    var look: KeyLook
    @Binding var rival: Bool
    func body(content: Content) -> some View { if on { content.keyStop(look: look, rival: $rival) } else { content } }
}

/// Gives way a little under the finger.
private struct PressIn: ButtonStyle {
    @Environment(\.lessMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}

private struct ChoiceWord: View {
    var isStop = false
    var title: String
    var detail: String
    var on: Bool
    var marked: Bool
    var large: Bool
    var filled = false
    var size: CGFloat
    var match: Namespace.ID?
    var action: () -> Void
    @State private var hovering = false
    @State private var rival = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                word
                if !detail.isEmpty { Text(detail).font(.ui(14)).foregroundStyle(QuietStyle()) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressIn())
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var word: some View {
        Text(title)
            .font(.ui(size, .semibold))
            .lineLimit(1)
            .foregroundStyle(on ? rival ? .white : .black : .white.opacity(hovering || marked ? 1 : 0.7))
            .padding(.trailing, large && on ? 21 : 0)
            .overlay(alignment: .trailing) { if large { Tick(on: on).foregroundStyle(on ? rival ? .white : .black : .clear) } }
            .padding(.horizontal, large ? 18 : 12)
            .frame(height: large ? size * 2.3 : 28)
            .background {
                if on {
                    let fill = Color.white.opacity(rival ? 0.3 : 1)
                    if let match { Capsule().fill(fill).matchedGeometryEffect(id: "on", in: match) } else { Capsule().fill(fill) }
                }
            }
            .background { if filled, !on { Capsule().fill(.white.opacity(hovering ? 0.16 : 0.09)) } }
            .background { if marked, !on { Capsule().fill(.white.opacity(0.26)) } }
            .scaleEffect(marked && on ? 1.06 : 1)
            .modifier(StopIf(on: isStop, look: on ? .grow : .panel, rival: $rival))
    }
}

/// Covers to pick from, as many as one likes: a grid that scrolls, or one row.
struct CoverChoices: View {
    var entries: [CatalogEntry]
    var oneRow = false
    var takesFocus = false
    /// They come from the middle one after another, like cards.
    var dealt = false
    var isOn: (CatalogEntry) -> Bool
    var pick: (CatalogEntry) -> Void

    @State private var cursor: Int?
    @State private var width: CGFloat = 760
    @FocusState private var focused: Bool
    private static let gap: CGFloat = 16

    /// 0 = one endless row.
    private var columns: Int { oneRow ? 0 : max(3, Int((width + Self.gap) / (112 + Self.gap))) }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(oneRow ? .horizontal : .vertical) {
                Group {
                    if oneRow {
                        LazyHStack(spacing: 12) { covers.frame(width: 84) }
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: columns), spacing: Self.gap) { covers }
                    }
                }
                .padding(5)   // room for the outline
            }
            .scrollIndicators(.never)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                if oneRow, press.key == .upArrow || press.key == .downArrow { return .ignored }
                guard let to = arrowTarget(press.key, from: cursor, columns: columns, count: entries.count) else { return .handled }
                cursor = to
                withAnimation(.smooth(duration: 0.25)) { scroll.scrollTo(entries[to].id) }
                return .handled
            }
            .onKeyPress(keys: [.space, .return], phases: .down) { _ in
                guard let i = cursor, entries.indices.contains(i) else { return .ignored }
                pick(entries[i])
                return .handled
            }
            .onAppear { if takesFocus { focused = true } }
        }
    }

    private var covers: some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
            CoverChoice(entry: e, on: isOn(e), marked: focused && cursor == i) { cursor = i; pick(e) }
                .modifier(Dealt(place: i, on: dealt)).zIndex(dealt ? Double(-i) : 0)
        }
    }
}

private struct Dealt: ViewModifier {
    var place: Int
    var on: Bool
    @State private var here = false
    @Environment(\.lessMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let there = here || !on, stays = there || reduceMotion
        content
            .rotationEffect(.degrees(stays ? 0 : Double(place % 3 - 1) * 5))
            .visualEffect { c, p in
                let middle = p.bounds(of: .scrollView).map { CGPoint(x: $0.midX, y: $0.midY) } ?? .zero
                return c.offset(x: stays ? 0 : middle.x - p.size.width / 2, y: stays ? 0 : middle.y - p.size.height / 2)
            }
            .opacity(there ? 1 : 0)
            .onAppear { withAnimation(.smooth(duration: 0.5).delay(reduceMotion ? 0 : 0.055 * Double(min(place, 12)))) { here = true } }
    }
}

/// One cover that can be picked: a check when it is, the others step back.
struct CoverChoice: View {
    var entry: CatalogEntry
    var on: Bool
    var marked = false
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay { PosterArt(source: entry.art, name: entry.name) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .brightness(on ? 0 : hovering || marked ? 0 : -0.12)
                .overlay(alignment: .bottomTrailing) {
                    if on {
                        Icon("checkmark.circle.fill").font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 5).padding(9)
                    }
                }
                .scaleEffect(marked ? 1.07 : 1)
                .animation(.smooth(duration: 0.18), value: marked)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onPointer { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
        .animation(.smooth(duration: 0.15), value: on)
        .help(entry.name)
        .accessibilityLabel(entry.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Puts words next to each other and starts a new line when the width is used up.
struct WrapLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(subviews, width: bounds.width).points) {
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
}

/// Whether the Mac has a connection right now.
func isOnline() async -> Bool {
    for await path in NWPathMonitor() { return path.status == .satisfied }
    return true
}
