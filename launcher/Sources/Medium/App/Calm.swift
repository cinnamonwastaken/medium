import AppKit

/// Holds back what the first page does not need: network lists, Steam, pages built ahead. All of it at once made the start jerk.
@MainActor enum Calm {
    private static var opened: Date?
    /// The opening is over and the page may be used.
    static func isOpen() { if opened == nil { opened = .now } }

    /// Goes on `seconds` after the opening; with `idle` also not before nobody has touched the Mac for that long (at most a minute).
    /// false: the caller was cancelled.
    static func after(_ seconds: Double, idle: Double = 0) async -> Bool {
        let begun = Date.now
        do {
            while opened == nil, begun.timeIntervalSinceNow > -10 { try await Task.sleep(for: .milliseconds(100)) }
            let left = seconds + (opened ?? .now).timeIntervalSinceNow
            if left > 0 { try await Task.sleep(for: .seconds(left)) }
            while idle > 0, untouched < idle, begun.timeIntervalSinceNow > -60 { try await Task.sleep(for: .milliseconds(400)) }
        } catch { return false }
        return true
    }

    /// Seconds since the last key, click, movement or scroll.
    static var untouched: Double {
        [CGEventType.keyDown, .leftMouseDown, .mouseMoved, .scrollWheel].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }
}
