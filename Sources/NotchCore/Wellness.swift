import Foundation

/// What the user noted for one day.
public struct DayLog: Codable, Equatable, Sendable {
    /// From 0, a hard day, to 4, a great one.
    public var mood: Int?
    public var water = 0
    /// From when standing up was counted by hand. Kept, so that saving does not lose it.
    public private(set) var stands: Int?
    /// The page of this day, see `Journal`.
    public var journal: String?
    /// What is written but not logged yet.
    public var draft: String?
    /// From the iPhone.
    public var health: DayHealth?
    public init(mood: Int? = nil, water: Int = 0, stands: Int? = nil) { self.mood = mood; self.water = water; self.stands = stands }

    /// The day a name in the saved file stands for.
    public static func date(_ key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) : nil
    }

    /// The name of a day in the saved file, always in the same form.
    public static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year!, day.month!, day.day!)
    }
}

/// One kind of number from Apple Health, as the iPhone sends it: a day and a value for each row.
public struct HealthPart: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case steps, move, exercise, heart, stand, battery }
    /// `now` is like "2026-12-26 22:50", `days` has a day like "2026-12-26" on each line, and `values` a value on each line.
    public var kind: Kind, now: String, days: String, values: String
    public init(kind: Kind, now: String, days: String, values: String) { self.kind = kind; self.now = now; self.days = days; self.values = values }
}

/// Today's numbers from Apple Health. They come from the iPhone, since macOS has no Health data.
public struct HealthReading: Codable, Equatable, Sendable {
    public private(set) var day = "", time = ""
    public private(set) var move: Double?, exercise: Double?, stand: Double?, steps: Double?, heart: Double?
    /// How full the iPhone was, and when it said so. Apart from the rest, since it also comes when the iPhone keeps Health to itself.
    public private(set) var phone: Int?, phoneAt: String?
    public init() {}

    public var phoneDate: Date? { phoneAt.flatMap(Self.date) }

    private static func date(_ stamp: String) -> Date? {
        let parts = stamp.split(separator: " "), clock = parts.last?.split(separator: ":").compactMap { Int($0) } ?? []
        guard parts.count == 2, clock.count == 2, let start = DayLog.date(String(parts[0])) else { return nil }
        return Calendar.current.date(bySettingHour: clock[0], minute: clock[1], second: 0, of: start)
    }

    /// When the last part came, for showing it the way this Mac writes times.
    public var date: Date? { Self.date("\(day) \(time)") }

    /// The parts come one by one, and a missing one never holds up the others. False when it makes no sense.
    public mutating func take(_ part: HealthPart) -> Bool {
        let now = part.now.split(separator: " ").map(String.init)
        guard now.count == 2, DayLog.date(now[0]) != nil else { return false }
        func lines(_ text: String) -> [String] { text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        let days = lines(part.days), values = lines(part.values)
        guard days.count == values.count, days.allSatisfy({ DayLog.date($0) != nil }) else { return false }
        if part.kind == .battery {
            guard let level = values.first.flatMap(Self.number), (0...100).contains(level) else { return false }
            // Some versions of Shortcuts say 0.85 for 85%.
            phone = Int((level <= 1 && values[0].contains(where: { ".,".contains($0) }) ? level * 100 : level).rounded())
            phoneAt = part.now
            return true
        }
        if now[0] != day {
            let (level, at) = (phone, phoneAt)
            self = HealthReading()
            day = now[0]; phone = level; phoneAt = at
        }
        time = now[1]
        let today = zip(days, values).filter { $0.0 == day }.map(\.1)
        func sum() -> Double? { let found = today.compactMap(Self.number); return found.isEmpty ? nil : found.reduce(0, +) }
        switch part.kind {
        case .steps: steps = sum()
        case .move: move = sum()
        case .exercise: exercise = sum()
        case .heart: heart = today.first.flatMap(Self.number)
        // An hour each, "Stood" or "Idle".
        case .battery: break
        case .stand: stand = today.isEmpty ? nil : Double(today.count { $0.lowercased() == "stood" || $0 == "0" })
        }
        return true
    }

    /// The numbers of each day in a part. The iPhone sends the last weeks each time.
    public static func days(in part: HealthPart) -> [String: DayHealth] {
        var days: [String: DayHealth] = [:]
        for day in Set(part.days.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }) where DayLog.date(day) != nil {
            // As if the part came on that day.
            var reading = HealthReading()
            guard reading.take(HealthPart(kind: part.kind, now: "\(day) 00:00", days: part.days, values: part.values)) else { return [:] }
            let health = DayHealth(steps: reading.steps, move: reading.move, exercise: reading.exercise, stand: reading.stand, heart: reading.heart)
            if health != DayHealth() { days[day] = health }
        }
        return days
    }

    /// Reads "8,123", "312.4 kcal" and "312,4". Three digits after a single mark mean thousands.
    static func number(_ text: String) -> Double? {
        let plain = text.prefix { $0.isNumber || ".,' \u{a0}\u{202f}".contains($0) }.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard plain.contains(where: \.isNumber) else { return nil }
        guard let mark = plain.lastIndex(where: { !$0.isNumber }) else { return Double(plain) }
        let after = plain[plain.index(after: mark)...], digits = plain.filter(\.isNumber)
        let isThousands = after.count == 3 && (plain[mark] == "," || plain.filter { $0 == "." }.count > 1)
        if isThousands { return Double(digits) }
        return Double(plain[..<mark].filter(\.isNumber) + "." + after)
    }
}

/// Knows when it is time to get up. A few minutes away from the keyboard count as a break.
public struct StandClock: Sendable {
    private var lastBreak: Date, lastLook: Date
    public init(now: Date) { lastBreak = now; lastLook = now }

    /// Called about once a minute. True after an hour without a break, and then every half hour.
    public mutating func isTime(at now: Date, idle: TimeInterval) -> Bool {
        defer { lastLook = now }
        // A long gap means the Mac was asleep.
        if idle >= 300 || now.timeIntervalSince(lastLook) >= 300 { lastBreak = now; return false }
        guard now.timeIntervalSince(lastBreak) >= 3600 else { return false }
        lastBreak += 1800
        return true
    }
}
