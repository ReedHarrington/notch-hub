import Foundation
import IOKit
import NotchCore

/// How hard this Mac works. Read only while its page is open.
@MainActor
@Observable
final class MacStats {
    var processor: Double?
    var graphics: Double?
    var memory: (used: Double, all: Double)?
    var disk: (free: Double, all: Double)?
    @ObservationIgnored private var before: Ticks?
    @ObservationIgnored private var diskAt = Date.distantPast

    /// What it did while nobody looked does not count.
    func begin() { before = nil; processor = nil }

    func refresh() {
        if let now = Self.ticks() {
            if let before, let load = now.load(since: before) { processor = load }
            before = now
        }
        graphics = Self.graphicsLoad()
        memory = Self.memoryInUse()
        // macOS works out what it could clear away for this, so not every time.
        guard Date.now.timeIntervalSince(diskAt) > 30 else { return }
        diskAt = .now
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage, let all = values?.volumeTotalCapacity { disk = (Double(free), Double(all)) }
    }

    private static func ticks() -> Ticks? {
        var info = host_cpu_load_info(), count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let isRead = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) } } == KERN_SUCCESS
        let ticks = info.cpu_ticks
        return isRead ? Ticks(busy: UInt64(ticks.0) + UInt64(ticks.1) + UInt64(ticks.3), idle: UInt64(ticks.2)) : nil
    }

    /// Counted as Activity Monitor does: apps, the system, and what is squeezed together.
    private static func memoryInUse() -> (used: Double, all: Double)? {
        var info = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard withUnsafeMutablePointer(to: &info, { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) } }) == KERN_SUCCESS else { return nil }
        let pages = Double(info.internal_page_count) - Double(info.purgeable_count) + Double(info.wire_count) + Double(info.compressor_page_count)
        return (pages * Double(getpagesize()), Double(ProcessInfo.processInfo.physicalMemory))
    }

    private static func graphicsLoad() -> Double? {
        var list: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &list) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(list) }
        while case let entry = IOIteratorNext(list), entry != 0 {
            defer { IOObjectRelease(entry) }
            let values = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
            if let load = values?["Device Utilization %"] as? Int { return Double(load) / 100 }
        }
        return nil
    }
}
