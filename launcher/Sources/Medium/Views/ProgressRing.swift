import SwiftUI

/// A small ring that fills up; a spinner while the size is unknown.
struct ProgressRing: View {
    var fraction: Double?
    var size: CGFloat = 16

    var body: some View {
        if let fraction {
            Circle().stroke(.white.opacity(0.18), lineWidth: size / 6)
                .overlay {
                    Circle().trim(from: 0, to: fraction)
                        .stroke(.green, style: StrokeStyle(lineWidth: size / 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: size, height: size)
                .animation(.smooth, value: fraction)
                .accessibilityLabel(fraction.formatted(.percent.precision(.fractionLength(0))))
        } else {
            ProgressView().controlSize(.mini)
        }
    }
}
