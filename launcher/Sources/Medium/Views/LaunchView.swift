import SwiftUI

/// The moment between Play and the game: the case comes to the middle, its disc slides in, and the game's
/// art opens over the whole window until the game is there. Esc, B or a click put it away; the start goes on.
struct LaunchView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.lessMotion) private var reduceMotion
    var game: Game
    /// Where the case stood when Play was pressed.
    var from: DiscHandover.Disc?
    var close: () -> Void

    @State private var centred = false
    @State private var closed = false
    @State private var pushed = false
    @State private var light = false
    @State private var open = false
    @State private var face: CGImage?
    @State private var print: CGImage?
    @State private var art: NSImage?
    @State private var logo: NSImage?
    @FocusState private var focused: Bool
    /// How the friends are reached, said the first few times.
    @State private var tellsInviting = false

    var body: some View {
        GeometryReader { g in
            let height = min(g.size.height * 0.46, 420), width = height * 2 / 3
            let middle = CGPoint(x: g.size.width / 2, y: g.size.height * 0.46)
            let start = centred ? nil : from?.frame
            ZStack {
                Color(red: 0.04, green: 0.035, blue: 0.055).opacity(centred || reduceMotion ? 1 : 0)
                if let art {
                    ArtOpening(image: art, from: CGRect(x: middle.x - width / 2, y: middle.y - height / 2, width: width, height: height), open: open, still: reduceMotion)
                }
                if !reduceMotion {
                    CaseFace(image: face, height: height)
                        .overlay {
                            // The case has its disc: light runs over the front once.
                            LinearGradient(colors: [.clear, .white.opacity(0.34), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: width * 0.7, height: height * 1.6).rotationEffect(.degrees(18))
                                .offset(x: light ? width * 1.25 : -width * 1.25)
                                .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: height * 0.024, style: .continuous))
                                .allowsHitTesting(false)
                        }
                        .background {
                            if let print {
                                CaseDisc(print: print, way: width * DiscHandover.pageSlide, rolls: false, phase: from?.phase ?? 0, isIn: closed, style: Designs.shared.of(store.entry(game)).disc)
                                    .frame(width: width * 0.94, height: width * 0.94)
                            }
                        }
                        .scaleEffect(start.map { $0.width / width } ?? (open ? 1.1 : pushed ? 0.965 : 1))
                        .position(start.map { CGPoint(x: $0.midX, y: $0.midY) } ?? middle)
                        .opacity(open || (from == nil && !centred) ? 0 : 1)
                        .animation(.easeOut(duration: 0.34), value: open)
                }
                VStack(spacing: 18) {
                    if let logo {
                        Image(nsImage: logo).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 420, maxHeight: 130).shadow(color: .black.opacity(0.4), radius: 18)
                    } else {
                        Text(game.name).font(.ui(46, .bold)).lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 10) {
                        if let print, !reduceMotion {
                            // The game's own disc turns while the game loads.
                            CaseDisc(print: print, way: 0, rolls: false, style: Designs.shared.of(store.entry(game)).disc).frame(width: 28, height: 28).padding(.trailing, 2)
                        } else { ProgressView().controlSize(.small).tint(.white) }
                        Text(note).font(.ui(16)).foregroundStyle(.white.opacity(0.85)).contentTransition(.opacity)
                    }
                    if tellsInviting { Text("Freunde einladen: ⌥⌘G im Spiel").font(.ui(13)).foregroundStyle(.white.opacity(0.6)) }
                    if store.slowStarts.contains(game.id) {
                        HStack(spacing: 12) {
                            if !store.family.isOn { Button("Steam zeigen") { Couch.shared.steamAsks = true; Task { await store.showSteam(for: game.id) }; close() }.buttonStyle(PrimaryCapsuleButtonStyle()) }
                            Button("Start abbrechen") { store.cancelStart(game.id); close() }.buttonStyle(SoftButtonStyle())
                        }
                        .transition(.opacity)
                        if ControllerMonitor.hasPad {
                            HStack(spacing: 26) {
                                if !store.family.isOn { PadHint(key: .confirm, text: L("Steam zeigen")) { PadInput.shared.click($0) } }
                                PadHint(key: .mark, text: L("Start abbrechen")) { PadInput.shared.click($0) }
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .padding(.horizontal, 60).padding(.bottom, max(g.size.height * 0.09, 44))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .animation(.smooth(duration: 0.3), value: store.slowStarts)
                .opacity(open ? 1 : 0).offset(y: open || reduceMotion ? 0 : 22)
                .animation(reduceMotion ? nil : .smooth(duration: 0.55).delay(0.4), value: open)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { close() }
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress { k in
            if k.key == .escape { close(); return .handled }
            return store.slowStarts.contains(game.id) ? .ignored : .handled   // the two buttons take the keys then
        }
        .onExitCommand { close() }
        .onAppear { focused = true; takePad(); sayInviting() }
        .onChange(of: store.slowStarts) { takePad() }
        .onDisappear { PadInput.shared.overlay = nil }
        .task { await run() }
        .accessibilityElement(children: store.slowStarts.contains(game.id) ? .contain : .ignore)
        .accessibilityLabel(L("\(game.name) startet"))
        .accessibilityAction(.escape) { close() }
    }

    private func sayInviting() {
        let seen = UserDefaults.standard.integer(forKey: InviteHint.key)
        guard InviteHint.shows(seen: seen, canInvite: store.canInvite(to: game), quickMenu: Preferences.quickMenu && store.usesRosetta, mini: store.family.isOn),
              store.hasSteamSignIn else { return }
        UserDefaults.standard.set(seen + 1, forKey: InviteHint.key)
        tellsInviting = true
    }

    /// With two buttons on the page: A shows Steam, X gives up, B goes back as always.
    private func takePad() {
        PadInput.shared.overlay = { press in
            if press == .back { close(); return }
            guard store.slowStarts.contains(game.id) else { return }
            if press == .mark { store.cancelStart(game.id); close(); return }
            if press == .confirm, !store.family.isOn { Couch.shared.steamAsks = true; Task { await store.showSteam(for: game.id) }; close() }
        }
    }

    private var note: String {
        if store.isRunning(game.id) { return L("Läuft") }
        if store.steamSettingUp { return L("Steam richtet sich ein. Das dauert beim ersten Mal ein paar Minuten.") }
        if store.slowStarts.contains(game.id) { return L("Steam antwortet noch nicht. Oft wartet dort eine Frage, zum Beispiel zu Spielständen.") }
        return L("Startet …")
    }

    private func run() async {
        let entry = store.entry(game), pictures = CoverPictures.shared
        face = [480, 360, 240].lazy.compactMap { pictures[CoverPictures.key(entry, $0)] }.first ?? pictures.preview(entry)
        print = from?.print
        async let assets = SteamArt.assets(entry.art)
        if !reduceMotion { withAnimation(.spring(duration: 0.6, bounce: 0.16)) { centred = true } }
        if face == nil { await pictures.load(entry, 480); face = pictures[CoverPictures.key(entry, 480)] }
        let found = await assets, cache = ArtworkCache.shared
        async let big = cache.first(of: found.hero + found.header + found.portrait, .hero)
        async let mark = cache.first(of: found.logo, .logo)
        do {
            if !reduceMotion {
                try await Task.sleep(for: .milliseconds(520))
                closed = true
                try await Task.sleep(for: .milliseconds(450))
                Haptics.thump()
                withAnimation(.easeOut(duration: 0.12)) { pushed = true }
                withAnimation(.easeInOut(duration: 0.55)) { light = true }
                try await Task.sleep(for: .milliseconds(120))
                withAnimation(.spring(duration: 0.4, bounce: 0.35)) { pushed = false }
                try await Task.sleep(for: .milliseconds(260))
            }
            art = await big?.image; logo = await mark?.image
            try await Task.sleep(for: .milliseconds(20))   // laid out once before it opens
        } catch { return }
        withAnimation(.smooth(duration: reduceMotion ? 0.3 : 0.85)) { open = true }
    }
}

enum InviteHint {
    static let key = "inviteHintSeen"
    static func shows(seen: Int, canInvite: Bool, quickMenu: Bool, mini: Bool) -> Bool { seen < 3 && canInvite && quickMenu && !mini }
}

/// The game's picture opens out of the case over the whole window and drifts on a little while the game loads.
/// Plain layers: the window server moves them, also while Medium is busy starting the game.
private struct ArtOpening: NSViewRepresentable {
    var image: NSImage
    /// The case, from the top left.
    var from: CGRect
    var open: Bool
    var still: Bool

    func makeNSView(context: Context) -> Stage { Stage(image) }
    func updateNSView(_ v: Stage, context: Context) { v.from = from; if open { v.open(still: still) } }

    final class Stage: NSView {
        var from = CGRect.zero { didSet { if from != oldValue { needsLayout = true } } }
        private let clip = CALayer(), art = CALayer(), floor = CAGradientLayer()
        private var isOpen = false

        init(_ image: NSImage) {
            super.init(frame: .zero)
            wantsLayer = true
            clip.masksToBounds = true; clip.cornerCurve = .continuous; clip.opacity = 0
            art.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil); art.contentsGravity = .resizeAspectFill
            floor.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.15), CGColor(gray: 0, alpha: 0.88)]
            floor.startPoint = CGPoint(x: 0.5, y: 1); floor.endPoint = CGPoint(x: 0.5, y: 0); floor.opacity = 0
            clip.addSublayer(art); layer?.addSublayer(clip); layer?.addSublayer(floor)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private var closedFrame: CGRect { CGRect(x: from.minX, y: bounds.height - from.maxY, width: from.width, height: from.height) }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            clip.frame = isOpen ? bounds : closedFrame
            clip.cornerRadius = isOpen ? 0 : 14
            art.bounds = bounds
            art.position = CGPoint(x: clip.bounds.midX, y: clip.bounds.midY)
            floor.frame = bounds
            CATransaction.commit()
        }

        func open(still: Bool) {
            guard !isOpen else { return }
            layoutSubtreeIfNeeded()
            let old = clip.frame, now = CACurrentMediaTime()
            isOpen = true
            layout()
            CATransaction.begin(); CATransaction.setDisableActions(true); clip.opacity = 1; floor.opacity = 1; CATransaction.commit()
            func move(_ l: CALayer, _ key: String, _ a: Any, _ b: Any, _ time: CFTimeInterval) {
                let m = CABasicAnimation(keyPath: key)
                m.fromValue = a; m.toValue = b; m.duration = time; m.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.15, 1)
                l.add(m, forKey: key)
            }
            move(floor, "opacity", 0, 1, still ? 0.3 : 0.85)
            move(clip, "opacity", 0, 1, still ? 0.3 : 0.1)
            guard !still else { return }
            move(clip, "bounds", CGRect(origin: .zero, size: old.size), bounds, 0.85)
            move(clip, "position", CGPoint(x: old.midX, y: old.midY), CGPoint(x: bounds.midX, y: bounds.midY), 0.85)
            move(clip, "cornerRadius", 14, 0, 0.85)
            move(art, "position", CGPoint(x: old.width / 2, y: old.height / 2), CGPoint(x: bounds.midX, y: bounds.midY), 0.85)
            let size = CAKeyframeAnimation(keyPath: "transform.scale")
            size.values = [1.14, 1.05, 1]; size.keyTimes = [0, 0.085, 1]; size.duration = 10; size.beginTime = now
            size.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.6, 0, 0.15, 1), CAMediaTimingFunction(controlPoints: 0.1, 0.5, 0.4, 1)]
            art.add(size, forKey: "drift")
        }
    }
}
