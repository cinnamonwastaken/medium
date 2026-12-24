import AppKit
import CoreAudio

/// Couch mode on a television: the sound goes where the picture is, and back afterwards.
@MainActor enum CouchSound {
    private static var before: AudioDeviceID?
    private static var chosen: AudioDeviceID?

    /// The television among the screens: the one that also plays sound.
    static func television() -> (screen: NSScreen, device: AudioDeviceID)? {
        for d in devices() where [kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort].contains(transport(d)) {
            if let name = name(d), let s = NSScreen.screens.first(where: { $0.localizedName == name }) { return (s, d) }
        }
        return nil
    }

    /// Headphones and other speakers stay chosen: only the Mac's own give way.
    static func toTelevision(_ d: AudioDeviceID) {
        guard before == nil, let now = output, now != d, transport(now) == kAudioDeviceTransportTypeBuiltIn else { return }
        before = now; chosen = d
        output = d
    }

    /// Only if nobody chose something else meanwhile.
    static func restore() {
        if let before, output == chosen { output = before }
        before = nil; chosen = nil
    }

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static var output: AudioDeviceID? {
        get {
            var a = address(kAudioHardwarePropertyDefaultOutputDevice), id = AudioDeviceID(0), n = UInt32(MemoryLayout<AudioDeviceID>.size)
            return AudioObjectGetPropertyData(system, &a, 0, nil, &n, &id) == noErr && id != 0 ? id : nil
        }
        set {
            guard var id = newValue else { return }
            var a = address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectSetPropertyData(system, &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id)
        }
    }

    private static func devices() -> [AudioDeviceID] {
        var a = address(kAudioHardwarePropertyDevices), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(n) / MemoryLayout<AudioDeviceID>.size)
        return AudioObjectGetPropertyData(system, &a, 0, nil, &n, &ids) == noErr ? ids : []
    }

    private static func transport(_ d: AudioDeviceID) -> UInt32 {
        var a = address(kAudioDevicePropertyTransportType), t: UInt32 = 0, n = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(d, &a, 0, nil, &n, &t) == noErr ? t : 0
    }

    private static func name(_ d: AudioDeviceID) -> String? {
        var a = address(kAudioObjectPropertyName), s: Unmanaged<CFString>?, n = UInt32(MemoryLayout<CFString>.size)
        guard AudioObjectGetPropertyData(d, &a, 0, nil, &n, &s) == noErr else { return nil }
        return s?.takeRetainedValue() as String?
    }
}
