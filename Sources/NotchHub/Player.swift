import AppKit
import NotchCore

/// What is playing on this Mac, in any app. The media bridge tells us, and passes on commands.
@MainActor
@Observable
final class Player {
    var track: Track?
    var cover: NSImage?
    /// Another song has started.
    @ObservationIgnored var onSong: (Track) -> Void = { _ in }

    @ObservationIgnored private var bridge: Process?
    @ObservationIgnored private var commands: FileHandle?
    @ObservationIgnored private var unread = Data()
    @ObservationIgnored private var failures = 0

    func start() {
        let library = Bundle.main.bundleURL.appending(path: "Contents/Frameworks/libMediaBridge.dylib").path
        let process = Process(), output = Pipe(), input = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", """
            use DynaLoader; my $l = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
            my $s = DynaLoader::dl_find_symbol($l, 'media_bridge_main') or die 'no symbol';
            DynaLoader::dl_install_xsub('main::bridge', $s); main::bridge();
            """, library]
        process.standardOutput = output
        process.standardInput = input
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.take(data) } }
        }
        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(process.terminationStatus) } }
        }
        do { try process.run() } catch { return NSLog("Media bridge: \(error)") }
        bridge = process
        commands = input.fileHandleForWriting
        // Writing to a bridge that has just ended must not end the app too.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    private func ended(_ status: Int32) {
        track = nil; cover = nil; commands = nil; unread = Data()
        failures += 1
        NSLog("Media bridge ended with \(status)")
        if failures < 5 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(failures) * 5) { [weak self] in self?.start() } }
    }

    private func take(_ data: Data) {
        unread.append(data)
        while let end = unread.firstIndex(of: 10) {
            let line = unread[unread.startIndex..<end]
            unread = Data(unread[unread.index(after: end)...])
            guard let report = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            failures = 0
            let new = Track(report: report, at: .now)
            if let picture = report["cover"] as? String { cover = Data(base64Encoded: picture).flatMap(NSImage.init(data:)) }
            // A picture often comes a moment after the title, so the same song keeps its old one.
            else if report["hasCover"] as? Bool != true, new?.title != track?.title { cover = nil }
            let isOther = new?.title != track?.title || new?.artist != track?.artist
            if new != track { track = new }
            if isOther, let new { onSong(new) }
        }
    }

    private func send(_ command: String) { try? commands?.write(contentsOf: Data((command + "\n").utf8)) }

    func playPause() { send("toggle") }
    func next() { send("next") }
    func previous() { send("previous") }
    func jump(to seconds: TimeInterval) {
        send("seek \(seconds)")
        track?.position = seconds // shown at once, corrected by the next report
        track?.readAt = .now
    }
}
