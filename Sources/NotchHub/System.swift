import CoreAudio
import AudioToolbox
import Foundation
import IOKit.ps
import NotchCore

/// Battery level and charger, as macOS reports them.
@MainActor
@Observable
final class Battery {
    var percent: Int?
    var isPluggedIn = false
    var isCharging = false
    /// Minutes until empty or full. Nil while macOS is still working it out.
    var minutes: Int?
    var power: Power?
    /// The same number as in System Settings, which is a little kinder than the battery's own.
    var health: Int?
    @ObservationIgnored private var askedHealth = false
    @ObservationIgnored private var onPlug: (@MainActor (Battery) -> Void)?

    /// Calls `onPlug` when the charger is connected or removed.
    func watch(_ onPlug: @escaping @MainActor (Battery) -> Void) {
        read()
        self.onPlug = onPlug
        let me = Unmanaged.passUnretained(self).toOpaque() // lives as long as the app
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let battery = Unmanaged<Battery>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { battery.changed() }
        }, me)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    private func changed() {
        let before = isPluggedIn
        read()
        if before != isPluggedIn { onPlug?(self) }
    }

    /// How long it lasts, or when it is full.
    var words: String {
        if isPluggedIn {
            if percent == 100 { return "Full" }
            return !isCharging ? "Plugged in, not charging" : minutes.map { "Full in \(Power.time($0))" } ?? "Charging, working out the time…"
        }
        return minutes.map { "\(Power.time($0)) left" } ?? "Working out the time left…"
    }

    /// Everything the Battery page shows.
    func refresh() {
        guard onPlug != nil else { return } // not in the preview pictures
        read()
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if entry != 0 {
            var values: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &values, nil, 0) == KERN_SUCCESS { power = (values?.takeRetainedValue() as? [String: Any]).flatMap { Power($0) } }
            IOObjectRelease(entry)
        }
        guard !askedHealth else { return }
        askedHealth = true
        Task { health = await Self.askHealth() }
    }

    private nonisolated static func askHealth() async -> Int? {
        await Task.detached {
            let tool = Process(), pipe = Pipe()
            tool.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            tool.arguments = ["SPPowerDataType", "-json"]
            tool.standardOutput = pipe; tool.standardError = FileHandle.nullDevice
            guard (try? tool.run()) != nil else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            tool.waitUntilExit()
            let parts = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["SPPowerDataType"] as? [[String: Any]]
            let words = parts?.compactMap { ($0["sppower_battery_health_info"] as? [String: Any])?["sppower_battery_health_maximum_capacity"] as? String }.first
            return words.flatMap { Int($0.filter(\.isNumber)) }
        }.value
    }

    private func read() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            percent = values[kIOPSCurrentCapacityKey] as? Int
            isPluggedIn = values[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            isCharging = values[kIOPSIsChargingKey] as? Bool == true
            minutes = (values[isPluggedIn ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
        }
    }
}

/// Reports volume changes of the current output device.
@MainActor
final class Volume {
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var watched: Set<AudioObjectID> = []
    private var last: (Float, Bool)?
    private let onChange: @MainActor (Double, Bool) -> Void

    init(_ onChange: @escaping @MainActor (Double, Bool) -> Void) {
        self.onChange = onChange
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        follow()
    }

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value: BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ start: Value) -> Value? {
        var address = address, value = start, size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func follow() {
        device = Self.read(AudioObjectID(kAudioObjectSystemObject), Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal),
                           AudioObjectID(kAudioObjectUnknown)) ?? AudioObjectID(kAudioObjectUnknown)
        last = level()
        let device = device
        guard device != kAudioObjectUnknown, watched.insert(device).inserted else { return }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var address = Self.address(selector)
            AudioObjectAddPropertyListenerBlock(device, &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { if self?.device == device { self?.changed() } }
            }
        }
    }

    private func level() -> (Float, Bool)? {
        guard let volume = Self.read(device, Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), Float(0)) else { return nil }
        return (volume, Self.read(device, Self.address(kAudioDevicePropertyMute), UInt32(0)) == 1)
    }

    var now: (level: Double, isMuted: Bool)? { level().map { (Double($0.0), $0.1) } }

    /// False when the device has no volume of its own, as with many screens.
    func change(to level: Double, isMuted: Bool) -> Bool {
        func write<Value: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ value: Value) -> Bool {
            var address = Self.address(selector), value = value, canWrite = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(device, &address, &canWrite) == noErr, canWrite.boolValue else { return false }
            return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
        }
        let isSet = write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float(level))
        let isMuteSet = write(kAudioDevicePropertyMute, UInt32(isMuted ? 1 : 0))
        return isSet && (isMuteSet || !isMuted || level == 0)
    }

    private func changed() {
        guard let now = level() else { return }
        if let last, last == now { return }
        last = now
        onChange(Double(now.0), now.1)
    }
}
