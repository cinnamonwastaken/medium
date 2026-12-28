import Foundation
import IOKit.ps
import UserNotifications

/// A quiet note while a game runs: after the time the user chose, and once before the battery runs low.
@MainActor final class PlayReminder {
    private var task: Task<Void, Never>?

    /// Called whenever a game starts or ends.
    func update(playing: Bool) {
        guard playing else { task?.cancel(); task = nil; return }
        guard task == nil, Preferences.remindsMinutes > 0 || Preferences.warnsBattery || Preferences.warnsPad else { return }
        task = Task {
            // Time the Mac slept is no time at play.
            let clock = SuspendingClock(), start = clock.now
            var told = 0, warned = false, pads: Set<ObjectIdentifier> = []
            while !Task.isCancelled {
                // Once a minute, and macOS may shift it to a moment when it is awake anyway.
                do { try await clock.sleep(for: .seconds(60), tolerance: .seconds(20)) } catch { return }
                let minutes = Int(start.duration(to: clock.now).components.seconds / 60)
                if let hours = Self.due(minutes: minutes, every: Preferences.remindsMinutes, told: told) {
                    told = hours
                    await Self.tell("playtime", L("Du spielst seit \(playtimeText(hours * Preferences.remindsMinutes))"), L("Vielleicht ist es Zeit für eine kleine Pause."))
                }
                if Preferences.warnsBattery, !warned, let left = Self.battery(), left <= 15 {
                    warned = true
                    await Self.tell("battery", L("Noch \(left) % Akku"), L("Speichere bald oder schließ deinen Mac ans Netzteil an."))
                }
                if Preferences.warnsPad {
                    ControllerMonitor.shared.refresh()
                    for p in ControllerMonitor.shared.pads {
                        guard let b = p.battery else { continue }
                        // Once for each controller, until it has power again.
                        if p.charging || b > 0.3 { pads.remove(p.id) } else if b <= 0.15, pads.insert(p.id).inserted {
                            await Self.tell("controller", L("Controller fast leer"), L("Noch \(Int((b * 100).rounded())) %. Lade ihn bald auf."))
                        }
                    }
                }
            }
        }
    }

    /// How many times the chosen span has passed, when that is news.
    nonisolated static func due(minutes: Int, every: Int, told: Int) -> Int? {
        guard every > 0 else { return nil }
        let n = minutes / every
        return n > told ? n : nil
    }

    /// Per cent left while on battery; nil on power or without a battery.
    static func battery() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let full = d[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return now * 100 / full
        }
        return nil
    }

    private static func tell(_ id: String, _ title: String, _ text: String) async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let c = UNMutableNotificationContent()
        c.title = title; c.body = text
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }
}

extension Preferences {
    static var remindsMinutes: Int { UserDefaults.standard.integer(forKey: Key.remindMinutes) }
    static var warnsBattery: Bool { UserDefaults.standard.bool(forKey: Key.warnBattery) }
    static var warnsPad: Bool { UserDefaults.standard.bool(forKey: Key.warnPad) }
}

extension Preferences.Key {
    static let remindMinutes = "remindMinutes"
    static let warnBattery = "warnBattery"
    static let warnPad = "warnPad"
}
