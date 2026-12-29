import AppKit
import NotchCore

/// Brightness of the built-in screen. DisplayServices is not a public interface: without it the keys stay with macOS.
@MainActor
enum Brightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let read = dlsym(library, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: Get.self) }
    private static let write = dlsym(library, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Set.self) }

    private static var screen: CGDirectDisplayID? {
        var screens = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetOnlineDisplayList(16, &screens, &count)
        return screens.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var level: Double? {
        var level: Float = 0
        guard let screen, let read, read(screen, &level) == 0 else { return nil }
        return Double(level)
    }

    static func change(to level: Double) -> Bool {
        guard let screen, let write else { return false }
        return write(screen, Float(level)) == 0
    }
}

/// Takes the volume and brightness keys, so that macOS does not show its own display for them. Needs Accessibility.
/// Whatever cannot be handled here is left to macOS.
@MainActor
final class MediaKeys {
    private let volume: Volume
    private let show: @MainActor (Notice) -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var isWanted = false
    private var taken: Set<Int> = []

    init(volume: Volume, show: @escaping @MainActor (Notice) -> Void) { self.volume = volume; self.show = show }

    static var isAllowed: Bool { AXIsProcessTrusted() }

    func turn(on: Bool, asking: Bool) {
        isWanted = on
        guard on else { return stop() }
        if asking && !Self.isAllowed { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        start()
    }

    private func start() {
        guard isWanted, tap == nil else { return }
        guard Self.isAllowed else { // look again until the user has allowed it
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.start() }
            return
        }
        let me = Unmanaged.passUnretained(self).toOpaque() // lives as long as the app
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << 14, callback: { _, type, event, me in
            let keys = Unmanaged<MediaKeys>.fromOpaque(me!).takeUnretainedValue()
            let isTaken = MainActor.assumeIsolated { keys.take(type, event) }
            return isTaken ? nil : Unmanaged.passUnretained(event)
        }, userInfo: me)
        guard let tap else { return NSLog("Cannot take the volume and brightness keys") }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
    }

    private func take(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == 14, let key = NSEvent(cgEvent: event), key.subtype.rawValue == 8, let (name, isDown) = MediaKey.read(key.data1) else { return false }
        let code = (key.data1 >> 16) & 0xFFFF
        // A release goes the same way as its press.
        guard isDown else { return taken.remove(code) != nil }
        let held = key.modifierFlags.intersection([.shift, .option, .command, .control])
        guard held.isEmpty || held == [.shift, .option] else { return false } // Option alone opens System Settings
        guard act(name, fine: !held.isEmpty) else { return false }
        taken.insert(code)
        return true
    }

    private func act(_ key: MediaKey, fine: Bool) -> Bool {
        switch key {
        case .brightnessUp, .brightnessDown:
            guard let now = Brightness.level else { return false }
            let next = MediaKey.step(now, up: key == .brightnessUp, fine: fine)
            guard Brightness.change(to: next) else { return false }
            show(Notice(symbol: "sun.max.fill", level: next))
        case .mute:
            guard let now = volume.now, volume.change(to: now.level, isMuted: !now.isMuted) else { return false }
            show(.volume(now.level, isMuted: !now.isMuted))
        case .volumeUp, .volumeDown:
            guard let now = volume.now else { return false }
            let next = MediaKey.step(now.level, up: key == .volumeUp, fine: fine)
            guard volume.change(to: next, isMuted: next == 0) else { return false }
            show(.volume(next, isMuted: next == 0))
        }
        return true
    }
}

extension Notice {
    static func volume(_ level: Double, isMuted: Bool) -> Notice {
        Notice(symbol: isMuted || level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", level: isMuted ? 0 : level)
    }
}
