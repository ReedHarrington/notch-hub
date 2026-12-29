import AppKit
import NotchCore

/// Puts a copy of everything the user made into one new folder, in files any app can open. It changes and removes nothing, and leaves
/// out what is secret: the Spotify sign-in and the key of the iPhone.
struct DataExport: Sendable {
    let journal: String?, table: String?
    /// The note on the page, not sent yet.
    let note: String, drawing: Data?
    let meetings: URL, project: URL

    /// Returns the new folder, and what could not be copied.
    func write(into place: URL, at now: Date = .now) throws -> (folder: URL, missed: [String]) {
        let files = FileManager.default, name = "Notch Hub data \(DayLog.key(now))"
        var folder = place.appending(path: name), count = 1
        while files.fileExists(atPath: folder.path) { count += 1; folder = place.appending(path: "\(name) \(count)") }
        // For this user's eyes only.
        try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var missed: [String] = []
        func put(_ data: Data?, _ name: String) {
            guard let data, !data.isEmpty else { return }
            do {
                let file = folder.appending(path: name)
                try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file)
            } catch { missed.append(name); NSLog("Cannot export \(name): \(error)") }
        }
        /// Without hidden files, which are only marks of the app.
        func copy(_ from: URL, _ name: String) {
            guard files.fileExists(atPath: from.path) else { return }
            var isFolder: ObjCBool = false
            files.fileExists(atPath: from.path, isDirectory: &isFolder)
            do {
                let to = folder.appending(path: name)
                if isFolder.boolValue {
                    for item in try files.contentsOfDirectory(at: from, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) { copy(item, name + "/" + item.lastPathComponent) }
                } else {
                    try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try files.copyItem(at: from, to: to)
                }
            } catch { missed.append(name); NSLog("Cannot export \(name): \(error)") }
        }
        put(journal.map { Data($0.utf8) }, "Journal.txt")
        put(table.map { Data($0.utf8) }, "Mood, water and health.csv")
        put(Data(note.trimmingCharacters(in: .whitespacesAndNewlines).utf8), "Notes/Not sent yet.txt")
        put(drawing, "Notes/Not sent yet.png")
        for part in Outbox.lists + ["inbox", "archive", "meetings"] { copy(project.appending(path: part), "Notes/" + part) }
        copy(meetings, "Meetings")
        return (folder, missed)
    }
}

extension Hub {
    /// Asks for a place, and shows the new folder there.
    func exportData() {
        let panel = NSOpenPanel()
        panel.directoryURL = .documentsDirectory
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.prompt = "Export here"
        panel.message = "Where should the folder with your data go? Anyone who can open it can read your journal, notes and meetings."
        NSApp.activate()
        panel.begin { [weak self] answer in
            guard answer == .OK, let place = panel.url else { return }
            MainActor.assumeIsolated { self?.exportData(into: place) }
        }
    }

    private func exportData(into place: URL) {
        let moods = WellnessView.moods.map(\.1), days = wellness.days
        let export = DataExport(journal: Journal.export(days, moods: moods) { $0.formatted(.dateTime.weekday(.wide).month(.wide).day().year()) },
                                table: days.isEmpty ? nil : DayLog.table(days, moods: moods), note: notes.text, drawing: notes.picture, meetings: .applicationSupportDirectory.appending(path: "Notch Hub/meetings"), project: Outbox().project)
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let (folder, missed) = try await Task.detached { try export.write(into: place) }.value
                NSWorkspace.shared.activateFileViewerSelecting([folder])
                guard !missed.isEmpty else { return }
                let alert = NSAlert()
                alert.messageText = "Some of your data could not be copied"
                alert.informativeText = missed.prefix(8).joined(separator: "\n")
                alert.runModal()
            } catch { NSLog("Cannot export: \(error)"); NSAlert(error: error).runModal() }
        }
    }
}
