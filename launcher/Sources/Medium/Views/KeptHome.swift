import AppKit
import SwiftUI

/// The start page in an AppKit view of its own. Behind other pages it is hidden there and takes no part in
/// their layout and animations; coming back shows it as it was instead of building it again.
struct KeptHome: NSViewRepresentable {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigation.self) private var nav
    @Environment(WindowBackdrop.self) private var backdrop
    var active: Bool

    @MainActor @Observable final class Presence { var active = true }

    private struct Page: View {
        var presence: Presence
        var body: some View {
            HomeView(presence: presence)
                .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: TopBar.height + FullScreen.shared.strip).allowsHitTesting(false) }
        }
    }

    final class Holder: NSView {
        let presence = Presence()
        private var host: NSHostingView<AnyView>?

        func fill(_ page: AnyView) {
            let h = NSHostingView(rootView: page)
            h.sizingOptions = []
            h.safeAreaRegions = []   // the bar's room is part of the page
            h.frame = bounds; h.autoresizingMask = [.width, .height]
            addSubview(h); host = h
        }

        func show(_ on: Bool) {
            guard on != presence.active, let host else { return }
            presence.active = on
            // At once, not with the page's next update: the case on its way back has to be there from the first frame.
            let flies = on && DiscHandover.isPending && !Accessible.lessMotion   // asked first: the covers take it next
            for s in DiscHandover.stages.allObjects where s.isDescendant(of: self) { s.isActive = on }
            if on {
                isHidden = false
                window?.makeFirstResponder(host)
            }
            // A case on its way between the covers and a page is never see-through.
            NSAnimationContext.runAnimationGroup { c in
                c.duration = flies ? 0 : on ? 0.3 : 0.12
                animator().alphaValue = on ? 1 : 0
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated { if let self, !self.presence.active { self.isHidden = true } }
            }
        }
    }

    func makeNSView(context: Context) -> Holder {
        let v = Holder()
        v.wantsLayer = true
        v.fill(AnyView(AccessibleRoot { Page(presence: v.presence).font(.ui(.body)) }.environment(store).environment(nav).environment(backdrop).preferredColorScheme(.dark)))
        return v
    }

    func updateNSView(_ v: Holder, context: Context) { v.show(active) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Holder, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: PageSize.width, height: PageSize.height))
    }
}
