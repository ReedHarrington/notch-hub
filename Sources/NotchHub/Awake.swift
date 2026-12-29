import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac from falling asleep on its own. The screen may still turn off, and closing the lid still sleeps.
@MainActor
final class Awake {
    private var id: IOPMAssertionID?

    func turn(on: Bool) {
        if on, id == nil {
            var new = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Claude is working or a meeting is recorded" as CFString, &new) == kIOReturnSuccess { id = new }
        } else if !on, let old = id {
            IOPMAssertionRelease(old)
            id = nil
        }
    }
}
