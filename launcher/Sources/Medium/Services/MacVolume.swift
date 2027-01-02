import AudioToolbox
import CoreAudio

/// The Mac's own volume. Some outputs, most televisions among them, have none that can be set.
enum MacVolume {
    private static var output: AudioDeviceID? {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }
    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }
    private static let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    /// 0...1; nil where it cannot be changed.
    static var level: Double? {
        guard let id = output else { return nil }
        var a = address(volume), can = DarwinBoolean(false)
        guard AudioObjectHasProperty(id, &a), AudioObjectIsPropertySettable(id, &a, &can) == noErr, can.boolValue else { return nil }
        var m = address(kAudioDevicePropertyMute), off = UInt32(0), four = UInt32(4)
        if AudioObjectHasProperty(id, &m), AudioObjectGetPropertyData(id, &m, 0, nil, &four, &off) == noErr, off == 1 { return 0 }
        var v = Float32(0), size = UInt32(4)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? Double(v) : nil
    }

    static func set(_ v: Double) {
        guard let id = output else { return }
        var a = address(volume), n = Float32(min(max(v, 0), 1)), m = address(kAudioDevicePropertyMute), off = UInt32(0), can = DarwinBoolean(false)
        if n > 0, AudioObjectHasProperty(id, &m), AudioObjectIsPropertySettable(id, &m, &can) == noErr, can.boolValue { AudioObjectSetPropertyData(id, &m, 0, nil, 4, &off) }
        AudioObjectSetPropertyData(id, &a, 0, nil, 4, &n)
    }
}
