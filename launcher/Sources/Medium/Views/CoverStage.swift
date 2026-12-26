import AppKit

/// The moving part of `CoverFlow`, in Core Animation. Each cover is one finished picture (case,
/// gloss, shadow, reflection), so a frame only places some twenty layers; SwiftUI has no part in it.
/// Order, tilt and place of a cover all follow from its distance to the middle, so they can't disagree.
@MainActor
final class CoverStageView: NSView {
    var open: (CatalogEntry) -> Void = { _ in }
    var choose: (String) -> Void = { _ in }
    var report: (Bool) -> Void = { _ in }
    var reduceMotion = false
    let disc = DiscLayer()
    /// The page is in front. Behind another one nothing moves and the disc is in its case.
    var isActive = true {
        didSet {
            guard isActive != oldValue else { return }
            rest?.cancel(); rest = nil
            if isActive {
                away = false
                if DiscHandover.isPending { closeDisc(now: true) }
                moved = false; began = true
                link?.isPaused = true; wake()   // starts the clock anew
                if DiscHandover.isPending { startFlight(); place() }   // in the very frame the page goes
            } else {
                // After the page has faded.
                rest = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                    guard let self else { return }
                    self.rest = nil; self.closeDisc(now: true); self.flight = nil; self.entrance = nil; self.turning = nil; self.place(); self.link?.isPaused = true
                }
            }
        }
    }
    private var rest: Task<Void, Never>?

    private var entries: [CatalogEntry] = []
    private var coverHeight: CGFloat = 330
    private var link: CADisplayLink?

    // Movement, counted in covers.
    private var position: CGFloat = 0
    private var velocity: CGFloat = 0
    private var target = 0
    private var stiffness: CGFloat = 11
    private var held = false
    private var lastTick: CFTimeInterval = 0
    private var lastNearest = 0
    private var lastChosen: String?
    private var lastChosenAt: CFTimeInterval = 0

    // The disc: 0 = in its case, 1 = beside it.
    private var out: CGFloat = 0
    private var outVelocity: CGFloat = 0
    private var discGame: String?
    private var discReady = false
    private var discTask: Task<Void, Never>?
    // Coming back from a game's page, its case travels here from where the page had it, the disc still in it: 0 = there, 1 = landed.
    private var flight: CGFloat?
    private var takeoff = (point: CGPoint.zero, scale: CGFloat(1))
    /// The game's page has the case: here its place stays empty.
    private var away = false
    private var began = false, shownOnce = false
    /// The user has gone through the covers: the first disc of a page comes without a sound.
    private var moved = false
    /// The choice came from the page, e.g. while the library loads: stand there at once instead of swiping past everything.
    var leaps = false

    // Seconds since the covers began to come in after the opening, and since they began to turn around once.
    private var entrance: CFTimeInterval?
    private var turning: CFTimeInterval?
    /// The opening ended before the covers were there: they come in as soon as they are.
    private static var entersUntil: CFTimeInterval = 0

    private var layers: [Int: CoverLayer] = [:]
    private var spare: [CoverLayer] = []
    private var loading: [String: Task<Void, Never>] = [:]
    private var arrived: Set<String> = []
    private var previews: Task<Void, Never>?

    private var coverWidth: CGFloat { coverHeight * 2 / 3 }
    private var pitch: CGFloat { coverWidth * 0.42 }
    private var pictureHeight: Int { min(Int((coverHeight / 120).rounded(.up)) * 120, 480) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(disc)
        disc.opacity = 0
        DiscHandover.stages.add(self)
    }
    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate(); link = nil
        guard window != nil else {
            discTask?.cancel()
            loading.values.forEach { $0.cancel() }; loading = [:]
            previews?.cancel()
            return
        }
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
        lastTick = 0
        makePreviews()
        place()
    }

    override func layout() {
        super.layout()
        if isActive, DiscHandover.isPending { startFlight() }
        place()
    }

    // MARK: What is shown

    func show(_ new: [CatalogEntry], selected: String?, coverHeight h: CGFloat) {
        let resized = h != coverHeight
        coverHeight = h
        defer { if !shownOnce, !entries.isEmpty { shownOnce = true; began = true } }
        if new != entries {
            let moved = new.count != entries.count || !zip(new, entries).allSatisfy { $0.id == $1.id && $0.art == $1.art }
            entries = new
            if moved {
                for (i, l) in layers { retire(i, l) }
                target = min(target, max(new.count - 1, 0))
                if let i = index(of: selected) { target = i }
                position = CGFloat(target); velocity = 0; held = false
                lastChosen = selected
                closeDisc(now: true)
                makePreviews()
                wake(); place()
                return
            }
        }
        if resized { place(); wake() }
        // A choice from outside (keys, buttons, list): move there.
        if selected != lastChosen {
            lastChosen = selected
            if let i = index(of: selected), i != target || held {
                if leaps {
                    target = i; position = CGFloat(i); velocity = 0; held = false
                    closeDisc(now: true); wake(); place()
                } else { go(to: i) }
            }
        }
    }

    private func index(of id: String?) -> Int? {
        guard let id else { return nil }
        if entries.indices.contains(target), entries[target].id == id { return target }
        return entries.firstIndex { $0.id == id }
    }

    private func go(to i: Int, stiffness s: CGFloat = 11) {
        moved = true
        target = i; held = false; stiffness = s
        if reduceMotion { position = CGFloat(i); velocity = 0 }
        wake()
    }

    private func wake() {
        guard isActive, let link, link.isPaused else { return }
        lastTick = 0
        link.isPaused = false
    }

    // MARK: Coming in, turning around

    /// After the opening: from both sides towards the middle, the middle one first.
    static func comeIn() {
        guard !Accessible.lessMotion else { return }
        let here = DiscHandover.stages.allObjects.filter { $0.window != nil && $0.isActive && !$0.entries.isEmpty && $0.bounds.width > 0 }
        if here.isEmpty { entersUntil = CACurrentMediaTime() + 1.5 } else { here.forEach { $0.enter() } }
    }

    private func enter() {
        guard flight == nil, !away else { return }
        closeDisc(now: true)   // rolls out once they stand
        entrance = 0
        wake(); place()
    }

    /// Every cover once around itself, the middle one first.
    static func turnAround() {
        for s in DiscHandover.stages.allObjects where s.window != nil && s.isActive && !s.reduceMotion && s.turning == nil { s.turning = 0; s.wake() }
    }

    static let enterApart = 0.03, enterTakes = 0.35, turnApart = 0.07, turnTakes = 0.85
    /// The disc is in its case before the first cover turns.
    static let turnWaits = 0.2
    /// How far the cover at this distance to the middle is, 0 to 1.
    static func entered(_ t: CFTimeInterval, _ d: CGFloat) -> CGFloat {
        1 - pow(1 - min(max((t - enterApart * Double(min(abs(d), 5))) / enterTakes, 0), 1), 3)
    }
    static func turned(_ t: CFTimeInterval, _ d: CGFloat) -> CGFloat {
        let x = min(max((t - turnWaits - turnApart * Double(min(abs(d), 8))) / turnTakes, 0), 1)
        return x * x * (3 - 2 * x)
    }

    // MARK: One frame

    /// One step of a critically damped spring, exact for any frame length.
    private static func spring(_ x: inout CGFloat, _ v: inout CGFloat, to t: CGFloat, _ w: CGFloat, _ dt: CGFloat) {
        let e = x - t, c = v + w * e, decay = exp(-w * dt)
        x = t + (e + c * dt) * decay
        v = (v - w * c * dt) * decay
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let dt = lastTick == 0 ? link.duration : min(max(now - lastTick, 0), 0.05)
        lastTick = now
        if !held {
            Self.spring(&position, &velocity, to: CGFloat(target), stiffness, dt)
            if abs(position - CGFloat(target)) < 0.001, abs(velocity) < 0.02 { position = CGFloat(target); velocity = 0 }
        }
        startFlight()
        let resting = !held && velocity == 0 && position == CGFloat(target)
        // Also while a slow last bit of the way is left: the disc may start then.
        let near = !held && abs(position - CGFloat(target)) < 0.03 && abs(velocity) < 0.4
        if let t = entrance { entrance = t + dt < Self.enterTakes + 5 * Self.enterApart ? t + dt : nil }
        if let t = turning { turning = t + dt < Self.turnWaits + Self.turnTakes + 8 * Self.turnApart ? t + dt : nil }
        let busy = entrance != nil || turning != nil
        if near, !busy { openDisc() } else if flight == nil { closeDisc() }   // a disc in the air lands first
        let outTarget: CGFloat = discReady && (near && !busy || flight != nil) ? 1 : 0
        Self.spring(&out, &outVelocity, to: outTarget, outTarget == 1 ? 7.5 : 16, dt)
        if abs(out - outTarget) < 0.001, abs(outVelocity) < 0.01 { out = outTarget; outVelocity = 0 }

        if let f = flight {
            let next = f + dt / (near ? 0.72 : 0.3)
            flight = next >= 1 ? nil : next
            if next >= 1 { Haptics.snap() }
        }

        let nearest = min(max(Int(position.rounded()), 0), max(entries.count - 1, 0))
        if nearest != lastNearest {
            lastNearest = nearest
            if held { Haptics.snap() }
        }
        if held, now - lastChosenAt > 0.09 { tell(nearest, at: now) }
        report(held || abs(velocity) > 2.5)

        place()
        if resting, out == outTarget, flight == nil, !busy, arrived.isEmpty { link.isPaused = true }
    }

    private func tell(_ i: Int, at time: CFTimeInterval = CACurrentMediaTime()) {
        guard entries.indices.contains(i), entries[i].id != lastChosen else { return }
        lastChosen = entries[i].id; lastChosenAt = time
        choose(entries[i].id)
    }

    private func place() {
        guard bounds.width > 0, !entries.isEmpty else {
            for (i, l) in layers { retire(i, l) }
            return
        }
        if Self.entersUntil > 0, window != nil, isActive {
            let waits = Self.entersUntil > CACurrentMediaTime()
            Self.entersUntil = 0
            if waits { enter(); return }   // places everything itself
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let reach = Int((bounds.width / 2 + coverWidth) / pitch) + 1
        let first = max(Int(position.rounded()) - reach, 0), last = min(Int(position.rounded()) + reach, entries.count - 1)
        for (i, l) in layers where i < first || i > last { retire(i, l) }
        let middle = CGPoint(x: bounds.midX, y: bounds.midY + coverHeight * 0.11)
        let air = self.air, scale = 1 + (takeoff.scale - 1) * air
        var fresh = abs(velocity) > 3 ? 1 : 2   // new pictures per frame: each is copied to the window server
        if first <= last {
            for i in first...last {
                let e = entries[i], d = CGFloat(i) - position
                let l = layers[i] ?? take(i)
                let key = CoverPictures.key(e, pictureHeight)
                if l.key != key {
                    if let picture = CoverPictures.shared[key] {
                        if fresh > 0 || l.key == nil {
                            // Fades over the empty case; both are solid, so nothing shines through.
                            if l.isEmpty, l.wasShown, abs(velocity) < 12 { l.fadeIn() }
                            l.contents = SharedPixels.contents(picture); l.key = key; l.isEmpty = false; fresh -= 1
                        }
                    } else if l.key == nil || l.isEmpty, let small = CoverPictures.shared.preview(e) {
                        if l.isEmpty, l.wasShown, abs(velocity) < 12 { l.fadeIn() }
                        l.contents = small; l.key = "small"; l.isEmpty = false
                    } else if l.key == nil {
                        l.contents = CoverPictures.shared.empty; l.isEmpty = true; l.key = ""
                    }
                }
                l.wasShown = true
                let t = max(-1, min(1, d))
                let step = Self.room(t) * out
                l.anchorPoint = CGPoint(x: 0.5, y: CoverPictures.face.midY / CoverPictures.size.height)   // the cover's middle
                l.bounds = CGRect(origin: .zero, size: CGSize(width: coverHeight * CoverPictures.size.width, height: coverHeight * CoverPictures.size.height))
                l.position = CGPoint(x: middle.x + d * pitch + (0.62 * t + step) * coverWidth, y: middle.y)
                l.zPosition = -1000 * abs(d)
                l.transform = tilt(t)
                l.isHidden = away && i == target
                if air > 0 {
                    if i == target {
                        l.position = CGPoint(x: l.position.x + (takeoff.point.x - l.position.x) * air, y: l.position.y + (takeoff.point.y - l.position.y) * air)
                        l.transform = CATransform3DMakeScale(scale, scale, 1)
                        l.zPosition = 500
                    } else { l.position.x += (d < 0 ? -1 : 1) * air * bounds.width * 0.5 }   // the others come in from the sides
                }
                l.shade.frame = CoverPictures.face.applying(CGAffineTransform(scaleX: coverHeight, y: coverHeight))
                l.shade.cornerRadius = CaseStyle.current.corner * coverHeight / 330
                l.shade.opacity = Float(min(abs(d), 5) * 0.07)
                l.opacity = 1
                if let t = entrance {
                    let left = 1 - Self.entered(t, d)
                    if i == target { l.opacity = Float(1 - left); l.transform = CATransform3DScale(l.transform, 1 - 0.08 * left, 1 - 0.08 * left, 1) }
                    else { l.position.x += (d < 0 ? -1 : 1) * left * bounds.width * 0.5 }
                }
                if let t = turning {
                    let turn = Self.turned(t, d) * 2 * .pi
                    l.transform = CATransform3DRotate(l.transform, turn, 0, 1, 0)
                    if cos(turn) < 0 { l.shade.opacity = 0.86 }   // the back of the case: no picture the wrong way round
                }
            }
        }
        arrived.removeAll { id in
            guard let i = layers.first(where: { entries.indices.contains($0.key) && entries[$0.key].id == id })?.key else { return true }
            return layers[i]?.key == CoverPictures.key(entries[i], pictureHeight)
        }
        placeDisc(middle)
        load(around: first, last)
    }

    /// How a cover, and the disc in it, leans at a distance to the middle.
    private func tilt(_ t: CGFloat) -> CATransform3D {
        var m = CATransform3DIdentity
        m.m34 = -1 / (coverHeight * 3.2)
        m = CATransform3DRotate(m, reduceMotion ? 0 : -t * 52 * .pi / 180, 0, 1, 0)
        let s = 1 - 0.16 * abs(t)
        return CATransform3DScale(m, s, s, 1)
    }

    /// How far the disc looks out of its case, in cover widths: about half of it.
    private static let slide: CGFloat = 0.5
    /// What the covers move aside for it, by their distance to the middle.
    private static func room(_ t: CGFloat) -> CGFloat { -0.22 + 0.42 * max(0, t) }

    private func placeDisc(_ middle: CGPoint) {
        guard out > 0, !away, let i = index(of: discGame) else { disc.opacity = 0; return }
        let d = CGFloat(i) - position, t = max(-1, min(1, d))
        let size = coverWidth * 0.94
        disc.setSize(size)
        // Fixed to its case: it tilts with it and slides in its plane, so inside it is covered completely.
        let slide = Self.slide * out * coverWidth
        let home = CGPoint(x: middle.x + d * pitch + (0.62 * t + Self.room(t) * out) * coverWidth, y: middle.y)
        disc.zPosition = -1000 * abs(d) - 10
        disc.opacity = 1
        guard air > 0 else {
            disc.position = home
            disc.transform = CATransform3DRotate(CATransform3DTranslate(tilt(t), slide, 0, 0), (1 - out) * 150 * .pi / 180, 0, 0, 1)
            return
        }
        // On its way the disc stays in its case and moves as one with it.
        let s = 1 + (takeoff.scale - 1) * air, reach = (Self.slide - (Self.slide - DiscHandover.pageSlide) * air) * coverWidth * s
        disc.position = CGPoint(x: home.x + (takeoff.point.x - home.x) * air + reach, y: home.y + (takeoff.point.y - home.y) * air)
        disc.zPosition = 490
        disc.transform = CATransform3DMakeScale(s, s, 1)
    }

    /// How much of the way from the page is still ahead: 1 = all of it. Sets off at once and settles softly.
    private var air: CGFloat {
        guard let f = flight else { return 0 }
        let g = 0.6 * f + 0.4 * f * f * (3 - 2 * f)
        return pow(1 - g, 3)
    }

    /// Hands the chosen case to the page that opens. Nil while it is not standing still in sight.
    func give(_ art: ArtSource) -> DiscHandover.Disc? {
        guard isActive || rest != nil, !reduceMotion, flight == nil, let window, let content = window.contentView, entries.indices.contains(target), entries[target].art == art,
              abs(position - CGFloat(target)) < 0.03 else { return nil }
        guard let f = faceInWindow(content), f.maxY > 40, f.minY < content.bounds.height else { return nil }
        let isOut = out > 0.9 && discReady && discGame == entries[target].id
        let print = isOut ? disc.picture : nil, phase = disc.phase
        return .init(art: art, print: print, frame: f, phase: phase)
    }

    /// The page shows the case now.
    func leave() { away = true; place() }
    func comeBack() { guard away, isActive else { return }; away = false; place(); wake() }

    /// The chosen cover, counted from the window's top left.
    private func faceInWindow(_ content: NSView) -> CGRect? {
        guard bounds.width > 0 else { return nil }
        let x = bounds.midX + (CGFloat(target) - position) * pitch + Self.room(0) * out * coverWidth, y = bounds.midY + coverHeight * 0.11
        let c = convert(CGPoint(x: x, y: y), to: content)
        return CGRect(x: c.x - coverWidth / 2, y: (content.isFlipped ? c.y : content.bounds.height - c.y) - coverHeight / 2, width: coverWidth, height: coverHeight)
    }

    /// Takes the case over from the page that just closed, in the first frame that knows where things are.
    private func startFlight() {
        guard began, bounds.width > 0, let window, let content = window.contentView else { return }
        began = false
        guard let h = DiscHandover.take(), !reduceMotion, out == 0, entries.indices.contains(target), entries[target].art == h.art,
              h.frame.maxY > 0, abs(position - CGFloat(target)) < 0.03 else { return }   // scrolled away: nothing to take along
        // The page counts from the window's top left.
        let y = content.isFlipped ? h.frame.midY : content.bounds.height - h.frame.midY
        takeoff = (convert(CGPoint(x: h.frame.midX, y: y), from: content), h.frame.width / max(coverWidth, 1))
        flight = 0
        DiscHandover.taken()
        guard let print = h.print else { return }
        discTask?.cancel(); discTask = nil
        discGame = entries[target].id; discReady = true
        out = 1; outVelocity = 0
        disc.show(print); disc.phase = h.phase
    }

    private func take(_ i: Int) -> CoverLayer {
        let l = spare.popLast() ?? CoverLayer()
        if l.superlayer == nil { layer?.addSublayer(l) }
        l.isHidden = false; l.opacity = 1; l.key = nil; l.isEmpty = false; l.wasShown = false
        layers[i] = l
        return l
    }

    private func retire(_ i: Int, _ l: CoverLayer) {
        layers[i] = nil
        l.isHidden = true; l.contents = nil; l.removeAllAnimations()
        spare.append(l)
    }

    // MARK: Pictures

    /// Loads what is on screen and what will be where the covers come to rest; drops the rest.
    private func load(around first: Int, _ last: Int) {
        guard window != nil, !entries.isEmpty else { return }
        let half = (last - first) / 2 + 3
        CoverPictures.shared.hold(max(last - first, 2 * half) + 5, height: pictureHeight)
        let end = held ? Int(position.rounded()) : target
        var wanted: Set<String> = [], loads = false
        func want(_ i: Int) {
            guard entries.indices.contains(i) else { return }
            let e = entries[i], key = CoverPictures.key(e, pictureHeight)
            guard CoverPictures.shared[key] == nil else { return }
            wanted.insert(key)
            guard loads, loading[key] == nil, loading.count < 3 else { return }   // each one done makes room for the next
            loading[key] = Task { [weak self, pictureHeight] in
                await CoverPictures.shared.load(e, pictureHeight)
                guard let self, !Task.isCancelled else { return }
                self.loading[key] = nil
                self.arrived.insert(e.id)
                self.wake()
            }
        }
        for start in [false, true] {   // first what has become useless goes, then the nearest ones start
            loads = start
            for step in 0...half { want(end + step); if step > 0 { want(end - step) } }
            if abs(velocity) < 8, first <= last { for i in first...last { want(i) } }
            if !start { for (key, task) in loading where !wanted.contains(key) { task.cancel(); loading[key] = nil } }
        }
    }

    /// Small versions of every cover, made quietly from the chosen one outwards: with them, no case
    /// is empty when hundreds fly past.
    private func makePreviews() {
        previews?.cancel()
        guard window != nil, !entries.isEmpty else { return }
        let start = target, list = entries
        let order = list.indices.sorted { abs($0 - start) < abs($1 - start) }.map { list[$0] }.filter { CoverPictures.shared.preview($0) == nil }
        previews = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }   // the page first
            await withTaskGroup(of: Void.self) { group in
                for (n, e) in order.enumerated() {
                    if n >= 4 { await group.next() }
                    if Task.isCancelled { return }
                    group.addTask { await CoverPictures.shared.makePreview(e) }
                }
            }
            self?.wake()
        }
    }

    // MARK: Disc

    private func openDisc() {
        guard isActive, entries.indices.contains(target), CaseStyle.current.hasDisc else { return }
        let e = entries[target]
        guard discGame != e.id || (!discReady && discTask == nil) else { return }
        if out > 0.02 { return }   // the last one is still going in
        discGame = e.id; discReady = false
        discTask?.cancel()
        discTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            guard let print = await DiscPrints.shared.print(e), let self, !Task.isCancelled else { return }
            self.disc.show(print)
            self.discReady = true
            self.wake()
        }
    }

    private func closeDisc(now: Bool = false) {
        discTask?.cancel(); discTask = nil
        discReady = false
        if now { out = 0; outVelocity = 0; discGame = nil }
    }

    // MARK: Trackpad and mouse

    private enum Swipe { case none, undecided(NSEvent), sideways, passed }
    private var swipe = Swipe.none
    private var lastMove: CFTimeInterval = 0
    private var ownsMomentum = false
    private var wheel: CGFloat = 0
    private var dragStart: NSPoint?
    private var dragged = false

    override func scrollWheel(with event: NSEvent) {
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        if !event.momentumPhase.isEmpty {   // the covers have their own momentum
            if !ownsMomentum { super.scrollWheel(with: event) }
            return
        }
        if event.phase.isEmpty {   // a mouse wheel
            guard abs(dx) > abs(dy) else { super.scrollWheel(with: event); return }
            wheel += dx
            if abs(wheel) >= 1 { step(wheel > 0 ? -1 : 1); wheel = 0 }
            return
        }
        if event.phase.contains(.mayBegin) { super.scrollWheel(with: event); return }
        if event.phase.contains(.began) { ownsMomentum = false; swipe = .undecided(event) }
        if case .undecided(let start) = swipe, dx != 0 || dy != 0 {
            if abs(dx) > abs(dy) {
                swipe = .sideways; ownsMomentum = true
                grab(at: event.timestamp)
            } else {
                swipe = .passed
                if start !== event { super.scrollWheel(with: start) }
            }
        }
        switch swipe {
        case .sideways:
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { swipe = .none; release(at: event.timestamp) }
            else { move(by: dx, at: event.timestamp) }
        case .passed:
            super.scrollWheel(with: event)
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { swipe = .none }
        case .undecided, .none:
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { swipe = .none }
        }
    }

    private func step(_ n: Int) {
        let i = min(max(target + n, 0), entries.count - 1)
        go(to: i); tell(i)
    }

    private func grab(at time: TimeInterval) {
        held = true; velocity = 0; lastMove = time
        wake()
    }

    private func move(by points: CGFloat, at time: TimeInterval) {
        guard !entries.isEmpty else { return }
        var delta = -points / pitch
        let end = CGFloat(entries.count - 1)
        if (position <= 0 && delta < 0) || (position >= end && delta > 0) { delta *= 0.3 }   // the ends give a little
        position = min(max(position + delta, -0.6), end + 0.6)
        let dt = max(time - lastMove, 0.004)
        lastMove = time
        velocity = velocity * 0.35 + delta / dt * 0.65
    }

    private func release(at time: TimeInterval) {
        if time - lastMove > 0.08 { velocity = 0 }
        velocity = min(max(velocity, -90), 90)
        let end = entries.count - 1
        let i = min(max(Int((position + velocity * 0.34).rounded()), 0), max(end, 0))
        // As stiff as it takes to roll out evenly, without a jolt when the fingers lift.
        let way = abs(CGFloat(i) - position)
        go(to: i, stiffness: way > 0.6 ? min(max(2 * abs(velocity) / way, 5), 12) : 11)
        tell(i)
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = event.locationInWindow; dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        if !dragged {
            guard abs(event.locationInWindow.x - start.x) > 5 else { return }
            dragged = true; grab(at: event.timestamp)
        }
        move(by: event.deltaX, at: event.timestamp)
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil; dragged = false }
        if dragged { release(at: event.timestamp); return }
        guard dragStart != nil else { return }
        let x = convert(event.locationInWindow, from: nil).x
        // Front to back: the first cover under the pointer.
        for (i, l) in layers.sorted(by: { abs(CGFloat($0.key) - position) < abs(CGFloat($1.key) - position) }) {
            let t = min(abs(CGFloat(i) - position), 1)
            let half = coverWidth / 2 * (1 - 0.16 * t) * (reduceMotion ? 1 : cos(t * 52 * .pi / 180))
            let onDisc = i == target && out > 0.5 && abs(x - disc.frame.midX) < coverWidth * 0.47 && x > l.position.x
            guard abs(x - l.position.x) < half || onDisc else { continue }
            if i == target { open(entries[i]) } else { go(to: i); tell(i) }
            return
        }
    }
}

private extension Set {
    mutating func removeAll(where gone: (Element) -> Bool) { self = filter { !gone($0) } }
}

/// One cover. `shade` darkens it the further it stands from the middle.
private final class CoverLayer: CALayer {
    let shade = CALayer()
    var key: String?
    var isEmpty = false
    var wasShown = false

    override init() {
        super.init()
        minificationFilter = .trilinear
        shade.backgroundColor = .black
        shade.cornerCurve = .continuous
        addSublayer(shade)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func fadeIn() {
        let fade = CATransition()
        fade.type = .fade; fade.duration = 0.22
        add(fade, forKey: "fade")
    }
}

/// Finished cover pictures, made off the main thread and kept in memory.
@MainActor
final class CoverPictures {
    static let shared = CoverPictures()

    /// The picture around a cover of height 1: room for the shadow, below it the reflection.
    nonisolated static let margin: CGFloat = 0.1
    nonisolated static let reflection: CGFloat = 0.22
    nonisolated static let size = CGSize(width: 2 / 3 + 2 * margin, height: margin + 1 + 0.01 + reflection)
    nonisolated static let face = CGRect(x: margin, y: 0.01 + reflection, width: 2 / 3, height: 1)

    private let cache = NSCache<NSString, CGImage>()
    /// A case without its cover yet: solid, so the ones behind it don't show.
    private(set) var empty: CGImage?

    private init() {
        cache.totalCostLimit = 80 << 20
        empty = Self.draw(nil, wide: false, name: nil, height: 360)?.cg
    }

    static func key(_ e: CatalogEntry, _ height: Int) -> String { "\(CaseStyle.current.rawValue) \(height) \(e.appID ?? 0) \(e.cover?.path ?? "") \(e.appID == nil ? e.name : "")" }
    subscript(key: String) -> CGImage? { cache.object(forKey: key as NSString) }

    func load(_ e: CatalogEntry, _ height: Int) async {
        let key = Self.key(e, height)
        guard self[key] == nil else { return }
        let art = await SteamArt.assets(e.art)
        guard !Task.isCancelled else { return }
        let found = await ArtworkCache.shared.first(of: art.portrait + art.header, .cover, keep: false)
        guard !Task.isCancelled else { return }
        let source = found?.image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(DecodedImage.init)
        let wide = found.map { art.header.contains($0.url) } ?? false
        let name = e.name
        let drawn = await Task.detached(priority: .medium) { Self.draw(source, wide: wide, name: name, height: CGFloat(height)) }.value
        guard let cg = drawn?.cg else { return }
        cache.setObject(cg, forKey: key as NSString, cost: cg.bytesPerRow * cg.height)
    }

    /// Room for what the window shows and a little more: fewer would load again and again, and Core Animation
    /// keeps a second copy of each.
    func hold(_ count: Int, height: Int) {
        let h = Double(height) * 2, bytes = Int(h * Self.size.width * h * Self.size.height) * 4 * count
        if cache.totalCostLimit != bytes { cache.totalCostLimit = bytes }
    }
    func makeRoom() { cache.removeAllObjects() }
    func clear() { cache.removeAllObjects(); small = [:]; empty = Self.draw(nil, wide: false, name: nil, height: 360)?.cg }

    /// About 150 KB each, kept for as long as Medium runs.
    private var small: [ArtSource: CGImage] = [:]
    func preview(_ e: CatalogEntry) -> CGImage? { small[e.art] }

    func makePreview(_ e: CatalogEntry) async {
        guard small[e.art] == nil, !e.art.isEmpty else { return }
        let art = await SteamArt.assets(e.art)
        guard !Task.isCancelled, let found = await ArtworkCache.shared.first(of: art.portrait + art.header, .row, keep: false),
              let cg = found.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let source = DecodedImage(cg: cg), wide = art.header.contains(found.url)
        small[e.art] = await Task.detached(priority: .utility) { Self.draw(source, wide: wide, name: nil, height: 90) }.value?.cg
    }

    private nonisolated static func canvas(_ w: CGFloat, _ h: CGFloat) -> CGContext? {
        // The window server's own pixel format: no conversion on upload.
        CGContext(data: nil, width: Int(w.rounded(.up)), height: Int(h.rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    private nonisolated static func gradient(_ stops: [(CGFloat, CGFloat, CGFloat)]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                   colors: stops.map { CGColor(srgbRed: $0.1, green: $0.1, blue: $0.1, alpha: $0.2) } as CFArray, locations: stops.map(\.0))
    }

    /// The picture's own colour, for the plastic around it.
    private nonisolated static func tone(_ cg: CGImage) -> CGColor? { ArtPalette.tint(of: cg).map { NSColor($0).cgColor } }

    /// Turns the plain front into another kind of case. `picture` is the front as it would be without one.
    private nonisolated static func dress(_ style: CaseStyle, _ picture: CGImage, tint: CGColor?, in c: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let all = CGRect(x: 0, y: 0, width: w, height: h), tint = tint ?? CGColor(srgbRed: 0.25, green: 0.3, blue: 0.42, alpha: 1)
        func grey(_ v: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: v, green: v, blue: v, alpha: a) }
        func shade(_ r: CGRect, _ stops: [(CGFloat, CGFloat, CGFloat)], sideways: Bool = false) {
            guard let g = gradient(stops) else { return }
            c.saveGState(); c.clip(to: r)
            c.drawLinearGradient(g, start: CGPoint(x: r.minX, y: sideways ? r.minY : r.maxY), end: sideways ? CGPoint(x: r.maxX, y: r.minY) : CGPoint(x: r.minX, y: r.minY), options: [])
            c.restoreGState()
        }
        /// The art without distortion inside a smaller window; what does not fit is cut at top and bottom or the sides.
        func art(in r: CGRect, corner: CGFloat = 0) {
            c.saveGState()
            c.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil)); c.clip()
            let s = max(r.width / w, r.height / h)
            c.draw(picture, in: CGRect(x: r.midX - w * s / 2, y: r.midY - h * s / 2, width: w * s, height: h * s))
            c.restoreGState()
            c.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
            c.setStrokeColor(grey(0, 0.35)); c.setLineWidth(h * 0.004); c.strokePath()
        }
        switch style {
        case .plain: break
        case .console:   // coloured, see-through plastic with a band on top
            c.setFillColor(tint); c.fill(all)
            shade(all, [(0, 1, 0.3), (0.12, 1, 0.05), (1, 0, 0.3)])
            let band = h * 0.085, rim = w * 0.035
            art(in: CGRect(x: rim * 1.6, y: rim, width: w - rim * 2.6, height: h - band - rim), corner: h * 0.006)
            c.setFillColor(grey(1, 0.75))
            c.fill(CGRect(x: rim * 1.6, y: h - band * 0.55, width: w * 0.2, height: h * 0.007))
            c.setFillColor(grey(1, 0.4))
            c.fill(CGRect(x: rim * 1.6 + w * 0.23, y: h - band * 0.55, width: w * 0.06, height: h * 0.007))
        case .jewel:   // dark hinge on the left, clear plastic all around
            c.setFillColor(grey(0.1)); c.fill(all)
            let hinge = w * 0.085, rim = w * 0.018
            shade(CGRect(x: 0, y: 0, width: hinge, height: h), [(0, 1, 0.22), (0.35, 1, 0.02), (0.7, 1, 0.14), (1, 0, 0.5)], sideways: true)
            c.setFillColor(grey(0, 0.45))
            for k in 0..<26 { c.fill(CGRect(x: hinge * 0.3, y: h * (0.03 + 0.0365 * CGFloat(k)), width: hinge * 0.34, height: h * 0.012)) }
            art(in: CGRect(x: hinge, y: rim, width: w - hinge - rim, height: h - 2 * rim))
            c.setFillColor(grey(1, 0.25)); c.fill(CGRect(x: hinge, y: 0, width: h * 0.003, height: h))
            // The four small tabs that hold the booklet.
            c.setFillColor(grey(1, 0.3))
            for y in [h * 0.22, h * 0.76] { c.fillEllipse(in: CGRect(x: w - rim * 2.4, y: y, width: rim * 2, height: h * 0.05)) }
        case .box:   // cardboard with a side that shows, worn at the edges
            let side = w * 0.1
            c.setFillColor(tint); c.fill(CGRect(x: 0, y: 0, width: side, height: h))
            shade(CGRect(x: 0, y: 0, width: side, height: h), [(0, 0, 0.6), (1, 0, 0.25)], sideways: true)
            art(in: CGRect(x: side, y: 0, width: w - side, height: h))
            c.setFillColor(grey(0.93, 0.5)); c.fill(CGRect(x: side, y: 0, width: h * 0.0035, height: h))
            var seed: UInt32 = 11
            func random() -> CGFloat { seed = seed &* 1_664_525 &+ 1_013_904_223; return CGFloat(seed) / CGFloat(UInt32.max) }
            for _ in 0..<70 {   // small scuffs along the edges
                let long = random() * h * 0.03 + h * 0.004, thin = random() * h * 0.003 + h * 0.001
                c.setFillColor(grey(0.95, 0.12 + random() * 0.3))
                switch Int(random() * 3.99) {
                case 0: c.fill(CGRect(x: random() * w, y: h - thin, width: long, height: thin))
                case 1: c.fill(CGRect(x: random() * w, y: 0, width: long, height: thin))
                case 2: c.fill(CGRect(x: w - thin, y: random() * h, width: thin, height: long))
                default: c.fill(CGRect(x: side - thin, y: random() * h, width: thin, height: long))
                }
            }
        case .cartridge:   // a grey module with grooves and a label
            c.setFillColor(grey(0.56)); c.fill(all)
            shade(all, [(0, 1, 0.35), (0.06, 1, 0.08), (0.9, 0, 0.12), (1, 0, 0.4)])
            let top = h * 0.17
            for k in 0..<6 {
                let y = h - h * 0.028 - h * 0.022 * CGFloat(k)
                c.setFillColor(grey(0, 0.34)); c.fill(CGRect(x: w * 0.09, y: y, width: w * 0.82, height: h * 0.009))
                c.setFillColor(grey(1, 0.22)); c.fill(CGRect(x: w * 0.09, y: y - h * 0.004, width: w * 0.82, height: h * 0.004))
            }
            let label = CGRect(x: w * 0.09, y: h * 0.13, width: w * 0.82, height: h - top - h * 0.13)
            c.addPath(CGPath(roundedRect: label.insetBy(dx: -w * 0.016, dy: -w * 0.016), cornerWidth: h * 0.022, cornerHeight: h * 0.022, transform: nil))
            c.setFillColor(grey(0, 0.28)); c.fillPath()
            art(in: label, corner: h * 0.016)
            // Where it goes in.
            let arrow = CGMutablePath(), y = h * 0.088
            arrow.move(to: CGPoint(x: w * 0.46, y: y)); arrow.addLine(to: CGPoint(x: w * 0.54, y: y)); arrow.addLine(to: CGPoint(x: w * 0.5, y: y - h * 0.032)); arrow.closeSubpath()
            c.addPath(arrow); c.setFillColor(grey(0, 0.35)); c.fillPath()
        }
    }

    /// `height`: the cover's, in points; drawn for a 2× display.
    nonisolated static func draw(_ art: DecodedImage?, wide: Bool, name: String?, height: CGFloat, style: CaseStyle = .current) -> DecodedImage? {
        let h = height * 2, w = (h * 2 / 3).rounded(), px = h / 330   // measures below: pixels for a cover 330 high
        guard let front = canvas(w, h) else { return nil }
        // Whole pixels, whatever the size: else a cover shifts a little when its sharp picture arrives.
        let sheet = CGSize(width: h * size.width, height: h * size.height)
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        front.interpolationQuality = .high
        front.setFillColor(CGColor(srgbRed: 0.17, green: 0.16, blue: 0.23, alpha: 1))
        front.fill(all)
        func fill(_ cg: CGImage, _ fit: Bool, in ctx: CGContext, _ r: CGRect) {
            let sx = r.width / CGFloat(cg.width), sy = r.height / CGFloat(cg.height), s = fit ? min(sx, sy) : max(sx, sy)
            let size = CGSize(width: CGFloat(cg.width) * s, height: CGFloat(cg.height) * s)
            ctx.draw(cg, in: CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height))
        }
        if let cg = art?.cg {
            if wide {   // the store header on a blurred copy of itself
                if let tiny = canvas(12, 18) {
                    tiny.interpolationQuality = .high
                    fill(cg, false, in: tiny, CGRect(x: 0, y: 0, width: 12, height: 18))
                    if let soft = tiny.makeImage() { front.draw(soft, in: all.insetBy(dx: -w * 0.06, dy: -h * 0.06)) }
                }
                fill(cg, true, in: front, all)
            } else {
                fill(cg, false, in: front, all)
            }
        } else if let g = gradient([(0, 1, 0.12), (1, 0, 0.25)]) {
            front.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: .zero, options: [])
            if let name {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: front, flipped: false)
                let style = NSMutableParagraphStyle(); style.alignment = .center
                let text = NSAttributedString(string: name, attributes: [.font: Typeface.font(h * 0.062 / Accessible.textScale, .bold), .foregroundColor: NSColor.white, .paragraphStyle: style])
                let box = text.boundingRect(with: CGSize(width: w * 0.82, height: h * 0.7), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                text.draw(with: CGRect(x: w * 0.09, y: (h - box.height) / 2, width: w * 0.82, height: box.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        if style != .plain, let picture = front.makeImage() { dress(style, picture, tint: art.flatMap { tone($0.cg) }, in: front, w, h) }
        // The spine's fold on the left, gloss from the top left.
        if style == .plain || style == .console, let fold = gradient([(0, 1, 0.35), (0.5, 0, 0.35), (1, 0, 0)]) {
            front.drawLinearGradient(fold, start: .zero, end: CGPoint(x: 11 * px, y: 0), options: [])
        }
        if let gloss = gradient([(0, 1, style == .jewel ? 0.34 : style == .box || style == .cartridge ? 0.05 : 0.16), (0.5, 1, 0)]) {
            front.drawLinearGradient(gloss, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
        }
        guard let flat = front.makeImage() else { return nil }

        let place = CGRect(x: h * face.minX, y: h * face.minY, width: w, height: h)
        let outline = CGPath(roundedRect: place, cornerWidth: style.corner * px, cornerHeight: style.corner * px, transform: nil)
        func cover(_ ctx: CGContext) {
            ctx.saveGState()
            ctx.addPath(outline); ctx.clip()
            ctx.draw(flat, in: place)
            ctx.addPath(outline); ctx.setLineWidth(2 * px); ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.2)); ctx.strokePath()
            ctx.restoreGState()
        }
        func whole(_ page: CGContext) {
            page.scaleBy(x: CGFloat(page.width) / sheet.width, y: CGFloat(page.height) / sheet.height)
            // Reflection: the lower end, upside down, fading out.
            page.interpolationQuality = .high
            page.saveGState()
            let floor = CGRect(x: 0, y: 0, width: sheet.width, height: h * reflection)
            page.clip(to: floor)
            page.translateBy(x: 0, y: 2 * place.minY - h * 0.01); page.scaleBy(x: 1, y: -1)
            cover(page)
            page.restoreGState()
            page.saveGState()
            page.setBlendMode(.destinationIn)
            if let fade = gradient([(0, 0, 0), (1, 0, 0.32)]) {
                page.clip(to: floor)
                page.drawLinearGradient(fade, start: .zero, end: CGPoint(x: 0, y: floor.maxY), options: [])
            }
            page.restoreGState()
            page.saveGState()
            page.setShadow(offset: CGSize(width: 0, height: -7 * px), blur: 26 * px, color: CGColor(gray: 0, alpha: 0.5))
            page.addPath(outline); page.setFillColor(CGColor(gray: 0, alpha: 1)); page.fillPath()
            page.restoreGState()
            cover(page)
        }
        // The small ones are many and stay for good: as ordinary pictures they cost less.
        if height > 120 { return SharedPixels.picture(Int(sheet.width.rounded(.up)), Int(sheet.height.rounded(.up)), whole).map(DecodedImage.init) }
        guard let page = canvas(sheet.width, sheet.height) else { return nil }
        whole(page)
        return page.makeImage().map(DecodedImage.init)
    }
}

/// A game's case with its disc, handed from the covers to the game's page and back, so that it is one thing
/// that travels and never two that fade.
@MainActor
enum DiscHandover {
    /// `frame` is the case's front, counted from the window's top left. No print: the disc is not out.
    struct Disc { var art: ArtSource; var print: CGImage?; var frame: CGRect; var phase: CFTimeInterval = 0 }
    /// How far the disc looks out of its case on a page, in case widths.
    static let pageSlide: CGFloat = 0.41
    static let stages = NSHashTable<CoverStageView>.weakObjects()
    private static var disc: Disc?

    // From the page to the covers.
    static func offer(_ d: Disc, taken: @escaping (Bool) -> Void) { disc = d; onTaken = taken }
    /// Hides the page's own case while another view has it, so there are never two.
    private static var onTaken: (Bool) -> Void = { _ in }
    static func taken() { onTaken(true) }
    static var isPending: Bool { disc != nil }
    static func take() -> Disc? {
        defer { disc = nil }
        return disc
    }
    static func withdraw(_ art: ArtSource) { if disc?.art == art { disc = nil } }

    // From the covers to the page.
    static func fromCovers(_ art: ArtSource) -> Disc? {
        guard !art.isEmpty else { return nil }
        for s in stages.allObjects where s.window != nil { if let d = s.give(art) { s.leave(); return d } }
        return nil
    }

    /// Where the case stands right now, on whichever page: the launch starts from there.
    static func spot(_ art: ArtSource) -> Disc? {
        if let d = disc, d.art == art { onTaken(true); return d }
        return fromCovers(art)
    }
    /// The launch is over: the case stands in its place again.
    static func putBack() {
        onTaken(false)
        for s in stages.allObjects { s.comeBack() }
    }
}

/// Printed discs, kept for the way from the covers to a game's page and back.
@MainActor
final class DiscPrints {
    static let shared = DiscPrints()
    private let cache = { let c = NSCache<NSString, CGImage>(); c.countLimit = 12; return c }()
    func makeRoom() { cache.removeAllObjects() }

    func print(_ e: CatalogEntry, style: DiscStyle = .current) async -> CGImage? {
        let key = "\(style.rawValue) \(CoverPictures.key(e, 0))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        func plain(_ i: NSImage?) -> DecodedImage? { i?.cgImage(forProposedRect: nil, context: nil, hints: nil).map(DecodedImage.init) }
        let art = await SteamArt.assets(e.art), pictures = ArtworkCache.shared
        let wide = await pictures.first(of: art.hero, .poster)
        // The user's own cover may stand first among the wide pictures: portrait ones are no disc print.
        let clean = wide.map { $0.image.size.width > $0.image.size.height * 1.3 } ?? false
        let other = clean ? nil : await pictures.first(of: art.portrait + art.header, .poster)
        guard !Task.isCancelled else { return nil }
        let picture = plain(clean ? wide?.image : other?.image ?? wide?.image)
        let made = await Task.detached(priority: .userInitiated) { DiscLayer.printed(art: picture, clean: clean, style: style) }.value?.cg
        if let made { cache.setObject(made, forKey: key) }
        return made
    }
}

/// A game disc: the art printed on it, a still sheen on top, a real hole in the middle. All of it
/// ready-made pictures, so turning it costs no drawing.
@MainActor
final class DiscLayer: CALayer {
    private nonisolated(unsafe) let base = CALayer()
    private nonisolated(unsafe) let turning = CALayer()
    private nonisolated(unsafe) let print = CALayer()
    private nonisolated(unsafe) let sheen = CALayer()
    private nonisolated static let pixels: CGFloat = 640
    private nonisolated static let room: CGFloat = 1.16   // the shadow's

    override nonisolated init() {
        super.init()
        MainActor.assumeIsolated {
            dress()
            turning.addSublayer(print)
            for l in [base, turning, sheen] { addSublayer(l) }
            setRunning(turning, false)
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0; spin.toValue = -2 * Double.pi
            spin.duration = 9; spin.repeatCount = .infinity; spin.isRemovedOnCompletion = false
            spin.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            print.add(spin, forKey: "spin")
        }
    }
    override nonisolated init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    /// Always of this kind, whatever the settings say.
    convenience init(style: DiscStyle) { self.init(); fixed = style; dress() }
    private nonisolated(unsafe) var fixed: DiscStyle?

    func setSpinning(_ on: Bool) { setRunning(turning, on) }
    /// Turned by hand from now on: this many turns, clockwise.
    func pose(_ turns: Double) {
        print.removeAnimation(forKey: "spin")
        print.transform = CATransform3DMakeRotation(-2 * .pi * turns.truncatingRemainder(dividingBy: 1), 0, 0, 1)
    }
    private(set) nonisolated(unsafe) var picture: CGImage?
    /// How far it has turned, in seconds: a disc that changes hands goes on from there.
    var phase: CFTimeInterval {
        get { turning.convertTime(CACurrentMediaTime(), from: nil) }
        set {
            if turning.speed == 0 { turning.timeOffset = newValue; return }
            turning.beginTime = 0; turning.timeOffset = 0
            turning.beginTime = turning.convertTime(CACurrentMediaTime(), from: nil) - newValue
        }
    }
    private func dress() {
        let style = fixed ?? .current, still = Self.still(style)
        if base.contents == nil || worn != style { base.contents = SharedPixels.contents(still.base); sheen.contents = SharedPixels.contents(still.sheen); worn = style }
    }
    private nonisolated(unsafe) var worn = DiscStyle.printed

    /// At once: a fade would stand still, and show the last game's print, while the disc does not turn.
    func show(_ image: CGImage) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        dress()
        picture = image; print.contents = SharedPixels.contents(image)
        CATransaction.commit()
    }

    func setSize(_ d: CGFloat) {
        guard bounds.width != d else { return }
        bounds = CGRect(x: 0, y: 0, width: d, height: d)
        let r = bounds
        base.frame = r.insetBy(dx: -d * (Self.room - 1) / 2, dy: -d * (Self.room - 1) / 2)
        turning.frame = r; print.bounds = r; print.position = CGPoint(x: r.midX, y: r.midY)
        sheen.frame = r
    }

    private nonisolated static func canvas(_ side: CGFloat) -> CGContext? {
        CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    private nonisolated static func ring(_ c: CGContext, in r: CGRect, hole: CGFloat) {
        c.addEllipse(in: r)
        c.addEllipse(in: CGRect(x: r.midX, y: r.midY, width: 0, height: 0).insetBy(dx: -r.width * hole, dy: -r.width * hole))
    }

    /// Only the game's wide art, no name and no logo. Without wide art the colours of the cover take its place,
    /// because a cover's own lettering would be cut off by the round edge and the hole.
    nonisolated static func printed(art: DecodedImage?, clean: Bool, style: DiscStyle = .current) -> DecodedImage? {
        guard let c = canvas(pixels) else { return nil }
        let r = CGRect(x: 0, y: 0, width: pixels, height: pixels), d = pixels
        c.interpolationQuality = .high
        c.saveGState()
        ring(c, in: r.insetBy(dx: 1, dy: 1), hole: 0.06); c.clip(using: .evenOdd)
        func fill(_ cg: CGImage, in ctx: CGContext, _ side: CGFloat) {
            let s = max(side / CGFloat(cg.width), side / CGFloat(cg.height)), w = CGFloat(cg.width) * s, h = CGFloat(cg.height) * s
            ctx.draw(cg, in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        let label = r.insetBy(dx: d * 0.31, dy: d * 0.31)
        if style == .vinyl {
            // Black with fine grooves; the art is the label in the middle.
            c.setFillColor(CGColor(gray: 0.055, alpha: 1)); c.fill(r)
            c.setLineWidth(1)
            for (i, x) in stride(from: 0.03, to: 0.29, by: 0.0065).enumerated() {
                c.setStrokeColor(CGColor(gray: 1, alpha: i % 9 == 8 ? 0.02 : 0.075)); c.strokeEllipse(in: r.insetBy(dx: d * x, dy: d * x))
            }
            c.addEllipse(in: label); c.clip()
        }
        c.setFillColor(CGColor(srgbRed: 0.16, green: 0.16, blue: 0.24, alpha: 1)); if style != .clear { c.fill(r) }
        if style == .clear { c.setAlpha(0.5) }
        if style == .gold { c.setFillColor(CGColor(srgbRed: 0.86, green: 0.67, blue: 0.3, alpha: 1)); c.fill(r); c.setBlendMode(.luminosity); c.setAlpha(0.6) }
        if let art {
            if clean {
                if style == .vinyl {
                    // The whole picture's height on the small label.
                    c.translateBy(x: label.minX, y: label.minY); fill(art.cg, in: c, label.width); c.translateBy(x: -label.minX, y: -label.minY)
                } else { fill(art.cg, in: c, d) }
            } else if let tiny = canvas(9) {   // only the colours
                tiny.interpolationQuality = .high
                fill(art.cg, in: tiny, 9)
                if let soft = tiny.makeImage() { c.draw(soft, in: r.insetBy(dx: -d * 0.08, dy: -d * 0.08)) }
            }
        }
        c.restoreGState()
        if style == .vinyl { return c.makeImage().map { DecodedImage(cg: SharedPixels.moved($0)) } }
        // The bare edge and the ring around the middle that every disc has.
        c.setStrokeColor(CGColor(gray: 0.9, alpha: 0.5)); c.setLineWidth(d * 0.012); c.strokeEllipse(in: r.insetBy(dx: d * 0.008, dy: d * 0.008))
        c.setStrokeColor(CGColor(gray: 1, alpha: 0.35)); c.setLineWidth(1.5); c.strokeEllipse(in: r.insetBy(dx: d * 0.33, dy: d * 0.33))
        return c.makeImage().map { DecodedImage(cg: SharedPixels.moved($0)) }
    }

    /// Drawn once; the app asks for it early, off the main thread, so that no page waits for it.
    nonisolated static func still(_ s: DiscStyle) -> (base: CGImage?, sheen: CGImage?) {
        switch s { case .printed, .gold: plainStill; case .vinyl: vinylStill; case .clear: clearStill }
    }
    private nonisolated(unsafe) static let plainStill = fixtures(.printed)
    private nonisolated(unsafe) static let vinylStill = fixtures(.vinyl)
    private nonisolated(unsafe) static let clearStill = fixtures(.clear)

    private nonisolated static func fixtures(_ style: DiscStyle) -> (base: CGImage?, sheen: CGImage?) {
        let side = pixels * room, r = CGRect(x: (side - pixels) / 2, y: (side - pixels) / 2, width: pixels, height: pixels)
        let b = canvas(side)
        if let b {
            b.setShadow(offset: CGSize(width: 0, height: -12), blur: 34, color: CGColor(gray: 0, alpha: 0.55))
            ring(b, in: r.insetBy(dx: 2, dy: 2), hole: 0.06)
            b.setFillColor(CGColor(gray: style == .clear ? 0.85 : 0.4, alpha: style == .clear ? 0.3 : 1)); b.fillPath(using: .evenOdd)
        }
        let s = canvas(pixels), full = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        if let s {
            s.saveGState()
            ring(s, in: full.insetBy(dx: 1, dy: 1), hole: 0.06); s.clip(using: .evenOdd)
            let light: [CGFloat] = style == .vinyl ? [0.2, 0, 0.05, 0, 0.18, 0, 0.05, 0, 0.2] : [0.45, 0.03, 0.18, 0, 0.4, 0.03, 0.2, 0, 0.45]
            // One gradient around the middle: wedges side by side left a pattern of fine lines.
            let steps = light.indices.map { CGFloat($0) / CGFloat(light.count - 1) }
            if let around = CGGradient(colorsSpace: s.colorSpace, colors: light.map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0) } as CFArray, locations: steps) {
                CGContextDrawConicGradient(s, around, CGPoint(x: full.midX, y: full.midY), -.pi / 2)
            }
            if style != .vinyl {
            let hub = CGRect(x: full.midX, y: full.midY, width: 0, height: 0).insetBy(dx: -pixels * 0.14, dy: -pixels * 0.14)
            s.setFillColor(CGColor(gray: 0.92, alpha: 0.75)); s.fillEllipse(in: hub)
            s.setStrokeColor(CGColor(gray: 1, alpha: 0.6)); s.setLineWidth(2); s.strokeEllipse(in: hub)
            }
            s.restoreGState()
        }
        return (b?.makeImage().map(SharedPixels.moved), s?.makeImage().map(SharedPixels.moved))
    }
}
