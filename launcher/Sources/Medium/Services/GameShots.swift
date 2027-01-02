import AppKit
import SwiftUI

/// Pictures of a running game. Medium's display driver saves the game's own next frame (rosetta/winemac, patch 0009), so
/// nothing else on the screen is in it and macOS has no permission to ask for.
enum GameShots {
    static let folder = URL.picturesDirectory.appending(path: "Medium")

    /// Folder names may hold no slash or colon; what is left of a name of only such signs is a plain word.
    static func folderName(_ game: String) -> String {
        let s = String(game.map { "/:\\\0\n\r".contains($0) ? " " : $0 }).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "."))).prefix(80)
        return s.isEmpty ? "Spiel" : String(s)
    }

    /// nil: no frame came, because the game draws in another way or stands still.
    static func take(_ exes: Set<String>, in bottle: Bottle, name: String, now: Date = .now, patience: Int = 40) async -> URL? {
        let fm = FileManager.default, dir = bottle.prefixURL.appending(path: "drive_c/medium/shot")
        let key = "shot-\(Int(now.timeIntervalSince1970 * 1000))", made = dir.appending(path: "\(key).png"), asks = exes.map { dir.appending(path: "\($0).want") }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for a in asks { try? Data(key.utf8).write(to: a, options: .atomic) }
        defer { asks.forEach { try? fm.removeItem(at: $0) } }
        for _ in 0..<patience {
            try? await Task.sleep(for: .milliseconds(100))
            guard fm.fileExists(atPath: made.path) else { continue }
            let to = folder.appending(path: folderName(name)), day = now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: .western()))
            try? fm.createDirectory(at: to, withIntermediateDirectories: true)
            var file = to.appending(path: "\(day).png"), n = 2
            while fm.fileExists(atPath: file.path) { file = to.appending(path: "\(day) \(n).png"); n += 1 }
            return (try? fm.moveItem(at: made, to: file)) == nil ? nil : file
        }
        return nil
    }
}

extension RosettaRuntime {
    /// Whether the driver in use can take a picture of the game.
    nonisolated static let hasShots = (patchedDriver.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) })?.range(of: Data("/medium/shot/".utf8)) != nil
}

/// A word over the game for a moment, with the picture it is about. Takes no clicks and no keys.
@MainActor enum GameToast {
    private static var panel: NSPanel?
    private static var gone: Task<Void, Never>?

    static func show(_ text: String, picture: URL? = nil) {
        gone?.cancel(); panel?.orderOut(nil)
        let image = picture.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }.flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 360] as CFDictionary)
        }
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false; p.ignoresMouseEvents = true
        p.level = .screenSaver; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.backgroundColor = .clear; p.isOpaque = false; p.hasShadow = true
        let host = NSHostingView(rootView: ToastView(text: text, image: image).font(.ui(.body)))
        p.contentView = host
        let size = host.fittingSize, screen = (NSScreen.main ?? NSScreen.screens[0]).frame
        p.setFrame(NSRect(x: screen.maxX - size.width - 28, y: screen.minY + 28, width: size.width, height: size.height), display: true)
        panel = p
        p.alphaValue = 0; p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = Accessible.lessMotion ? 0 : 0.2; p.animator().alphaValue = 1 }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text])
        gone = Task {
            do { try await Task.sleep(for: .seconds(2.6)) } catch { return }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.25; p.animator().alphaValue = 0 } completionHandler: { MainActor.assumeIsolated { p.orderOut(nil) } }
        }
    }
}

private struct ToastView: View {
    var text: String
    var image: CGImage?
    var body: some View {
        HStack(spacing: 14) {
            if let image { Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 112, maxHeight: 70).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)) }
            Text(text).font(.ui(14, .semibold)).foregroundStyle(.white).frame(maxWidth: 230, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(image == nil ? 16 : 10).padding(.trailing, image == nil ? 0 : 8)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
