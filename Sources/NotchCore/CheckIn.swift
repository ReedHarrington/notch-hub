import Foundation

/// The mood, water and journal of a day, and what is still missing.
public enum CheckIn {
    public enum Step: Equatable, Sendable {
        case mood, water, journal
        public var emoji: String { switch self { case .mood: "👋"; case .water: "💧"; case .journal: "📖" } }
        /// Short enough to stand beside the notch.
        public var question: String { switch self { case .mood: "How are you?"; case .water: "Sip of water?"; case .journal: "How was today?" } }
    }

    public static func missing(_ day: DayLog, glasses: Int) -> [Step] {
        var steps: [Step] = []
        if day.mood == nil { steps.append(.mood) }
        if day.water < glasses { steps.append(.water) }
        if day.journal?.contains(where: { !$0.isWhitespace }) != true { steps.append(.journal) }
        return steps
    }

    /// What to ask about now. Not before six, since a late night still feels like the day before, and how the day was only from five in the afternoon.
    public static func next(_ day: DayLog, glasses: Int, hour: Int, after last: Step?) -> Step? {
        guard hour >= 6 else { return nil }
        let steps = missing(day, glasses: glasses).filter { $0 != .journal || hour >= 17 }
        // Something else than the last time, if there is.
        return steps.first { $0 != last } ?? steps.first
    }
}

/// Counts the minutes somebody is at the Mac, to ask now and then. Looked at once a minute.
public struct NudgeClock: Sendable {
    private var minutes = 0, hasAsked = false
    public init() {}

    /// The first time after five minutes, then after each `every` minutes at the Mac.
    public mutating func isTime(idle: TimeInterval, every: Int) -> Bool {
        guard idle < 60 else { return false }
        minutes += 1
        guard minutes >= (hasAsked ? every : min(5, every)) else { return false }
        minutes = 0
        hasAsked = true
        return true
    }
}
