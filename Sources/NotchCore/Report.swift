import Foundation

/// The Health numbers of one day.
public struct DayHealth: Codable, Equatable, Sendable {
    public var steps: Double?, move: Double?, exercise: Double?, stand: Double?, heart: Double?
    public init(steps: Double? = nil, move: Double? = nil, exercise: Double? = nil, stand: Double? = nil, heart: Double? = nil) { self.steps = steps; self.move = move; self.exercise = exercise; self.stand = stand; self.heart = heart }

    /// Adds what is known now. A day only grows, so a smaller number is one of which a part was left out.
    public mutating func merge(_ new: DayHealth) {
        func more(_ old: Double?, _ new: Double?) -> Double? { [old, new].compactMap(\.self).max() }
        steps = more(steps, new.steps); move = more(move, new.move); exercise = more(exercise, new.exercise); stand = more(stand, new.stand)
        heart = new.heart ?? heart
    }
}

/// The days of a report, and what they come to.
public enum Report {
    /// The last `count` days, today last. `back` goes that many whole reports into the past.
    public static func days(_ count: Int, back: Int = 0, until now: Date = .now, calendar: Calendar = .current) -> [Date] {
        (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0 - back * count, to: calendar.startOfDay(for: now)) }
    }

    /// Over the days that have a number, so days that were not filled in do not count as nothing.
    public static func average(_ values: [Double?]) -> Double? {
        let found = values.compactMap(\.self)
        return found.isEmpty ? nil : found.reduce(0, +) / Double(found.count)
    }
}
