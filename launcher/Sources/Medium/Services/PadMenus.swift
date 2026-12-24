import AppKit
import GameController
import SwiftUI
import UniformTypeIdentifiers

/// macOS's own menus and questions under a controller.
@MainActor
final class PadMenus {
    static let shared = PadMenus()
    /// Menus open right now, one inside the other.
    private var open = 0
    var isOpen: Bool { open > 0 }
    /// The button of the question in front that changes nothing.
    private weak var cancel: NSButton?

    func start() {
        let c = NotificationCenter.default
        c.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in MainActor.assumeIsolated { PadMenus.shared.open += 1 } }
        c.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { _ in MainActor.assumeIsolated { PadMenus.shared.open = max(0, PadMenus.shared.open - 1) } }
    }

    func press(_ p: PadInput.Press) {
        switch p {
        case .up: key(ArrowKeys.up)
        case .down: key(ArrowKeys.down)
        case .left: key(ArrowKeys.left)
        case .right: key(ArrowKeys.right)
        case .confirm: key(36)
        case .back: key(53)
        default: break
        }
    }

    /// An open menu reads the program's queue of events itself.
    func key(_ code: UInt16) {
        guard let e = KeyInput.event(.keyDown, code, window: PadInput.front?.windowNumber ?? 0) else { return }
        NSApp.postEvent(e, atStart: false)
    }

    /// A question of macOS's ("Remove?"): the arrows make another button the main one, which shows in colour.
    /// false: this window is none.
    func question(_ w: NSWindow, _ press: PadInput.Press) -> Bool {
        guard w.sheetParent != nil, PageKeys.existing(w)?.cursor.hasStops != true, let content = w.contentView else { return false }
        let all = Self.buttons(content).sorted {
            let a = $0.convert($0.bounds, to: nil), b = $1.convert($1.bounds, to: nil)
            return abs(a.midY - b.midY) > 8 ? a.midY > b.midY : a.midX < b.midX
        }
        guard !all.isEmpty, !(w is NSSavePanel) else { return false }
        let now = all.firstIndex { $0.keyEquivalent == "\r" }
        // Known before the arrows change it.
        if let c = all.first(where: { $0.keyEquivalent == "\u{1b}" }) { cancel = c }
        let no = all.first { $0 === cancel }
        switch press {
        case .confirm: (now.map { all[$0] } ?? no)?.performClick(nil)
        case .back: (no ?? (all.count == 1 ? all[0] : nil))?.performClick(nil)
        case .left, .up, .right, .down:
            let step = press == .left || press == .up ? -1 : 1
            let to = min(max((now ?? (step > 0 ? -1 : all.count)) + step, 0), all.count - 1)
            guard to != now else { return true }
            Haptics.tick()
            if let now { all[now].keyEquivalent = all[now] === no ? "\u{1b}" : "" }
            all[to].keyEquivalent = "\r"
        default: return false
        }
        return true
    }

    private static func buttons(_ v: NSView) -> [NSButton] {
        if v.isHidden { return [] }
        if let b = v as? NSButton { return b.isEnabled && b.isBordered && !b.title.isEmpty ? [b] : [] }
        return v.subviews.flatMap(buttons)
    }
}

extension View {
    /// A dropdown of macOS's: the keys and a controller reach it, and open it like a click.
    func menuStop() -> some View { keyStop(corner: 9, look: .soft) }

    /// With the keys or a controller something is chosen as soon as this shows; anew for each `step`.
    func startsWithKeys(_ step: some Hashable) -> some View { background { KeyStart(step: AnyHashable(step)).accessibilityHidden(true) } }

    /// The Mac's file window, or with a controller in hand Medium's own list.
    func picksFile(isPresented: Binding<Bool>, kinds: [String], folders: Bool = false, title: String, pick: @escaping (URL) -> Void) -> some View {
        modifier(FilePick(isPresented: isPresented, kinds: kinds, folders: folders, title: title, pick: pick))
    }
}

private struct KeyStart: NSViewRepresentable {
    var step: AnyHashable
    final class Holder: NSView {
        var step: AnyHashable?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Holder { Holder() }
    func updateNSView(_ v: Holder, context: Context) {
        guard v.step != step else { return }
        v.step = step
        guard KeyInput.shared.leads else { return }
        let presses = KeyInput.shared.presses
        Task { [weak v] in
            // The page first slides in, and a list may still be loading.
            for wait in [380, 250, 400, 700] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard let w = v?.window, KeyInput.shared.leads, KeyInput.shared.presses == presses, w.attachedSheet == nil else { return }
                if PageKeys.of(w).cursor.isOn || PageKeys.of(w).startAtFirst() { return }
            }
        }
    }
}

extension PageKeys {
    /// Chooses the first control of a sheet's content, or of what lies below when the content has none.
    func startAtFirst() -> Bool {
        guard let content = shownWindow?.contentView else { return false }
        let size = content.bounds
        let all = cursor.places(in: nil, content).filter { size.intersects($0.place) && $0.place.height > 0 }.sorted { abs($0.place.midY - $1.place.midY) > 12 ? $0.place.midY < $1.place.midY : $0.place.minX < $1.place.minX }
        guard !all.isEmpty else { return false }
        // Nothing but buttons beside each other: the main one, not "Cancel".
        let row = all.filter { abs($0.place.midY - all[0].place.midY) < 14 }
        guard let first = all.first(where: { $0.stop.isSet }) ?? row.first(where: { $0.stop.look == .grow && $0.stop.set == nil }) ?? all.first else { return false }
        cursor.go(to: first.stop)
        return true
    }
}

// MARK: - Files

private struct FilePick: ViewModifier {
    @Binding var isPresented: Bool
    var kinds: [String]
    var folders: Bool
    var title: String
    var pick: (URL) -> Void
    private var byPad: Bool { Couch.shared.on && !ControllerMonitor.shared.pads.isEmpty }

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: Binding(get: { isPresented && !byPad }, set: { if !$0 { isPresented = false } }),
                          allowedContentTypes: kinds.compactMap { UTType(filenameExtension: $0) } + (folders ? [.folder] : [])) { r in
                if case .success(let u) = r { pick(u) }
            }
            .sheet(isPresented: Binding(get: { isPresented && byPad }, set: { if !$0 { isPresented = false } })) {
                FileSheet(title: title, kinds: Set(kinds), folders: folders, pick: pick)
            }
    }
}

/// Folders and the files that fit, one under the other.
private struct FileSheet: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var kinds: Set<String>
    var folders: Bool
    var pick: (URL) -> Void
    @State private var place = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads", directoryHint: .isDirectory)
    @State private var rows: [Row] = []
    @State private var loaded = false

    private struct Row: Identifiable, Sendable { var url: URL; var isFolder: Bool; var id: URL { url } }

    var body: some View {
        SheetFrame(title, subtitle: FileManager.default.displayName(atPath: place.path), width: 620, height: 600) {
            VStack(alignment: .leading, spacing: 2) {
                if place.pathComponents.count > 1 { line(L("Übergeordneter Ordner"), "chevron.left") { place.deleteLastPathComponent() } }
                ForEach(rows) { r in
                    line(r.url.lastPathComponent, r.isFolder ? "folder" : "doc.text") { if r.isFolder { place = r.url } else { take(r.url) } }
                }
                if loaded, rows.isEmpty { Text("Hier liegt nichts Passendes.").foregroundStyle(QuietStyle()).padding(.top, 14) }
            }
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(SoftButtonStyle())
            if folders { Button("Diesen Ordner nehmen") { take(place) }.buttonStyle(PrimaryCapsuleButtonStyle()) }
        }
        .startsWithKeys("\(place.path) \(loaded)")
        .task(id: place) {
            loaded = false
            let (at, kinds) = (place, kinds)
            let found = await Task.detached {
                let all = (try? FileManager.default.contentsOfDirectory(at: at, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: .skipsHiddenFiles)) ?? []
                return all.compactMap { u -> Row? in
                    let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                    let isFolder = v?.isDirectory == true && v?.isPackage != true
                    return isFolder || kinds.contains(u.pathExtension.lowercased()) ? Row(url: u, isFolder: isFolder) : nil
                }
                .sorted { $0.isFolder != $1.isFolder ? $0.isFolder : $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }
            }.value
            guard !Task.isCancelled else { return }
            rows = found
            loaded = true
        }
    }

    private func take(_ u: URL) { dismiss(); pick(u) }

    private func line(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); action() } label: {
            HStack(spacing: 14) { Icon(symbol).font(.system(size: 17)).frame(width: 24); Text(name).font(.ui(16)).lineLimit(1).truncationMode(.middle); Spacer(minLength: 0) }
                .padding(.horizontal, 12).frame(height: 40).contentShape(Rectangle()).keyStop(corner: 12)
        }
        .buttonStyle(.plain).padding(.horizontal, -12)
    }
}

// MARK: - Which button was pressed

extension PadButton {
    /// The button an event of the controller belongs to, while it is down.
    @MainActor static func pressed(_ g: GCExtendedGamepad) -> PadButton? {
        let all: [(GCControllerButtonInput?, PadButton)] = [
            (g.buttonA, .a), (g.buttonB, .b), (g.buttonX, .x), (g.buttonY, .y), (g.leftShoulder, .lb), (g.rightShoulder, .rb), (g.leftTrigger, .lt), (g.rightTrigger, .rt),
            (g.leftThumbstickButton, .ls), (g.rightThumbstickButton, .rs), (g.dpad.up, .up), (g.dpad.down, .down), (g.dpad.left, .left), (g.dpad.right, .right),
            (g.buttonMenu, .start), (g.buttonOptions, .back)]
        return all.first { $0.0?.isPressed == true }?.1
    }
}
