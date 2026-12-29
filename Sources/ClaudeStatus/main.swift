// Run by Claude Code's hooks with an event on standard input. Notes the session's state for Notch Hub.
// With --answer it also waits, on a permission question, for an answer from the notch. Only Allow or Deny clicked there is ever
// printed, and Claude's own question stays open meanwhile: the first answer counts.
import Darwin
import Foundation
import NotchCore

/// The closest parent process called "claude".
func claudeProcess() -> Int32? {
    var process = getppid()
    for _ in 0..<5 where process > 1 {
        var info = proc_bsdshortinfo()
        guard proc_pidinfo(process, PROC_PIDT_SHORTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdshortinfo>.size)) > 0 else { return nil }
        let name = withUnsafeBytes(of: info.pbsi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        if name == "claude" { return process }
        process = Int32(info.pbsi_ppid)
    }
    return nil
}

func isRunning(_ process: Int32, named name: String) -> Bool {
    var buffer = [CChar](repeating: 0, count: 64)
    return proc_name(process, &buffer, 64) > 0 && String(cString: buffer) == name
}

let folder = ClaudeFolder()
let event = FileHandle.standardInput.readDataToEndOfFile()
let claude = claudeProcess()
folder.settleAsks(event: event)
let change = ClaudeSession.change(event: event, process: claude, app: ProcessInfo.processInfo.environment["__CFBundleIdentifier"], at: .now, old: folder.read)
try? folder.apply(change)

guard CommandLine.arguments.contains("--answer"), case .save(let session) = change, let app = folder.app, isRunning(app, named: "NotchHub"),
      let ask = ClaudeAsk(event: event, project: session.project, helper: getpid(), at: .now) else { exit(0) }

// Claude Code ends this program when the question is answered there.
let signals = [SIGTERM, SIGINT, SIGHUP].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number)
    source.setEventHandler { folder.close(ask); exit(0) }
    source.resume()
    return source
}
try? folder.ask(ask)
let parent = getppid(), deadline = Date.now + 590 // the hook's own limit is 600 seconds
while folder.isOpen(ask), getppid() == parent, isRunning(app, named: "NotchHub"), .now < deadline {
    if let answer = folder.answer(to: ask) {
        FileHandle.standardOutput.write(ClaudeAsk.reply(answer))
        break
    }
    usleep(150_000)
}
if folder.isOpen(ask) { folder.close(ask) }
exit(0)
