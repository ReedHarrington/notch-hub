import AVFoundation
import NotchCore

/// A recorded conversation: a folder with the sound and the text.
struct Recording: Identifiable, Hashable, Sendable {
    let folder: URL, date: Date
    var text: String, isSent: Bool
    var id: String { folder.lastPathComponent }
    /// The words without the first line, which only says when it was.
    var words: String { text.split(separator: "\n\n", maxSplits: 1).dropFirst().first.map(String.init) ?? "" }
}

/// Records a conversation or meeting and writes it down as it happens. Sound and text stay on this Mac until the user sends the text.
@MainActor
@Observable
final class Recorder {
    enum State { case off, starting, on, saving, noMicrophone, noLanguage, failed }
    private(set) var state = State.off { didSet { onChange() } }
    private(set) var started: Date?
    private(set) var transcript = Transcript()
    /// What is being said right now, not final yet.
    private(set) var current = ""
    private(set) var hearsMe = false
    private(set) var hearsOthers = false
    private(set) var meetings: [Recording] = []
    var isOn: Bool { state == .on || state == .starting || state == .saving }

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let home: URL?
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var listeners: [Listener] = []
    @ObservationIgnored private var starting: Task<Void, Never>?
    private nonisolated static let textName = "transcript.txt", soundName = "recording.m4a", partNames = ["me.m4a", "others.m4a"], sentName = ".sent"

    /// Without a home nothing is saved, for previews.
    init(home: URL? = .applicationSupportDirectory.appending(path: "Notch Hub/meetings")) { self.home = home }

    private nonisolated static func makeStamp() -> DateFormatter {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HHmmss"
        return stamp
    }

    /// The sources stand in for the microphone and the Mac's sound in checks.
    func start(me: SoundSource? = nil, others: SoundSource? = nil) {
        guard !isOn, let home else { return }
        state = .starting
        transcript = Transcript(); current = ""; hearsMe = false; hearsOthers = false
        starting = Task {
            if me == nil { guard await AVCaptureDevice.requestAccess(for: .audio) else { state = .noMicrophone; return } }
            let now = Date.now, clock = me == nil ? SuspendingClock.now : nil, folder = home.appending(path: Self.makeStamp().string(from: now))
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                self.folder = folder
                started = now
                try await listen(me ?? Microphone(), isMine: true, clock)
            } catch {
                NSLog("Cannot record: \(error)")
                state = error is Listener.Problem ? .noLanguage : .failed
                // Holds nothing but an empty sound file.
                try? FileManager.default.removeItem(at: folder)
                started = nil
                self.folder = nil
                return
            }
            // A conversation in the room can do without the Mac's sound.
            do { try await listen(others ?? MacSound(), isMine: false, clock) } catch { NSLog("Cannot hear the Mac's sound: \(error)") }
            state = .on
            save()
        }
    }

    /// Returns when it records, or could not.
    func begun() async { await starting?.value }

    private func listen(_ source: SoundSource, isMine: Bool, _ clock: SuspendingClock.Instant?) async throws {
        guard let folder else { return }
        let listener = Listener(source)
        try await listener.start(saving: folder.appending(path: Self.partNames[isMine ? 0 : 1]), since: clock) { [weak self] in
            if isMine { self?.hearsMe = true } else { self?.hearsOthers = true }
        } onText: { [weak self] text, start, end, isFinal in
            guard let self else { return }
            if isFinal {
                transcript.add(.init(start: start, end: end, text: text, isMine: isMine))
                current = ""
                save()
            } else { current = text }
        }
        listeners.append(listener)
    }

    /// Returns when everything is saved.
    func stop() async {
        await starting?.value
        guard state == .on, let folder, let started else { return }
        state = .saving
        for listener in listeners { await listener.stop() }
        listeners = []
        save(length: Date.now.timeIntervalSince(started))
        await Self.join(folder)
        self.started = nil
        self.folder = nil
        current = ""
        await read()
        state = .off
    }

    /// Written after each piece, so that a crash loses next to nothing.
    private func save(length: Double? = nil) {
        guard let folder, let started else { return }
        let minutes = length.map { " (\(max(1, Int(($0 / 60).rounded()))) min)" } ?? ""
        let title = "Meeting on \(started.formatted(date: .complete, time: .shortened))\(minutes)"
        let words = transcript.text
        do { try Data((title + "\n\n" + (words.isEmpty ? "No words were heard." : words) + "\n").utf8).write(to: folder.appending(path: Self.textName), options: .atomic) }
        catch { NSLog("Cannot save the transcript: \(error)") }
    }

    /// Lays both sides over each other in one file. The parts go only once that worked.
    private nonisolated static func join(_ folder: URL) async {
        let files = FileManager.default, whole = folder.appending(path: soundName)
        let parts = partNames.map { folder.appending(path: $0) }.filter { files.fileExists(atPath: $0.path) }
        do {
            let mix = AVMutableComposition()
            for part in parts {
                let asset = AVURLAsset(url: part)
                guard let track = try await asset.loadTracks(withMediaType: .audio).first else { continue }
                let length = try await asset.load(.duration)
                guard length.seconds > 0 else { continue }
                try mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: track, at: .zero)
            }
            guard !mix.tracks.isEmpty, let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetAppleM4A) else { return }
            try await export.export(to: whole, as: .m4a)
            for part in parts { try files.removeItem(at: part) }
        } catch { NSLog("Cannot join the sound: \(error)") }
    }

    func read() async {
        guard let home else { return }
        let recording = folder?.lastPathComponent
        meetings = await Task.detached {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? [], stamp = Self.makeStamp()
            return names.sorted(by: >).prefix(200).compactMap { name -> Recording? in
                let folder = home.appending(path: name)
                guard name != recording, let date = stamp.date(from: name), let text = try? String(contentsOf: folder.appending(path: Self.textName), encoding: .utf8) else { return nil }
                return Recording(folder: folder, date: date, text: text.trimmingCharacters(in: .whitespacesAndNewlines), isSent: FileManager.default.fileExists(atPath: folder.appending(path: Self.sentName).path))
            }
        }.value
    }

    func markSent(_ meeting: Recording) async {
        try? Data().write(to: meeting.folder.appending(path: Self.sentName))
        await read()
    }

    /// Into the Trash, so it can be taken back.
    func delete(_ meeting: Recording) async -> Bool {
        do { try FileManager.default.trashItem(at: meeting.folder, resultingItemURL: nil) } catch { NSLog("Cannot delete the meeting: \(error)"); return false }
        await read()
        return true
    }

    /// For previews.
    func show(_ meetings: [Recording], recording transcript: Transcript? = nil) {
        self.meetings = meetings
        if let transcript { self.transcript = transcript; started = .now.addingTimeInterval(-754); state = .on; hearsMe = true; hearsOthers = true; current = "and then we can" }
    }
}
