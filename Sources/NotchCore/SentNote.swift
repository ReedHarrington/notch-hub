import Foundation

/// A note in the notes project. It waits in `inbox` until Claude sorts it, and is then kept in `archive`.
public struct SentNote: Identifiable, Equatable, Sendable {
    public let id: String, date: Date, text: String, picture: URL?, isSorted: Bool

    /// Nil for files that are not named after the time they were sent.
    public init?(file: URL, contents: String, isSorted: Bool) {
        let name = file.deletingPathExtension().lastPathComponent
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyy-MM-dd-HHmmss"
        guard file.pathExtension == "md", let date = time.date(from: String(name.prefix(17))) else { return nil }
        var lines = contents.components(separatedBy: "\n"), picture: URL?
        if lines.first?.hasPrefix("# Note from ") == true { lines.removeFirst() }
        lines.removeAll { line in
            guard line.hasPrefix("![Drawing]("), line.hasSuffix(")") else { return false }
            // Only a picture beside the note, never a path to somewhere else.
            let target = line.dropFirst(11).dropLast()
            if !target.contains("/") { picture = file.deletingLastPathComponent().appending(path: String(target)) }
            return true
        }
        id = name
        self.date = date
        self.picture = picture
        self.isSorted = isSorted
        text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// One line of a list Claude keeps, such as `todo.md`.
public struct ListLine: Equatable, Sendable {
    public enum Kind: Sendable { case heading, open, done, plain }
    public let kind: Kind, text: String

    public init(_ kind: Kind, _ text: String) { self.kind = kind; self.text = text }

    /// The same line, ticked or not. Other lines stay as they are.
    public var toggled: ListLine { ListLine(kind == .open ? .done : kind == .done ? .open : kind, text) }

    /// The list with this line ticked, or no longer ticked.
    public func toggled(in contents: String) -> String {
        var lines = contents.components(separatedBy: "\n")
        guard toggled != self, let index = lines.firstIndex(where: { Self.all(in: $0) == [self] }), let box = lines[index].range(of: #"\[[ xX]\]"#, options: .regularExpression) else { return contents }
        lines[index].replaceSubrange(box, with: kind == .open ? "[x]" : "[ ]")
        return lines.joined(separator: "\n")
    }

    /// The day a reminder is for, its time if it has one, and its words. Written as "2026-12-31: Text" or "2026-12-31 15:00: Text".
    public var due: (date: Date, hasTime: Bool, text: String)? {
        guard let match = text.wholeMatch(of: #/(\d{4}-\d{2}-\d{2})(?:[ T](\d{1,2}:\d{2}))?:?\s+(.+)/#) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd H:mm"
        guard let date = format.date(from: "\(match.1) \(match.2 ?? "0:00")") else { return nil }
        return (date, match.2 != nil, String(match.3))
    }

    /// The open reminders for today and those that are late, the oldest first.
    public static func due(in contents: String, at now: Date) -> [ListLine] {
        all(in: contents).filter { $0.kind == .open }.compactMap { line in line.due.map { (line, $0.date) } }
            .filter { $0.1 < now || Calendar.current.isDate($0.1, inSameDayAs: now) }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// The list without this line.
    public func removed(from contents: String) -> String {
        var lines = contents.components(separatedBy: "\n")
        if let index = lines.firstIndex(where: { Self.all(in: $0) == [self] }) { lines.remove(at: index) }
        return lines.joined(separator: "\n")
    }

    /// The list without the lines that came from this note only. A line that also links to another note stays.
    public static func removing(note id: String, from contents: String) -> String {
        contents.components(separatedBy: "\n").filter { line in
            let links = line.matches(of: #/\]\((?:archive|inbox)/([^)]*)\.md\)/#).map { String($0.1) }
            return links.isEmpty || !links.allSatisfy { $0 == id }
        }.joined(separator: "\n")
    }

    /// Leaves out the title, and the link to the original note at the end of a line.
    public static func all(in contents: String) -> [ListLine] {
        contents.components(separatedBy: "\n").compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            for (mark, kind) in [("## ", Kind.heading), ("### ", .heading), ("- [ ] ", .open), ("- [x] ", .done), ("- [X] ", .done), ("- ", .plain)] where line.hasPrefix(mark) {
                let text = line.dropFirst(mark.count).replacing(#/\s*\(\[[^\]]*\]\([^)]*\)\)\s*$/#, with: "")
                return text.isEmpty ? nil : ListLine(kind, String(text))
            }
            return nil
        }
    }
}
