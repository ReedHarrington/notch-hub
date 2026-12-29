import Foundation

/// A permission question from Claude Code that can be answered from the notch.
public struct ClaudeAsk: Codable, Equatable, Identifiable {
    public var id: String
    public var session: String
    /// Set when a subagent asks.
    public var agent: String?
    public var project: String
    public var tool: String
    /// Everything the tool was given, in full.
    public var detail: String
    public var since: Date
    /// The helper that waits for the answer.
    public var helper: Int32

    /// Longer than this is not shown, as nobody could check it in the notch.
    public static let longest = 20_000

    /// Nil when the event is no question that Allow or Deny could answer.
    public init?(event json: Data, project: String?, helper: Int32, at now: Date) {
        guard let event = try? JSONSerialization.jsonObject(with: json) as? [String: Any], event["hook_event_name"] as? String == "PermissionRequest",
              let session = event["session_id"] as? String, ClaudeSession.isSafe(session),
              let tool = event["tool_name"] as? String, !["AskUserQuestion", "ExitPlanMode"].contains(tool),
              let input = event["tool_input"] as? [String: Any] else { return nil }
        let detail = Self.describe(input)
        guard detail.count <= Self.longest else { return nil }
        self.id = UUID().uuidString; self.session = session; self.agent = event["agent_id"] as? String
        self.project = project ?? "Claude"; self.tool = Self.plain(tool); self.detail = detail; self.since = now; self.helper = helper
    }

    /// The command first, then every other value by name.
    static func describe(_ input: [String: Any]) -> String {
        var parts: [String] = []
        if let command = input["command"] as? String { parts.append(plain(command)) }
        for key in input.keys.sorted() where !(key == "command" && input[key] is String) {
            let value = input[key]!
            let text: String
            if let string = value as? String { text = string }
            else if let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]) { text = String(decoding: data, as: UTF8.self) }
            else { text = "\(value)" }
            parts.append(plain(key) + ": " + plain(text))
        }
        return parts.joined(separator: "\n")
    }

    /// Makes invisible characters visible, so that text cannot look like something it is not.
    static func plain(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control where scalar == "\n" || scalar == "\t": result.unicodeScalars.append(scalar)
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: result += "⟨U+" + String(scalar.value, radix: 16, uppercase: true) + "⟩"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    public enum Answer: String { case allow, deny }

    /// What the hook prints for Claude Code.
    public static func reply(_ answer: Answer) -> Data {
        var decision = ["behavior": answer.rawValue]
        if answer == .deny { decision["message"] = "The user denied this in Notch Hub." }
        return try! JSONSerialization.data(withJSONObject: ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]], options: .sortedKeys)
    }
}

extension ClaudeFolder {
    public var asksURL: URL { url.appending(path: "asks") }
    private func askFile(_ id: String) -> URL { asksURL.appending(path: id + ".json") }
    private func answerFile(_ id: String) -> URL { asksURL.appending(path: id + ".answer") }
    private var appFile: URL { url.appending(path: "app.pid") }

    public func createAsks() throws {
        try FileManager.default.createDirectory(at: asksURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    /// The app leaves its process id, so the helper waits only while somebody can answer.
    public func noteApp(_ process: Int32) throws { try create(); try Data("\(process)".utf8).write(to: appFile, options: .atomic) }
    public var app: Int32? { (try? String(contentsOf: appFile, encoding: .utf8)).flatMap { Int32($0) } }

    public func ask(_ ask: ClaudeAsk) throws {
        try createAsks()
        try JSONEncoder().encode(ask).write(to: askFile(ask.id), options: .atomic)
    }

    public func isOpen(_ ask: ClaudeAsk) -> Bool { FileManager.default.fileExists(atPath: askFile(ask.id).path) }

    /// Oldest first. Questions whose helper is gone were answered in Claude, and are cleared away.
    public func asks(isAlive: (Int32) -> Bool) -> [ClaudeAsk] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: asksURL.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap { name in
            guard let data = try? Data(contentsOf: asksURL.appending(path: name)), let ask = try? JSONDecoder().decode(ClaudeAsk.self, from: data) else { return nil }
            if isAlive(ask.helper) { return ask }
            close(ask)
            return nil
        }.sorted { $0.since < $1.since }
    }

    public func answer(_ ask: ClaudeAsk, _ answer: ClaudeAsk.Answer) throws {
        try Data(answer.rawValue.utf8).write(to: answerFile(ask.id), options: .atomic)
    }

    public func answer(to ask: ClaudeAsk) -> ClaudeAsk.Answer? {
        (try? String(contentsOf: answerFile(ask.id), encoding: .utf8)).flatMap(ClaudeAsk.Answer.init)
    }

    public func close(_ ask: ClaudeAsk) {
        try? FileManager.default.removeItem(at: askFile(ask.id))
        try? FileManager.default.removeItem(at: answerFile(ask.id))
        // Nothing else is asked in this session, so Claude goes on working.
        guard var session = read(ask.session), session.state == .waiting, !hasAsks(ask.session) else { return }
        session.state = .working
        session.since = .now
        try? apply(.save(session))
    }

    private func hasAsks(_ session: String) -> Bool { asks { _ in true }.contains { $0.session == session } }

    /// Later events show that a question is settled: a finished step those of the same agent, the end of a turn all of them.
    public func settleAsks(event json: Data) {
        guard let event = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let session = event["session_id"] as? String,
              let name = event["hook_event_name"] as? String else { return }
        for ask in asks(isAlive: { _ in true }) where ask.session == session {
            switch name {
            case "PostToolBatch" where ask.agent == event["agent_id"] as? String: close(ask)
            case "Stop", "StopFailure", "Interrupt", "SessionEnd", "UserPromptSubmit": close(ask)
            default: break
            }
        }
    }
}
