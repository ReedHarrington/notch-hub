import CoreAudio
import Foundation
import NotchCore

/// Looks at how full the headphones are when they connect, and at everything connected when it is asked for.
@MainActor
@Observable
final class DeviceWatch {
    var all: [Device] = []
    var now: Device? { all.first(where: \.isSound) }
    @ObservationIgnored private var sounds: Set<AudioObjectID> = []
    @ObservationIgnored private var onConnect: (Device) -> Void = { _ in }
    @ObservationIgnored private var isWatching = false
    @ObservationIgnored private var readAt = Date.distantPast
    @ObservationIgnored private var reading: Task<Void, Never>?

    func watch(_ onConnect: @escaping (Device) -> Void) {
        self.onConnect = onConnect
        isWatching = true
        var place = Self.place(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &place, .main) { [weak self] _, _ in MainActor.assumeIsolated { self?.changed() } }
        sounds = Self.wireless()
        if !sounds.isEmpty { read(isNew: false) }
    }

    /// Without `all` only while headphones are connected, and at most every two minutes.
    func refresh(all: Bool = false) { if all || !sounds.isEmpty, Date.now.timeIntervalSince(readAt) > (all ? 15 : 120) { read(isNew: false) } }

    private func changed() {
        let before = sounds
        sounds = Self.wireless()
        if sounds.isEmpty { reading?.cancel(); all.removeAll(where: \.isSound) } else if !sounds.subtracting(before).isEmpty { read(isNew: true) }
    }

    private func read(isNew: Bool) {
        guard isWatching else { return } // not in the preview pictures
        reading?.cancel()
        readAt = .now
        reading = Task {
            // The levels come a little after the sound does.
            for wait in isNew ? [1.5, 3, 5] : [0] {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled { return }
                let found = await Self.look()
                if Task.isCancelled { return }
                if let found { all = found }
                if let now { if isNew { onConnect(now) }; return }
            }
        }
    }

    /// Apple's own tool, since there is no public way for an app to ask.
    private nonisolated static func look() async -> [Device]? {
        await Task.detached {
            let tool = Process(), pipe = Pipe()
            tool.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            tool.arguments = ["SPBluetoothDataType", "-json", "-timeout", "10"]
            tool.standardOutput = pipe; tool.standardError = FileHandle.nullDevice
            guard (try? tool.run()) != nil else { NSLog("Cannot look at the devices"); return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            tool.waitUntilExit()
            let found = Device.connected(in: data)
            if found == nil { NSLog("Cannot read the devices: \(data.count) bytes, ended with \(tool.terminationStatus)") }
            return found
        }.value
    }

    private static func place(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// The Bluetooth sound devices.
    private static func wireless() -> Set<AudioObjectID> {
        var place = place(kAudioHardwarePropertyDevices), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &place, 0, nil, &size) == noErr else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &place, 0, nil, &size, &all) == noErr else { return [] }
        return Set(all.filter { device in
            var place = Self.place(kAudioDevicePropertyTransportType), kind: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(device, &place, 0, nil, &size, &kind) == noErr && [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(kind)
        })
    }
}
