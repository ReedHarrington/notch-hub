import Foundation

/// The volume and brightness keys, as macOS sends them.
public enum MediaKey: Equatable {
    case volumeUp, volumeDown, mute, brightnessUp, brightnessDown

    /// Reads the number of a "system defined" event of subtype 8.
    public static func read(_ data: Int) -> (key: MediaKey, isDown: Bool)? {
        let keys: [Int: MediaKey] = [0: .volumeUp, 1: .volumeDown, 7: .mute, 2: .brightnessUp, 3: .brightnessDown]
        guard let key = keys[(data >> 16) & 0xFFFF] else { return nil }
        return (key, (data >> 8) & 0xFF == 0x0A)
    }

    /// The next of 16 steps, or of 64 fine ones, from 0 to 1.
    public static func step(_ level: Double, up: Bool, fine: Bool) -> Double {
        let steps = fine ? 64.0 : 16.0
        // Rounded first, because a level read back is never exactly on a step.
        let now = (level * steps * 1000).rounded() / 1000
        return min(1, max(0, (up ? now.rounded(.down) + 1 : now.rounded(.up) - 1) / steps))
    }
}
