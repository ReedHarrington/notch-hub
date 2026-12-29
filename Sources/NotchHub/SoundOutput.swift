import CoreAudio
import Foundation
import NotchCore

/// Where the sound of this Mac comes out: its speakers, AirPods or something else.
@MainActor
@Observable
final class SoundOutput {
    var now: PlayingOn?

    func watch() {
        var place = Self.place(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &place, .main) { [weak self] _, _ in MainActor.assumeIsolated { self?.read() } }
        read()
    }

    private func read() {
        guard let device = Self.value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown)), device != kAudioObjectUnknown else { now = nil; return }
        var place = Self.place(kAudioObjectPropertyName), name: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &place, 0, nil, &size, &name) == noErr, let name = name?.takeRetainedValue() as String?, !name.isEmpty else { now = nil; return }
        let kind = Self.value(device, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0
        now = .output(name, isBuiltIn: kind == kAudioDeviceTransportTypeBuiltIn, isWireless: [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(kind),
                      isScreen: [kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort].contains(kind))
    }

    private static func place(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func value<Value: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ start: Value) -> Value? {
        var place = place(selector), value = start, size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &place, 0, nil, &size, &value) == noErr ? value : nil
    }
}
