import AppKit
import Foundation
import IOKit.ps

/// Power and display facts that decide whether a game starts in energy-saving mode.
struct PowerState: Hashable {
    var onBattery: Bool
    var lowPowerMode: Bool
    var displayMaxFPS: Int
    /// Settings → Games → "save energy on battery" (on by default).
    var savingAllowed = true

    var saveEnergy: Bool { savingAllowed && (onBattery || lowPowerMode) }

    /// 60 fps, or half the panel rate on ProMotion displays (120 → 60), never above the panel.
    var batteryFPSLimit: Int { min(60, displayMaxFPS >= 100 ? displayMaxFPS / 2 : displayMaxFPS) }

    @MainActor private static var cached: (at: ContinuousClock.Instant, state: PowerState)?
    /// For views, which ask again and again: at most five seconds old.
    @MainActor static var recent: PowerState {
        if let c = cached, c.at.duration(to: .now) < .seconds(5) { return c.state }
        let s = current
        cached = (.now, s)
        return s
    }

    @MainActor static var current: PowerState {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let type = info.flatMap { IOPSGetProvidingPowerSourceType($0)?.takeUnretainedValue() as String? }
        return PowerState(onBattery: type == kIOPSBatteryPowerValue,
                          lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                          displayMaxFPS: NSScreen.main?.maximumFramesPerSecond ?? 60,
                          savingAllowed: Preferences.saveEnergyOnBattery)
    }
}
