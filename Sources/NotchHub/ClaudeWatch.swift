import AppKit
import NotchCore

/// The Claude Code sessions on this Mac, as noted by the hooks.
@MainActor
@Observable
final class ClaudeWatch {
    var sessions: [ClaudeSession] = []
    var asks: [ClaudeAsk] = []
    /// What each chat is about, by session id. Kept up to date while the Claude tab is open.
    var chats: [String: ClaudeChat] = [:]
    @ObservationIgnored private let records = ChatRecords()
    @ObservationIgnored private var isLooking = false
    @ObservationIgnored private let folder = ClaudeFolder()
    @ObservationIgnored private var sources: [DispatchSourceFileSystemObject] = []

    var waiting: Int { sessions.count { $0.state == .waiting } }
    var working: Int { sessions.count { $0.state == .working } }

    /// Whether a session is really at work. One that has been silent for two hours is probably stuck.
    var isBusy: Bool { sessions.contains { $0.state == .working && Date.now.timeIntervalSince($0.heardAt ?? $0.since) < 2 * 3600 } }
    /// Called after every look at the sessions.
    @ObservationIgnored var onRefresh: @MainActor () -> Void = {}

    /// Calls `onFinish` with a session that was busy and has now stopped.
    func watch(_ onFinish: @escaping @MainActor (ClaudeSession) -> Void) {
        try? folder.createAsks()
        try? folder.noteApp(getpid())
        sources = [folder.url, folder.asksURL].compactMap { url in
            let handle = open(url.path, O_EVTONLY)
            guard handle >= 0 else { NSLog("Cannot watch \(url.path)"); return nil }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: .write, queue: .main)
            source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.changed(onFinish) } }
            source.setCancelHandler { Darwin.close(handle) }
            source.resume()
            return source
        }
        refresh()
        // A closed or crashed Claude writes nothing, so look now and then while something seems to be going on.
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.working + self.waiting > 0 { self.refresh() } }
        }.tolerance = 10
    }

    private func changed(_ onFinish: @MainActor (ClaudeSession) -> Void) {
        let before = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.state) })
        refresh()
        for session in sessions where session.state == .done || session.state == .failed {
            if let old = before[session.id], old == .working || old == .waiting { onFinish(session) }
        }
    }

    func answer(_ ask: ClaudeAsk, _ answer: ClaudeAsk.Answer) {
        do { try folder.answer(ask, answer) } catch { NSLog("Cannot answer Claude: \(error)") }
    }

    func refresh() {
        func isAlive(_ process: Int32) -> Bool { kill(process, 0) == 0 || errno == EPERM }
        let open = folder.asks(isAlive: isAlive)
        if open != asks { asks = open }
        // A helper that is stopped by force cannot say so.
        if !open.isEmpty, !isLooking {
            isLooking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.isLooking = false; self?.refresh() }
        }
        let found = folder.sessions(at: .now, isAlive: isAlive)
        if found != sessions { sessions = found }
        onRefresh()
    }

    func readChats() async {
        let found = await records.chats(sessions.map(\.id))
        let all = chats.merging(found) { $1 }
        if all != chats { chats = all }
    }

    /// Takes a finished chat off the list. It comes back when something happens in it.
    func dismiss(_ session: ClaudeSession) {
        try? folder.apply(.remove(id: session.id))
        refresh()
    }

    func show(_ session: ClaudeSession) {
        guard session.app == "com.anthropic.claudefordesktop" else { return openApp(session) }
        Task {
            if let link = await records.link(to: session.id), NSWorkspace.shared.open(link) { return }
            openApp(session)
        }
    }

    private func openApp(_ session: ClaudeSession) {
        guard let app = session.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
