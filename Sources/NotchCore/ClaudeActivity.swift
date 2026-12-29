import Foundation

/// A few words about the step Claude is taking, such as "Editing App.swift".
public enum ClaudeActivity {
    public static func describe(tool: String, input: [String: Any]) -> String {
        func file(_ key: String = "file_path") -> String? { (input[key] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } }
        let text: String
        switch tool {
        // Claude's own short description, never the command itself.
        case "Bash": text = (input["description"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Running a command"
        case "Edit", "Write", "NotebookEdit": text = "Editing " + (file() ?? file("notebook_path") ?? "a file")
        case "Read": text = "Reading " + (file() ?? "a file")
        case "Grep", "Glob": text = "Searching the files"
        case "WebFetch", "WebSearch": text = "Looking on the web"
        case "Agent", "Task": text = "Working with a helper"
        case "Skill": text = "Using a skill"
        case _ where tool.hasPrefix("mcp__"): text = "Using a connected tool"
        default: text = "Working"
        }
        let line = ClaudeAsk.plain(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        return line.count > 80 ? line.prefix(79) + "…" : line
    }
}
