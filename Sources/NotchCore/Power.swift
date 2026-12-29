import Foundation

/// What a battery says about itself, on this Mac or an iPhone: the registry entry of its power source.
public struct Power: Equatable, Sendable {
    /// Watts the device uses, watts going into its battery, and watts the charger can give.
    public var use: Double?, charge: Double?, charger: Int?
    public var cycles: Int?
    /// How much of its first capacity is left, in percent.
    public var health: Int?
    /// What is in it now, in mAh.
    public var charged: Int?
    /// Minutes until full, while charging.
    public var minutes: Int?
    public init() {}

    public init?(_ entry: [String: Any]) {
        func number(_ values: Any?, _ name: String) -> Int? { ((values as? [String: Any])?[name] as? NSNumber).map { Int(truncatingIfNeeded: $0.int64Value) } }
        let battery = entry["BatteryData"], flow = entry["PowerTelemetryData"]
        guard let volts = number(entry, "Voltage"), volts > 0 else { return nil }
        // Millivolts times milliamperes. Below zero it flows out.
        let intoBattery = number(entry, "Amperage").map { Double($0) * Double(volts) / 1_000_000 }
        if let load = number(flow, "SystemLoad"), load > 0 { use = Double(load) / 1000 } else if let intoBattery, intoBattery < 0 { use = -intoBattery }
        let isCharging = entry["IsCharging"] as? Bool == true
        if isCharging, let intoBattery, intoBattery > 0 { charge = intoBattery }
        charger = entry["ExternalConnected"] as? Bool == true ? number(entry["AdapterDetails"], "Watts").flatMap { $0 > 0 ? $0 : nil } : nil
        cycles = number(entry, "CycleCount")
        charged = number(battery, "AppleRawCurrentCapacity") ?? number(entry, "AppleRawCurrentCapacity")
        if let now = number(battery, "NominalChargeCapacity") ?? number(entry, "NominalChargeCapacity"), let first = number(battery, "DesignCapacity") ?? number(entry, "DesignCapacity"), now > 0, first > 0 {
            health = min(100, Int((Double(now) / Double(first) * 100).rounded()))
        }
        // 65535 means it does not know yet.
        minutes = isCharging ? number(entry, "TimeRemaining").flatMap { (1..<6000).contains($0) ? $0 : nil } : nil
    }

    /// Such as "2 h 24 min".
    public static func time(_ minutes: Int) -> String {
        [minutes >= 60 ? "\(minutes / 60) h" : nil, minutes % 60 > 0 || minutes < 60 ? "\(minutes % 60) min" : nil].compactMap(\.self).joined(separator: " ")
    }

    /// Such as "26 W", or "1.2 W" when it is little.
    public static func watts(_ watts: Double) -> String { watts < 9.95 ? String(format: "%.1f W", watts) : "\(Int(watts.rounded())) W" }
}
