import Foundation

/// What was said in a recorded conversation, from the microphone (mine) and from the Mac's own sound (the others in a call).
public struct Transcript: Sendable, Equatable {
    public struct Phrase: Sendable, Equatable {
        public var start: Double, end: Double, text: String, isMine: Bool
        public init(start: Double, end: Double, text: String, isMine: Bool) { self.start = start; self.end = end; self.text = text; self.isMine = isMine }
    }

    public private(set) var phrases: [Phrase] = []
    public init() {}

    /// Phrases can arrive out of order, since the two sides are listened to apart from each other.
    public mutating func add(_ phrase: Phrase) {
        let text = phrase.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var phrase = phrase
        phrase.text = text
        phrases.insert(phrase, at: phrases.lastIndex { $0.start <= phrase.start }.map { $0 + 1 } ?? 0)
    }

    /// Joined into paragraphs. Without headphones the microphone hears the others too, and those doubles are left out.
    public var paragraphs: [Phrase] {
        let others = phrases.filter { !$0.isMine }
        var result: [Phrase] = []
        for phrase in phrases where !Self.isEcho(phrase, of: others) {
            if let last = result.last, last.isMine == phrase.isMine, phrase.start - last.end < 20, last.text.count < 600 {
                result[result.count - 1].text += " " + phrase.text
                result[result.count - 1].end = max(last.end, phrase.end)
            } else { result.append(phrase) }
        }
        return result
    }

    /// Names the speakers only when both sides were heard. In one room there is a single microphone, which cannot tell people apart.
    public var text: String {
        let paragraphs = paragraphs, hasBoth = Set(paragraphs.map(\.isMine)).count == 2
        return paragraphs.map { "[\(clock($0.start))] " + (hasBoth ? ($0.isMine ? "Me: " : "Others: ") : "") + $0.text }.joined(separator: "\n\n")
    }

    private static func isEcho(_ phrase: Phrase, of others: [Phrase]) -> Bool {
        guard phrase.isMine else { return false }
        let mine = words(phrase.text)
        guard mine.count >= 4 else { return false }
        let near = Set(others.filter { $0.start < phrase.end + 3 && $0.end > phrase.start - 3 }.flatMap { words($0.text) })
        return Double(mine.count { near.contains($0) }) >= Double(mine.count) * 0.75
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }
}
