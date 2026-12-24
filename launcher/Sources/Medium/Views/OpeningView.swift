import AppKit
import SwiftUI

/// The opening plays at every start. Remembers which installed copy has been opened: a new one also shows what is new.
enum Opening {
    private static let key = "openedCopy"

    static var plays: Bool {
        #if DEBUG
        let e = ProcessInfo.processInfo.environment
        return e["MEDIUM_OPENING"] != nil || e["MEDIUM_QUIET"] == nil
        #else
        return true
        #endif
    }

    static var isNew: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MEDIUM_PAGE"] != nil { return false }
        #endif
        return UserDefaults.standard.string(forKey: key) != copy
    }

    static func done() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MEDIUM_PAGE"] != nil { return }
        #endif
        UserDefaults.standard.set(copy, forKey: key)
    }

    /// Changes when the app is replaced, not when it is only started again.
    private static let copy: String = {
        guard let url = Bundle.main.executableURL, let a = try? FileManager.default.attributesOfItem(atPath: url.path) else { return "?" }
        let changed = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(a[.systemFileNumber] ?? 0)-\(Int(changed))-\(a[.size] ?? 0)"
    }()
}

/// The name on black, with one short sound: it comes into focus, stays a moment and makes room for the page.
/// A click or a key skips it.
struct OpeningView: View {
    var reduceMotion: Bool
    /// The name stands still: the page can be built behind it.
    var covers: () -> Void
    var done: () -> Void
    @State private var here = false
    @State private var over = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black
            Text(verbatim: "Medium")
                .font(.ui(84, .bold)).foregroundStyle(.white)
                .blur(radius: here || reduceMotion ? 0 : 14)
                .scaleEffect(here || reduceMotion ? 1 : 1.06)
                .opacity(here ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress { _ in finish(); return .handled }
        .task {
            focused = true
            await Sounds.prepare(.opening)
            try? await Task.sleep(for: .milliseconds(350))   // the window has settled
            Sounds.play(.opening)
            withAnimation(.smooth(duration: reduceMotion ? 0.3 : 1.1)) { here = true }
            try? await Task.sleep(for: .seconds(1.15))
            if Task.isCancelled { return }
            covers()
            try? await Task.sleep(for: .seconds(1.3))
            if !Task.isCancelled { finish() }
        }
        .accessibilityElement(children: .combine)
    }

    private func finish() {
        guard !over else { return }
        over = true
        done()   // the sound rings out under the page
    }
}
