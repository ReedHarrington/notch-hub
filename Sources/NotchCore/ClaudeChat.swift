import Foundation

/// What a chat is about, read from the end of the record Claude Code keeps of it. The format is not documented, so every part can be missing.
public struct ClaudeChat: Equatable, Sendable {
    public var title: String?, project: String?
    /// The user's last message, the last step and the last thing Claude said, each as one short line.
    public var ask: String?, step: String?, reply: String?

    public init(title: String? = nil, project: String? = nil, ask: String? = nil, step: String? = nil, reply: String? = nil) {
        self.title = title; self.project = project; self.ask = ask; self.step = step; self.reply = reply
    }

    public init(record: Data) {
        for line in record.split(separator: UInt8(ascii: "\n")) where line.count < 300_000 {
            // Most lines are long and of no use here, so look at the beginning before reading one.
            let start = String(decoding: line.prefix(400), as: UTF8.self)
            let isShort = ["custom-title", "last-prompt", "call-started", "relocated"].contains { start.hasPrefix("{\"type\":\"\($0)\"") }
            guard isShort || start.contains("\"assistant\""), let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            switch entry["type"] as? String {
            case "custom-title": title = Self.line(entry["customTitle"]) ?? title
            case "last-prompt": ask = Self.line(entry["lastPrompt"]) ?? ask
            case "relocated": project = (entry["relocatedCwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? project
            case "call-started": step = ClaudeActivity.describe(tool: entry["name"] as? String ?? "", input: entry["input"] as? [String: Any] ?? [:])
            case "assistant" where entry["isSidechain"] as? Bool != true:
                let parts = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
                reply = parts.compactMap { $0["type"] as? String == "text" ? Self.line($0["text"]) : nil }.last ?? reply
            default: break
            }
        }
    }

    /// The first line with words in it, without Markdown signs.
    static func line(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let clean = text.split(whereSeparator: \.isNewline).lazy
            .map { $0.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "#>- ")) }
            .first { !$0.isEmpty && !$0.hasPrefix("<") }
        return clean.map(ClaudeAsk.plain).map { $0.count > 160 ? $0.prefix(159) + "…" : $0 }
    }
}
