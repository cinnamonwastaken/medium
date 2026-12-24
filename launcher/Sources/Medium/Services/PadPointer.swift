import AppKit
import WebKit

/// A web page to show inside Medium.
struct WebVisit: Identifiable { let id = UUID(); var url: URL; var title: String }

/// Opens a web address: in the browser, or inside Medium while a controller leads. Nobody gets back from a browser on the sofa.
@MainActor enum Links {
    static func open(_ url: URL, _ title: String) {
        if Couch.shared.on, url.scheme == "https", let nav = Couch.shared.nav { nav.web = WebVisit(url: url, title: title) } else { NSWorkspace.shared.open(url) }
    }
}

/// A pointer for web pages, moved by the left stick. Medium draws it itself: the Mac's own stays where it is, and a
/// small arrow is hard to find on a television.
@MainActor
final class PadPointer: NSObject {
    /// Where the sticks are pushed, −1…1.
    var push = SIMD2<Float>.zero { didSet { start() } }
    var scroll: Float = 0 { didSet { start() } }
    let web: WKWebView
    let close: () -> Void
    private let dot = CALayer()
    var at = CGPoint.zero
    private var moving: Task<Void, Never>?

    init(_ web: WKWebView, close: @escaping () -> Void) { self.web = web; self.close = close }

    /// Points in one step: slow near the middle to hit small things, quick at the rim.
    static func step(_ v: SIMD2<Float>, seconds: Double) -> CGVector {
        let n = min(Double((v.x * v.x + v.y * v.y).squareRoot()), 1)
        guard n > 0.12 else { return .zero }
        let speed = 1100 * pow((n - 0.12) / 0.88, 1.8) * seconds / n
        return CGVector(dx: Double(v.x) * speed, dy: Double(v.y) * speed)
    }

    private func start() {
        guard moving == nil, push != .zero || scroll != 0 else { return }
        moving = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled, let self, self.push != .zero || self.scroll != 0 {
                let now = ContinuousClock.now, dt = min((now - last) / .seconds(1), 0.05)
                last = now
                self.move(Self.step(self.push, seconds: dt))
                if self.scroll != 0 { self.roll(-Double(self.scroll) * 1500 * dt) }
                try? await Task.sleep(for: .milliseconds(8))
            }
            self?.moving = nil
        }
    }

    private func show() {
        guard dot.superlayer == nil, let host = web.superview else { return }
        host.wantsLayer = true
        dot.bounds = CGRect(x: 0, y: 0, width: 26, height: 26); dot.cornerRadius = 13
        dot.backgroundColor = NSColor.white.cgColor
        dot.shadowOpacity = 0.6; dot.shadowRadius = 6; dot.shadowOffset = .zero
        dot.zPosition = 1000
        host.layer?.addSublayer(dot)
        at = CGPoint(x: web.bounds.midX, y: web.bounds.midY)
    }

    /// `at` counts from the page's top left corner.
    private func move(_ d: CGVector) {
        show()
        guard d != .zero else { return }
        at.x = min(max(at.x + d.dx, 4), web.bounds.width - 4); at.y = min(max(at.y - d.dy, 4), web.bounds.height - 4)
        place()
        send(.mouseMoved)
    }

    private var inWindow: CGPoint { web.convert(web.isFlipped ? at : CGPoint(x: at.x, y: web.bounds.height - at.y), to: nil) }

    private func place() {
        guard let host = web.superview, let layer = host.layer else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let p = host.convert(inWindow, from: nil)
        dot.position = layer.contentsAreFlipped() == host.isFlipped ? p : CGPoint(x: p.x, y: host.bounds.height - p.y)
        CATransaction.commit()
    }

    private func send(_ type: NSEvent.EventType) {
        guard let w = web.window, let e = NSEvent.mouseEvent(with: type, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseDown ? 1 : 0) else { return }
        switch type {
        case .leftMouseDown: web.mouseDown(with: e)
        case .leftMouseUp: web.mouseUp(with: e)
        default: web.mouseMoved(with: e)
        }
    }

    func click() {
        show(); place()
        web.window?.makeFirstResponder(web)
        send(.leftMouseDown); send(.leftMouseUp)
        let a = CABasicAnimation(keyPath: "transform.scale"); a.fromValue = 0.6; a.toValue = 1; a.duration = 0.18
        dot.add(a, forKey: "click")
    }

    func back() { if web.canGoBack { web.goBack() } else { end(); close() } }
    func jump(_ n: Double) { roll(-n * Double(web.bounds.height) * 0.6, smooth: true) }
    private func roll(_ y: Double, smooth: Bool = false) {
        web.evaluateJavaScript("window.scrollBy({top: \(y), behavior: '\(smooth ? "smooth" : "instant")'})", completionHandler: nil)
    }

    func end() {
        moving?.cancel(); moving = nil; push = .zero; scroll = 0
        dot.removeFromSuperlayer()
        if PadInput.shared.pointer === self { PadInput.shared.pointer = nil }
    }
}
