import AppKit

/// Files parked in the notch. Only their whereabouts are kept: the files stay where they are and are never deleted.
@MainActor
@Observable
final class Shelf {
    private(set) var files: [URL] = []
    @ObservationIgnored private let key: String?
    @ObservationIgnored private var shots: [URL] = []

    /// `key` is where the list is saved. Without one it is not saved.
    init(key: String? = "shelf") {
        self.key = key
        guard let key else { return }
        shots = (UserDefaults.standard.stringArray(forKey: key + "Shots") ?? []).map { URL(fileURLWithPath: $0) }
        // Bookmarks still find a file after it is moved or renamed.
        files = (UserDefaults.standard.array(forKey: key) as? [Data] ?? []).compactMap {
            var isStale = false
            return try? URL(resolvingBookmarkData: $0, options: .withoutUI, bookmarkDataIsStale: &isStale)
        }
    }

    func add(_ urls: [URL]) {
        for url in urls.map(\.standardizedFileURL) where url.isFileURL && !files.contains(url) { files.append(url) }
        save()
    }

    /// The newest screenshot goes first. Only the last ten stay on the shelf; the files themselves are not touched.
    func addShot(_ url: URL) {
        let url = url.standardizedFileURL
        shots.removeAll { $0 == url }
        shots.insert(url, at: 0)
        let old = shots.dropFirst(10)
        files.removeAll { $0 == url || old.contains($0) }
        files.insert(url, at: 0)
        shots = Array(shots.prefix(10))
        save()
    }

    func remove(_ url: URL) { files.removeAll { $0 == url }; save() }
    func clear() { files = []; save() }

    func dropMissing() {
        let found = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        if found != files { files = found; save() }
    }

    func airDrop() {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: files) else { return NSLog("AirDrop is not available") }
        NSApp.activate()
        service.perform(withItems: files)
    }

    private func save() {
        guard let key else { return }
        UserDefaults.standard.set(shots.map(\.path), forKey: key + "Shots")
        UserDefaults.standard.set(files.compactMap { try? $0.bookmarkData() }, forKey: key)
    }
}
