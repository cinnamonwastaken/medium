import AppKit
import SwiftUI

/// Medium opened from its disk image or from Downloads: it offers to move into Applications by itself.
/// From there it can also update itself, which it cannot on a disk image.
enum MoveIn {
    enum Way: Equatable { case install, update(from: String), open }
    enum Problem: Error { case failed }

    @MainActor static let needed: Bool = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MEDIUM_MOVEIN"] != nil { return true }
        #endif
        return Bundle.main.bundleIdentifier == UpdateInstall.identifier && isPassing(Bundle.main.bundleURL) && !(isDownload && UserDefaults.standard.bool(forKey: declined))
    }()
    private static let declined = "moveInDeclined"
    private static var isDownload: Bool { isPassing(Bundle.main.bundleURL, readOnly: false) && !Bundle.main.bundlePath.contains("/AppTranslocation/") }
    /// Who keeps Medium in Downloads on purpose is not asked at every start.
    @MainActor static func stay() { if isDownload { UserDefaults.standard.set(true, forKey: declined) } }

    /// Places where an app only lies until it is installed.
    nonisolated static func isPassing(_ app: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser, readOnly: Bool? = nil) -> Bool {
        let path = app.standardizedFileURL.path
        guard app.pathExtension == "app" else { return false }
        return path.contains("/AppTranslocation/") || path.hasPrefix(home.appending(path: "Downloads").path + "/")
            || (readOnly ?? ((try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true))
    }

    /// Applications; without the right to write there, the one in the person's own folder.
    nonisolated static var target: URL {
        let all = URL(filePath: "/Applications", directoryHint: .isDirectory), own = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications", directoryHint: .isDirectory)
        return (FileManager.default.isWritableFile(atPath: all.path) ? all : own).appending(path: "Medium.app", directoryHint: .isDirectory)
    }
    nonisolated static func version(of app: URL) -> String? {
        guard let d = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")), let i = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              i["CFBundleIdentifier"] as? String == UpdateInstall.identifier else { return nil }
        return i["CFBundleShortVersionString"] as? String
    }
    nonisolated static func way(there: String?, mine: String) -> Way {
        guard let there else { return .install }
        return there.compare(mine, options: .numeric) == .orderedAscending ? .update(from: there) : .open
    }

    /// Copies this Medium beside its place, checks the copy and only then swaps. A program that is not Medium is never replaced.
    nonisolated static func install(_ app: URL, to target: URL, version: String, progress: @Sendable (Double) -> Void) throws {
        let files = FileManager.default, folder = target.deletingLastPathComponent(), there = files.fileExists(atPath: target.path)
        guard !there || Self.version(of: target) != nil else { throw Problem.failed }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: ".Medium-new-\(UUID().uuidString).app", directoryHint: .isDirectory)
        do {
            progress(0.12)
            guard UpdateInstall.run("/usr/bin/ditto", [app.path, copy.path]).ok else { throw Problem.failed }
            progress(0.55)
            // The person has just allowed this very program to run and pressed "Install": macOS need not ask the same again for its copy.
            _ = UpdateInstall.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", copy.path])
            try UpdateInstall.check(copy, version: version)
            progress(0.92)
            if there { UpdateInstall.removeOld(try UpdateInstall.swap(target, with: copy), running: target) } else { try files.moveItem(at: copy, to: target) }
            progress(1)
        } catch {
            try? files.removeItem(at: copy)
            throw error
        }
    }

    @MainActor static var isOpenElsewhere: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: UpdateInstall.identifier).contains { $0.processIdentifier != getpid() && $0.bundleURL?.standardizedFileURL.path == target.standardizedFileURL.path }
    }
    @MainActor static func go() {
        try? UpdateInstall.relauncher(after: getpid(), open: target).run()
        NSApp.terminate(nil)
    }
}

/// Words on the left, on the right Medium's disc with the progress as a ring around it. The Windows installer looks the same (UI/SetupWindow.cs).
struct InstallerView: View {
    enum Phase: Equatable { case ready, works, done, failed(String) }
    var skip: () -> Void
    @State private var phase = Phase.ready
    @State private var part = 0.0
    @State private var spin = Spin()
    @Environment(\.lessMotion) private var still
    private let mine = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
    private var way: MoveIn.Way { MoveIn.way(there: MoveIn.version(of: MoveIn.target), mine: mine) }

    var body: some View {
        HStack(spacing: 70) {
            VStack(alignment: .leading, spacing: 0) { words }
                .frame(width: 400, alignment: .leading)
                .id("\(phase)").transition(still ? .opacity : .opacity.combined(with: .offset(y: 12)))
            disc
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { g in
                ZStack {
                    Color(red: 13 / 255, green: 12 / 255, blue: 19 / 255)
                    glow(Color(red: 0.47, green: 0.38, blue: 1), 0.46, 0.8).position(x: g.size.width * 0.72, y: g.size.height * 0.18)
                    glow(Color(red: 0.27, green: 0.67, blue: 1), 0.28, 0.66).position(x: g.size.width * 0.88, y: g.size.height * 0.86)
                    glow(Color(red: 1, green: 0.47, blue: 0.7), 0.18, 0.6).position(x: g.size.width * 0.04, y: g.size.height * 0.96)
                }
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .animation(.smooth(duration: 0.4), value: phase)
    }

    private func glow(_ c: Color, _ strength: Double, _ size: Double) -> some View {
        GeometryReader { g in
            let r = max(g.size.width, g.size.height) * size
            RadialGradient(colors: [c.opacity(strength), c.opacity(strength / 3), c.opacity(0)], center: .center, startRadius: 0, endRadius: r / 2).frame(width: r, height: r).position(x: g.size.width / 2, y: g.size.height / 2)
        }
    }

    @ViewBuilder private var words: some View {
        switch phase {
        case .ready:
            switch way {
            case .install:
                title(L("Medium installieren"))
                say(L("Alle deine Spiele an einem Ort. Medium zieht selbst in den Programme-Ordner um."))
                press(L("Installieren"), install)
            case .update(let from):
                title(L("Medium aktualisieren"))
                say(L("Von Version \(from) auf \(mine). Deine Spiele und Einstellungen bleiben."))
                press(L("Aktualisieren"), install)
            case .open:
                title(L("Medium ist schon da"))
                say(L("Im Programme-Ordner liegt es bereits. Öffne es von dort, dann hält es sich selbst aktuell."))
                press(L("Medium öffnen")) { MoveIn.go() }
            }
            Button("Ohne Installation öffnen") { MoveIn.stay(); skip() }.buttonStyle(.plain).font(.ui(14, .medium)).foregroundStyle(QuietStyle()).padding(.top, 18).keyStop(corner: 8)
        case .works:
            title(L("Gleich fertig"))
            say(L("Medium bekommt seinen Platz auf diesem Mac."))
        case .done:
            title(L("Medium ist da"))
            say(L("Es öffnet sich gleich von selbst."))
        case .failed(let why):
            title(L("Das ging nicht"))
            say(why)
            press(L("Noch einmal"), install)
            Button("Ohne Installation öffnen") { MoveIn.stay(); skip() }.buttonStyle(.plain).font(.ui(14, .medium)).foregroundStyle(QuietStyle()).padding(.top, 18).keyStop(corner: 8)
        }
    }
    private func title(_ s: String) -> some View { Text(s).font(.ui(44, .bold)).fixedSize(horizontal: false, vertical: true) }
    private func say(_ s: String) -> some View { Text(s).font(.ui(17)).lineSpacing(4).foregroundStyle(.white.opacity(0.8)).fixedSize(horizontal: false, vertical: true).padding(.top, 14) }
    private func press(_ s: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(s) }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction).padding(.top, 28)
    }

    private var disc: some View {
        TimelineView(.animation(minimumInterval: nil, paused: still)) { t in
            let _ = spin.step(t.date, works: phase == .works, to: part, still: still)
            ZStack {
                TurningDisc.picture(340).rotationEffect(.degrees(spin.angle))
                if phase == .works || phase == .done {
                    Circle().stroke(.white.opacity(0.14), lineWidth: 4)
                    Circle().trim(from: 0, to: still ? part : spin.shown).stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                }
            }
            .frame(width: 390, height: 390)
        }
        .accessibilityHidden(true)
    }

    /// Turns slowly, and quicker while something happens. The ring follows what is really done, but never jumps.
    private final class Spin {
        var angle = 0.0, shown = 0.0
        private var speed = 7.0, last: Date?
        func step(_ now: Date, works: Bool, to part: Double, still: Bool) {
            let dt = min(now.timeIntervalSince(last ?? now), 0.05); last = now
            guard !still, dt > 0 else { return }
            speed += ((works ? 260 : 7) - speed) * min(1, dt * 2.2)
            angle = (angle + speed * dt).truncatingRemainder(dividingBy: 360)
            shown = part == 0 ? 0 : min(part, shown + dt * 0.75)
        }
    }

    private func install() {
        guard phase != .works else { return }
        guard !MoveIn.isOpenElsewhere else { phase = .failed(L("Medium ist noch offen. Beende es, dann geht es hier weiter.")); return }
        part = 0; phase = .works
        Task {
            let app = Bundle.main.bundleURL, target = MoveIn.target, version = mine
            do {
                try await Task.detached { try MoveIn.install(app, to: target, version: version) { p in Task { @MainActor in part = max(part, p) } } }.value
                while !still, spin.shown < 0.999 { try? await Task.sleep(for: .milliseconds(30)); part = 1 }
                phase = .done
                try? await Task.sleep(for: .seconds(1.2))
                MoveIn.go()
            } catch {
                phase = .failed(L("macOS hat es nicht zugelassen. Zieh Medium stattdessen im Finder auf „Programme“."))
            }
        }
    }
}

/// Medium's own disc, which turns slowly. The window server turns it, so it costs Medium nothing.
struct TurningDisc: View {
    var size: CGFloat
    @Environment(\.lessMotion) private var still
    var body: some View { Turning(moving: !still).frame(width: size * Self.room, height: size * Self.room).frame(width: size, height: size) }

    /// The picture has room around the disc: 660 of its 1024 units are the disc.
    fileprivate static let room: CGFloat = 1024 / 660
    @ViewBuilder static func picture(_ size: CGFloat) -> some View {
        if let i = image { Image(nsImage: i).resizable().interpolation(.high).frame(width: size * room, height: size * room) }
    }
    fileprivate static let image = Bundle.main.url(forResource: "disc", withExtension: "png").flatMap(NSImage.init(contentsOf:))

    private struct Turning: NSViewRepresentable {
        var moving: Bool
        func makeNSView(context: Context) -> Plate { Plate() }
        func updateNSView(_ v: Plate, context: Context) { v.turn(moving) }
        final class Plate: NSView {
            private let disc = CALayer()
            override init(frame: NSRect) {
                super.init(frame: frame)
                wantsLayer = true; layer?.addSublayer(disc)
                disc.contents = TurningDisc.image; disc.contentsGravity = .resizeAspect; disc.minificationFilter = .trilinear
            }
            required init?(coder: NSCoder) { nil }
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
            override func layout() {
                super.layout()
                CATransaction.begin(); CATransaction.setDisableActions(true)
                disc.bounds = bounds; disc.position = CGPoint(x: bounds.midX, y: bounds.midY)
                CATransaction.commit()
            }
            func turn(_ on: Bool) {
                guard on != (disc.animation(forKey: "turn") != nil) else { return }
                guard on else { disc.removeAnimation(forKey: "turn"); return }
                let a = CABasicAnimation(keyPath: "transform.rotation.z")
                a.fromValue = 0; a.toValue = -2 * CGFloat.pi; a.duration = 360 / 7; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
                disc.add(a, forKey: "turn")
            }
        }
    }
}
