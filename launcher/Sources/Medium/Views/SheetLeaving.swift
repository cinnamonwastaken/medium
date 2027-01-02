import AppKit
import SwiftUI

extension View {
    /// The cross, Esc and a click beside the sheet ask first, as long as there is something to lose.
    func asksBeforeLeaving(_ loses: Bool, _ title: String, _ text: String) -> some View { modifier(LeavingGuard(loses: loses, title: title, text: text)) }
}

private struct LeavingGuard: ViewModifier {
    var loses: Bool
    var title: String, text: String
    @Environment(\.dismiss) private var dismiss
    @State private var asks = false
    /// Esc keeps the action it was given first, so what counts is looked up when it is pressed.
    private final class Now { var loses = false }
    @State private var now = Now()
    private func leave() { if now.loses { asks = true } else { dismiss() } }

    func body(content: Content) -> some View {
        content
            .environment(\.sheetLeave, leave)
            .onChange(of: loses, initial: true) { now.loses = loses }
            .interactiveDismissDisabled(loses)
            .background { ClicksBeside { leave() } }
            .holdsQuitting(loses) { asks = true }
            .confirmationDialog(title, isPresented: $asks) {
                Button("Verwerfen", role: .destructive) { dismiss() }
                Button("Weitermachen", role: .cancel) {}
            } message: { Text(text) }
    }
}

/// A press in the window this sheet belongs to, outside the sheet.
private struct ClicksBeside: NSViewRepresentable {
    var act: () -> Void

    final class Watch: NSView {
        var act: () -> Void = {}
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
                if let self, let w = window, let parent = w.sheetParent, e.window === parent, w.attachedSheet == nil,
                   !w.frame.contains(parent.convertPoint(toScreen: e.locationInWindow)) { act() }
                return e
            }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Watch { Watch() }
    func updateNSView(_ v: Watch, context: Context) { v.act = act }
    static func dismantleNSView(_ v: Watch, coordinator: ()) { v.removeFromSuperview() }
}

/// A page that covers the whole window: title and cross on top, the buttons at the bottom, all the room in between.
struct WindowFrame<Content: View, Footer: View>: View {
    var title: String
    var subtitle: String
    @ViewBuilder var content: (CGSize) -> Content
    @ViewBuilder var footer: Footer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sheetLeave) private var leave
    @State private var size = Self.room

    private static var room: CGSize { FullScreen.shared.window?.contentView?.bounds.size ?? CGSize(width: 1100, height: 720) }

    var body: some View {
        let top = max(26, FullScreen.shared.strip + 12), inner = CGSize(width: size.width - 80, height: size.height - top - 62 - 76)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.ui(24, .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                    Text(subtitle).font(.ui(14)).foregroundStyle(QuietStyle()).lineLimit(1)
                }
                Spacer(minLength: 0)
                SheetCloseButton { if let leave { leave() } else { dismiss() } }
            }
            .frame(height: 62, alignment: .top).padding(.top, top).padding(.horizontal, 40)
            content(inner).frame(width: inner.width, height: inner.height).padding(.horizontal, 40)
            HStack(spacing: 10) { footer }.frame(height: 40).padding(.horizontal, 40).padding(.top, 10).padding(.bottom, 26)
        }
        .font(.ui(14))
        .frame(width: size.width, height: size.height)
        .startsWithKeys(title)
        .presentationBackground { SheetSurface() }
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { n in
            if n.object as? NSWindow === FullScreen.shared.window { size = Self.room }
        }
    }
}
