import Foundation

/// A page of the journal: entries one below the other, each under the time it was logged. It is plain text, so it can be read and changed anywhere.
public enum Journal {
    public struct Entry: Equatable, Sendable {
        public var time: String?, text: String
        public init(time: String?, text: String) { self.time = time; self.text = text }
    }
    private static let mark = "• "

    /// The page with one more entry at its end.
    public static func page(_ page: String?, adding text: String, at time: String) -> String {
        let before = (page ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (before.isEmpty ? "" : before + "\n\n") + mark + time + "\n" + text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Words before the first time have none, such as those from before entries were logged.
    public static func entries(_ page: String) -> [Entry] {
        var found: [Entry] = [], time: String?, lines: [String] = []
        func close() {
            let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty || time != nil { found.append(Entry(time: time, text: text)) }
            lines = []
        }
        for line in page.components(separatedBy: "\n") {
            if let new = stamp(line) { close(); time = new } else { lines.append(line) }
        }
        close()
        return found
    }

    /// The page without this entry. Nil when nothing is left, and unchanged when another entry is in that place by now.
    public static func page(_ page: String, removing entry: Entry, at index: Int) -> String? {
        var all = entries(page)
        guard all.indices.contains(index), all[index] == entry else { return page }
        all.remove(at: index)
        return all.isEmpty ? nil : all.map { [$0.time.map { mark + $0 }, $0.text].compactMap(\.self).joined(separator: "\n") }.joined(separator: "\n\n")
    }

    /// The whole journal as plain text, the oldest day first. Nil when nothing was ever written.
    public static func export(_ days: [String: DayLog], moods: [String], day name: (Date) -> String) -> String? {
        let pages = days.sorted { $0.key < $1.key }.compactMap { key, log -> String? in
            var parts = entries(log.journal ?? "").map { [$0.time, $0.text].compactMap(\.self).joined(separator: "\n") }
            let draft = (log.draft ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty { parts.append("Not logged yet\n" + draft) }
            guard !parts.isEmpty else { return nil }
            let mood = log.mood.flatMap { moods.indices.contains($0) ? "Mood: \(moods[$0])" : nil }
            let water = log.water > 0 ? "Water: \(log.water) \(log.water == 1 ? "glass" : "glasses")" : nil
            let title = DayLog.date(key).map(name) ?? key, facts = [mood, water].compactMap(\.self).joined(separator: ", ")
            return ([title + (facts.isEmpty ? "" : "\n" + facts)] + parts).joined(separator: "\n\n")
        }
        return pages.isEmpty ? nil : pages.joined(separator: "\n\n\n----------\n\n\n") + "\n"
    }

    /// A list the user writes with the same dots is not a time.
    private static func stamp(_ line: String) -> String? {
        guard line.hasPrefix(mark) else { return nil }
        let time = line.dropFirst(mark.count).trimmingCharacters(in: .whitespaces)
        return time.first?.isNumber == true && time.count <= 14 && time.contains(where: { $0 == ":" || $0 == "." }) && time.count(where: \.isNumber) >= 3 && time.count(where: \.isNumber) <= 4 ? time : nil
    }
}

extension DayLog {
    /// Everything counted per day, as a table that Numbers and Excel open. The oldest day first.
    public static func table(_ days: [String: DayLog], moods: [String]) -> String {
        func number(_ value: Double?) -> String { value.map { $0.rounded() == $0 ? String(Int($0)) : String($0) } ?? "" }
        let rows = days.sorted { $0.key < $1.key }.map { key, log in
            let health = log.health
            return [key, log.mood.flatMap { moods.indices.contains($0) ? moods[$0] : nil } ?? "", String(log.water), number(health?.steps), number(health?.move), number(health?.exercise), number(health?.stand), number(health?.heart)].joined(separator: ",")
        }
        return (["Day,Mood,Water (glasses),Steps,Move (kcal),Exercise (min),Stand (h),Heart rate"] + rows).joined(separator: "\n") + "\n"
    }
}
