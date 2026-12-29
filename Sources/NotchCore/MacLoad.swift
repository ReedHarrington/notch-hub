import Foundation

/// Disk space as Finder writes it.
public func diskSize(_ bytes: Double) -> String {
    bytes >= 999_500_000_000 ? String(format: "%.1f TB", bytes / 1_000_000_000_000) : "\(Int((bytes / 1_000_000_000).rounded())) GB"
}

/// The work of the processor since the Mac started, in ticks.
public struct Ticks: Equatable, Sendable {
    public var busy: UInt64, idle: UInt64
    public init(busy: UInt64, idle: UInt64) { self.busy = busy; self.idle = idle }

    /// How busy it was since then, from 0 to 1.
    public func load(since before: Ticks) -> Double? {
        guard busy >= before.busy, idle >= before.idle else { return nil }
        let work = Double(busy - before.busy), all = work + Double(idle - before.idle)
        return all > 0 ? work / all : nil
    }
}
