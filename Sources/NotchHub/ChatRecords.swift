import AppKit
import NotchCore

/// Finds and reads the records Claude Code keeps of its chats. Only the end of each, and only when it changed.
actor ChatRecords {
    private var known: [String: (file: URL, changed: Date, chat: ClaudeChat)] = [:]
    private let home = URL(fileURLWithPath: NSHomeDirectory())

    func chats(_ ids: [String]) -> [String: ClaudeChat] {
        var found: [String: ClaudeChat] = [:]
        for id in ids {
            guard let file = known[id]?.file ?? find(id), let changed = Self.changed(file) else { known[id] = nil; continue }
            if known[id]?.changed != changed {
                var chat = Self.end(of: file).map(ClaudeChat.init(record:)) ?? ClaudeChat()
                // A long answer can push the rest out of the part that is read.
                if let old = known[id]?.chat {
                    chat.title = chat.title ?? old.title; chat.project = chat.project ?? old.project
                    chat.ask = chat.ask ?? old.ask; chat.step = chat.step ?? old.step; chat.reply = chat.reply ?? old.reply
                }
                known[id] = (file, changed, chat)
            }
            found[id] = known[id]?.chat
        }
        return found
    }

    private func find(_ id: String) -> URL? {
        let folders = (try? FileManager.default.contentsOfDirectory(at: home.appending(path: ".claude/projects"), includingPropertiesForKeys: nil)) ?? []
        return folders.map { $0.appending(path: "\(id).jsonl") }.compactMap { file in Self.changed(file).map { (file, $0) } }.max { $0.1 < $1.1 }?.0
    }

    private static func changed(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    private static func end(of file: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        try? handle.seek(toOffset: size > 600_000 ? size - 600_000 : 0)
        return try? handle.readToEnd()
    }

    /// The link that opens this very chat in the Claude app, which has its own name for it.
    func link(to id: String) -> URL? {
        let folder = home.appending(path: "Library/Application Support/Claude/claude-code-sessions")
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in files where file.lastPathComponent.hasPrefix("local_") && file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file), data.range(of: Data(id.utf8)) != nil,
                  let entry = try? JSONSerialization.jsonObject(with: data) as? [String: Any], entry["cliSessionId"] as? String == id else { continue }
            return URL(string: "claude://code/continue?session=\(file.deletingPathExtension().lastPathComponent)")
        }
        return nil
    }
}
