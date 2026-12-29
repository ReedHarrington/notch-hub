import Foundation
import NotchCore

/// Puts a note in the inbox of the notes project, where Claude finds it, and saves it to GitHub.
struct Outbox: Sendable {
    enum Problem: Error { case noProject, notWritten }
    var project = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Documents/GitHub/notes")
    var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    static let lists = ["todo.md", "reminders.md", "ideas.md"]
    /// Git handles one change at a time.
    private static let turn = NSLock()

    /// The note is safe once this returns. The picture goes first, so a note never points at a missing one.
    func write(text: String, picture: Data?, at date: Date = .now) throws {
        let inbox = project.appending(path: "inbox"), files = FileManager.default
        guard files.fileExists(atPath: inbox.path) else { throw Problem.noProject }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HHmmss"
        let base = stamp.string(from: date)
        var name = base, count = 1
        while files.fileExists(atPath: inbox.appending(path: "\(name).md").path) { count += 1; name = "\(base)-\(count)" }
        stamp.dateFormat = "EEEE yyyy-MM-dd HH:mm"
        var parts = ["# Note from \(stamp.string(from: date))"]
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty { parts.append(words) }
        do {
            if let picture {
                try picture.write(to: inbox.appending(path: "\(name).png"), options: .atomic)
                parts.append("![Drawing](\(name).png)")
            }
            try Data((parts.joined(separator: "\n\n") + "\n").utf8).write(to: inbox.appending(path: "\(name).md"), options: .atomic)
        } catch { NSLog("Cannot write the note: \(error)"); throw Problem.notWritten }
    }

    /// Saves everything in the inbox, so a note that could not go out earlier goes with the next one.
    func push() -> Bool { push("inbox", "Add a note from Notch Hub") }
    /// Saves the whole project after a change to notes or lists.
    func pushChange() -> Bool { push(".", "Change notes from Notch Hub") }

    private func push(_ part: String, _ message: String) -> Bool {
        Self.turn.withLock {
            guard git("add", "--all", "--", part) else { return false }
            if !git("diff", "--cached", "--quiet", "--", part), !git("commit", "--quiet", "-m", message, "--", part) { return false }
            return git("push", "--quiet")
        }
    }

    /// Writes new words into a note. One that was sorted goes back to the inbox, so Claude brings the lists up to date.
    func change(_ note: SentNote, to text: String) throws {
        let files = FileManager.default, inbox = project.appending(path: "inbox"), archive = project.appending(path: "archive")
        let name = "\(note.id).md"
        for name in [note.picture?.lastPathComponent, name].compactMap({ $0 }) where files.fileExists(atPath: archive.appending(path: name).path) {
            try files.moveItem(at: archive.appending(path: name), to: inbox.appending(path: name))
        }
        let file = inbox.appending(path: name)
        let title = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").first { $0.hasPrefix("# Note from ") }
        let parts = [title, text.trimmingCharacters(in: .whitespacesAndNewlines), note.picture.map { "![Drawing](\($0.lastPathComponent))" }]
        try Data((parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n").utf8).write(to: file, options: .atomic)
    }

    /// Puts the note and its picture in the Trash, and takes its points off the lists.
    func delete(_ note: SentNote) throws {
        // Claude may have moved it to the archive since the history was read.
        for folder in ["inbox", "archive"] {
            for name in ["\(note.id).md", note.picture?.lastPathComponent].compactMap({ $0 }) {
                let file = project.appending(path: "\(folder)/\(name)")
                if FileManager.default.fileExists(atPath: file.path) { try trash(file) }
            }
        }
        // What Claude wrote about a meeting goes with its transcript.
        let summary = project.appending(path: "meetings/\(note.id).md")
        if FileManager.default.fileExists(atPath: summary.path) { try trash(summary) }
        for list in Self.lists { try change(list) { ListLine.removing(note: note.id, from: $0) } }
    }

    func delete(_ line: ListLine, from list: String) throws { try change(list) { line.removed(from: $0) } }

    func toggle(_ line: ListLine, in list: String) throws { try change(list) { line.toggled(in: $0) } }

    /// Two quick clicks must not write over each other.
    private static let writing = NSLock()
    private func change(_ list: String, _ edit: (String) -> String) throws {
        Self.writing.lock()
        defer { Self.writing.unlock() }
        let file = project.appending(path: list)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let old = try String(contentsOf: file, encoding: .utf8), new = edit(old)
        if new != old { try Data(new.utf8).write(to: file, options: .atomic) }
    }

    private func git(_ words: String...) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        // Gives up on a dead connection, and never waits for a password.
        process.arguments = ["-C", project.path, "-c", "http.lowSpeedLimit=100", "-c", "http.lowSpeedTime=20"] + words
        process.environment = ProcessInfo.processInfo.environment.merging(["GIT_TERMINAL_PROMPT": "0"]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
