import Foundation

/// Asks Claude one question through the `claude` command, with the user's own sign-in there. It gets no tools, files or settings, and
/// nothing is kept.
@MainActor
@Observable
final class Asker {
    enum State: Equatable { case idle, asking, answered(String), notInstalled, notSignedIn, failed(String) }
    private(set) var state = State.idle
    var question = ""
    /// The question the shown answer belongs to.
    private(set) var asked = ""
    @ObservationIgnored private var process: Process?

    private static var command: URL? {
        [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"].first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    func ask() {
        let words = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, state != .asking else { return }
        guard let command = Self.command else { state = .notInstalled; return }
        let process = Process()
        process.executableURL = command
        process.arguments = ["-p", "--safe-mode", "--tools", "", "--strict-mcp-config", "--no-session-persistence", "--model", "sonnet",
                             "--system-prompt", "Answer in a small panel on a Mac: short, plain text without Markdown, at most about 80 words unless asked for more. You have no tools and no web access; say so when a question needs them."]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        var surroundings = ProcessInfo.processInfo.environment
        surroundings["PATH"] = "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin"
        process.environment = surroundings
        asked = words
        state = .asking
        self.process = process
        Task {
            let (code, output) = await Self.run(process, words)
            guard self.process === process else { return } // closed or asked again meanwhile
            self.process = nil
            if code == 0, !output.isEmpty { state = .answered(output); if question.trimmingCharacters(in: .whitespacesAndNewlines) == words { question = "" } }
            else if output.localizedCaseInsensitiveContains("log in") || output.contains("/login") || output.localizedCaseInsensitiveContains("logged in") { state = .notSignedIn }
            else { state = .failed(String(output.prefix(200))) }
        }
    }

    func close() {
        process?.terminate()
        process = nil
        state = .idle
    }

    /// The question goes in through the input, so it does not show in the list of running programs.
    private nonisolated static func run(_ process: Process, _ question: String) async -> (Int32, String) {
        await Task.detached {
            let input = Pipe(), output = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = output
            do { try process.run() } catch { return (-1, error.localizedDescription) }
            // Two minutes are plenty for a short answer.
            let limit = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 120, execute: limit)
            try? input.fileHandleForWriting.write(contentsOf: Data(question.utf8))
            try? input.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            limit.cancel()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }.value
    }
}
