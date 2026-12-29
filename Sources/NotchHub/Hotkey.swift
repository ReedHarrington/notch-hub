import Carbon.HIToolbox
import Foundation

/// Control-Option-N in any app. This way of asking for one key needs no permission, and sees no other keys.
@MainActor
final class Hotkey {
    private let action: @MainActor () -> Void
    private var key: EventHotKeyRef?

    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            let hotkey = Unmanaged<Hotkey>.fromOpaque(me!).takeUnretainedValue()
            MainActor.assumeIsolated { hotkey.action() }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), nil) // lives as long as the app
    }

    func turn(on: Bool) {
        if on, key == nil {
            let result = RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4E48_5542, id: 1), GetApplicationEventTarget(), 0, &key)
            if result != noErr { NSLog("Another app uses Control-Option-N: \(result)") }
        } else if !on, let old = key {
            UnregisterEventHotKey(old)
            key = nil
        }
    }
}
