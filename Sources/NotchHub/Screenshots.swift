import AppKit

/// Notices each new screenshot in the folder macOS saves them to, and on the Desktop. Reads nothing else there.
@MainActor
final class Screenshots {
    private var sources: [URL: DispatchSourceFileSystemObject] = [:]
    private var folders: Set<URL> = []
    private var known: [URL: Set<String>] = [:]
    private let onShot: (URL) -> Void

    init(onShot: @escaping (URL) -> Void) { self.onShot = onShot }

    /// The folder in the settings of the screenshot tool. Since macOS 27 it has a new name, and the old one is ignored. The Desktop is
    /// watched as well, since macOS goes back to it when it cannot use the folder.
    private static var places: Set<URL> {
        let home = URL(fileURLWithPath: NSHomeDirectory()), tool = "com.apple.screencapture" as CFString
        CFPreferencesAppSynchronize(tool)
        let paths = ["location-screenshot", "location"].compactMap { CFPreferencesCopyAppValue($0 as CFString, tool) as? String }.filter { !$0.isEmpty }
        return Set([home.appending(path: "Desktop").path] + paths.map { ($0 as NSString).expandingTildeInPath }).reduce(into: []) { $0.insert(URL(fileURLWithPath: $1).standardizedFileURL) }
    }

    /// Also called each time the panel opens, since the folder can be changed in the settings, or macOS can allow it later.
    func turn(on: Bool) {
        folders = on ? Self.places : []
        for (folder, source) in sources where !folders.contains(folder) { source.cancel(); sources[folder] = nil }
        for folder in folders where sources[folder] == nil { watch(folder) }
    }

    private func watch(_ folder: URL) {
        Task {
            // macOS may ask the user first, and the app must not stand still meanwhile.
            let names = await Task.detached { try? FileManager.default.contentsOfDirectory(atPath: folder.path) }.value
            guard folders.contains(folder), sources[folder] == nil else { return }
            let handle = names == nil ? -1 : open(folder.path, O_EVTONLY)
            guard let names, handle >= 0 else { NSLog("Cannot read a screenshot folder"); return }
            known[folder] = Set(names)
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: .write, queue: .main)
            source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.look(in: folder) } }
            source.setCancelHandler { Darwin.close(handle) }
            source.resume()
            sources[folder] = source
        }
    }

    private func look(in folder: URL) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        // A screenshot has a hidden name until it is complete.
        let fresh = names.filter { !$0.hasPrefix(".") && known[folder]?.contains($0) != true }.sorted()
        known[folder] = Set(names)
        for name in fresh {
            let file = folder.appending(path: name)
            Task {
                // The mark can come a moment after the file.
                for wait in [0, 0.5, 2] {
                    try? await Task.sleep(for: .seconds(wait))
                    if folders.contains(folder), Self.isShot(file) { return onShot(file) }
                }
            }
        }
    }

    /// macOS marks its screenshots. Films of the screen are marked too, so the kind of file counts as well. One moved here from
    /// elsewhere is older, and is left alone.
    static func isShot(_ file: URL) -> Bool {
        guard ["png", "jpg", "jpeg", "heic", "tiff"].contains(file.pathExtension.lowercased()), getxattr(file.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0 else { return false }
        let made = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
        return Date.now.timeIntervalSince(made) < 60
    }

    static func copy(_ file: URL, to board: NSPasteboard = .general) -> Bool {
        guard let picture = NSImage(contentsOf: file) else { return false }
        board.clearContents()
        return board.writeObjects([picture])
    }
}
