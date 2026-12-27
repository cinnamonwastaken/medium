import SwiftUI

/// A name on one line. One that does not fit ends in "…"; under the pointer or the keys it glides to its end and back.
struct GlidingName: View {
    var text: String
    var on: Bool
    init(_ text: String, on: Bool) { self.text = text; self.on = on }

    @State private var room: CGFloat = 0
    @State private var full: CGFloat = 0
    @State private var way: CGFloat = 0
    @State private var glides = false
    @Environment(\.lessMotion) private var lessMotion

    var body: some View {
        Text(text).lineLimit(1).opacity(glides ? 0 : 1)
            .overlay(alignment: .leading) {
                // Measured only while it is needed: a library has hundreds of names.
                if on, !lessMotion {
                    Text(text).lineLimit(1).fixedSize()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { full = $0 }
                        .offset(x: -way).opacity(glides ? 1 : 0)
                        .frame(width: max(room, 1), alignment: .leading)
                        .mask { fade }
                        .accessibilityHidden(true)
                }
            }
            .background { if on { Color.clear.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 } } }
            .task(id: Self.over(on && !lessMotion ? full : 0, room)) { await glide(Self.over(on && !lessMotion ? full : 0, room)) }
    }

    private var fade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(way > 1 ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 10)
            Color.black
            LinearGradient(colors: [.black, .black.opacity(way < full - room - 1 ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 10)
        }
    }

    /// How much of the name does not fit; 0 = all of it does.
    nonisolated static func over(_ full: CGFloat, _ room: CGFloat) -> CGFloat { room > 1 && full > room + 1 ? (full - room).rounded(.up) : 0 }

    private func glide(_ over: CGFloat) async {
        glides = false; way = 0
        guard over > 0 else { return }
        do {
            try await Task.sleep(for: .seconds(0.45))
            glides = true
            while true {
                let time = max(0.6, Double(over) / 42)
                withAnimation(.easeInOut(duration: time)) { way = over }
                try await Task.sleep(for: .seconds(time + 1.3))
                withAnimation(.smooth(duration: 0.6)) { way = 0 }
                try await Task.sleep(for: .seconds(2.2))
            }
        } catch {}   // the pointer has left
    }
}
