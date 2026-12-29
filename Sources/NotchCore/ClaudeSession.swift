import Foundation

/// What one Claude Code session is doing. Holds no prompts, commands or file contents, only a few words about the current step.
public struct ClaudeSession: Codable, Equatable, Identifiable {
    public enum State: String, Codable { case working, waiting, done, failed }

    public var id: String
    public var project: String
    public var state: State
    /// When the current state began.
    public var since: Date
    /// The Claude Code process, to notice when it is gone, and the app it runs in, to bring it forward.
    public var process: Int32?
    public var app: String?
    /// The current step in a few words, and when Claude Code was last heard of.
    public var activity: String?
    public var heardAt: Date?

    public init(id: String, project: String, state: State, since: Date, process: Int32? = nil, app: String? = nil, activity: String? = nil, heardAt: Date? = nil) {
        self.id = id; self.project = project; self.state = state; self.since = since; self.process = process; self.app = app
        self.activity = activity; self.heardAt = heardAt
    }

    public enum Change: Equatable { case save(ClaudeSession), remove(id: String), nothing }

    /// Turns one hook event from Claude Code into a change. `old` looks up what is known about a session.
    public static func change(event json: Data, process: Int32?, app: String?, at now: Date, old: (String) -> ClaudeSession?) -> Change {
        guard let event = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let id = event["session_id"] as? String, isSafe(id), let name = event["hook_event_name"] as? String else { return .nothing }
        let before = old(id)
        var state: State, activity: String?
        switch name {
        case "UserPromptSubmit", "PostToolBatch": state = .working
        case "PreToolUse":
            let tool = event["tool_name"] as? String ?? ""
            if ["AskUserQuestion", "ExitPlanMode"].contains(tool) { state = .waiting; break }
            // A subagent can go on while another question is still open.
            state = before?.state == .waiting ? .waiting : .working
            activity = ClaudeActivity.describe(tool: tool, input: event["tool_input"] as? [String: Any] ?? [:])
        case "PermissionRequest": state = .waiting
        case "Stop", "Interrupt": state = .done
        case "StopFailure": state = .failed
        case "SessionEnd": return .remove(id: id)
        default: return .nothing
        }
        let folder = (event["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }
        return .save(ClaudeSession(id: id, project: before?.project ?? folder ?? "Claude", state: state,
                                   since: before?.state == state ? before!.since : now, process: process, app: app, activity: activity, heardAt: now))
    }

    /// The id becomes a file name.
    static func isSafe(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 100 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

/// One small file per session, written by the hook and read by the app.
public struct ClaudeFolder {
    public let url: URL
    public init(url: URL = .applicationSupportDirectory.appending(path: "Notch Hub/claude")) { self.url = url }

    private func file(_ id: String) -> URL { url.appending(path: id + ".json") }

    public func create() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    public func read(_ id: String) -> ClaudeSession? {
        (try? Data(contentsOf: file(id))).flatMap { try? JSONDecoder().decode(ClaudeSession.self, from: $0) }
    }

    public func apply(_ change: ClaudeSession.Change) throws {
        switch change {
        case .save(let session):
            try create()
            try JSONEncoder().encode(session).write(to: file(session.id), options: .atomic)
        case .remove(let id): try? FileManager.default.removeItem(at: file(id))
        case .nothing: break
        }
    }

    /// Those that need the user first, then the newest. Sessions whose Claude Code is gone are cleared away.
    public func sessions(at now: Date, isAlive: (Int32) -> Bool) -> [ClaudeSession] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        var found: [ClaudeSession] = []
        for name in names where name.hasSuffix(".json") {
            guard let session = read(String(name.dropLast(5))) else { continue }
            if session.process.map(isAlive) ?? (now.timeIntervalSince(session.since) < 6 * 3600) { found.append(session) }
            else { try? apply(.remove(id: session.id)) }
        }
        func rank(_ state: ClaudeSession.State) -> Int { [.waiting: 0, .working: 1, .failed: 2, .done: 2][state]! }
        return found.sorted { rank($0.state) != rank($1.state) ? rank($0.state) < rank($1.state) : $0.since > $1.since }
    }
}
