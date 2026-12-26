import SwiftUI

// Small movements that answer to something the user did. Each runs once and stops; none makes anybody wait.

/// A tick that is drawn, not shown.
struct TickShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.54))
            p.addLine(to: CGPoint(x: r.minX + r.width * 0.4, y: r.minY + r.height * 0.8))
            p.addLine(to: CGPoint(x: r.minX + r.width * 0.9, y: r.minY + r.height * 0.24))
        }
    }
}

struct Tick: View {
    var on: Bool
    var size: CGFloat = 13
    @Environment(\.lessMotion) private var reduceMotion
    var body: some View {
        TickShape().trim(from: 0, to: on ? 1 : 0)
            .stroke(style: StrokeStyle(lineWidth: size / 7, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size).opacity(on ? 1 : 0)
            .animation(reduceMotion ? nil : on ? .smooth(duration: 0.3).delay(0.08) : .linear(duration: 0.08), value: on)
            .accessibilityHidden(true)
    }
}

/// A finished download: the ring closes and turns into a tick.
struct RingToTick: View {
    var size: CGFloat = 16
    var color = Color.green
    @State private var closed = false
    @State private var ticked = false
    @Environment(\.lessMotion) private var reduceMotion
    /// As long as it stays, the drawing included.
    static let stays = 1.5

    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: closed || reduceMotion ? 1 : 0.88)
                .stroke(color, style: StrokeStyle(lineWidth: size / 6, lineCap: .round)).rotationEffect(.degrees(-90))
                .opacity(ticked || reduceMotion ? 0 : 1).scaleEffect(ticked ? 0.7 : 1)
            Tick(on: ticked || reduceMotion, size: size).foregroundStyle(color)
        }
        .frame(width: size, height: size)
        .task {
            withAnimation(.easeOut(duration: 0.2)) { closed = true }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            withAnimation(.smooth(duration: 0.25)) { ticked = true }
        }
        .accessibilityLabel("Fertig")
    }
}

/// Runs an icon's small movement, if it has one. `presses` counts the clicks on its button.
struct IconAnswer: ViewModifier {
    var symbol: String
    var presses: Int
    @State private var pops = 0
    @State private var seen = 0
    @Environment(\.lessMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            // The dice tumbles: two turns.
            .rotationEffect(.degrees(symbol == "dice" && !reduceMotion ? Double(presses) * 720 : 0))
            .animation(reduceMotion ? nil : .smooth(duration: 0.7), value: presses)
            // A star or heart that is switched on shrinks a little and springs back filled.
            .keyframeAnimator(initialValue: 1.0, trigger: pops) { c, s in c.scaleEffect(s) } keyframes: { _ in
                CubicKeyframe(0.76, duration: 0.09)
                SpringKeyframe(1, duration: 0.42, spring: .init(duration: 0.3, bounce: 0.35))
            }
            .onChange(of: symbol) { old, new in
                // Only after a click: another game's star is no news.
                if new == old + ".fill", presses != seen, !reduceMotion { pops += 1 }
                seen = presses
            }
    }
}

extension View {
    /// Two turns whenever the value changes.
    func tumbles(_ count: Int) -> some View { modifier(IconAnswer(symbol: "dice", presses: count)) }

    /// A number that changes turns over like the age does.
    func rolls(_ value: Double?) -> some View { modifier(Rolls(value: value ?? 0)) }

    /// The cover of this game lifts and settles once when it comes onto a list (`Lifts`).
    func lifts(_ art: ArtSource) -> some View { modifier(Lifted(art: art)) }
}

private struct Rolls: ViewModifier {
    var value: Double
    @Environment(\.lessMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.monospacedDigit().contentTransition(reduceMotion ? .identity : .numericText(value: value))
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: value)
    }
}

/// Which game was put on the wish list or into a collection last.
@MainActor @Observable
final class Lifts {
    static let shared = Lifts()
    private(set) var count = 0
    @ObservationIgnored private var last = ArtSource()
    func lift(_ art: ArtSource) { last = art; count += 1 }
    func meant(_ art: ArtSource) -> Bool { art.appID != nil ? art.appID == last.appID : !art.isEmpty && art == last }
}

private struct Lifted: ViewModifier {
    var art: ArtSource
    @State private var count = 0
    @Environment(\.lessMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: count) { c, up in
            c.scaleEffect(1 + 0.035 * up).offset(y: -9 * up)
        } keyframes: { _ in
            CubicKeyframe(1, duration: 0.2)
            CubicKeyframe(0, duration: 0.38)
        }
        .onChange(of: Lifts.shared.count) { if !reduceMotion, Lifts.shared.meant(art) { count += 1 } }
    }
}

/// The icon over an empty page: it comes with one slow sway.
struct EmptyIcon: View {
    var name: String
    @State private var here = false
    @Environment(\.lessMotion) private var reduceMotion

    init(_ name: String) { self.name = name }

    var body: some View {
        Icon(name).font(.system(size: 34)).foregroundStyle(QuietStyle())
            .keyframeAnimator(initialValue: 0.0, trigger: here && !reduceMotion) { c, a in c.rotationEffect(.degrees(a), anchor: .bottom) } keyframes: { _ in
                CubicKeyframe(-9, duration: 0.4)
                CubicKeyframe(6, duration: 0.55)
                CubicKeyframe(0, duration: 0.6)
            }
            .opacity(here ? 1 : 0)
            .onAppear { withAnimation(.smooth(duration: 0.4)) { here = true } }
            .accessibilityHidden(true)
    }
}
