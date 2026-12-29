import AppKit
import Network
import NotchCore
import SystemConfiguration

/// Takes the Health numbers from the iPhone over the home network, and keeps the last ones in a file.
@MainActor
final class HealthInbox {
    private let folder: URL
    private var listener: NWListener?
    private var open: Set<ObjectIdentifier> = []
    var onPart: (HealthPart) -> Void = { _ in }
    var onReading: (HealthReading) -> Void = { _ in }
    var onProblem: (String?) -> Void = { _ in }

    init(folder: URL) { self.folder = folder }

    private func text(_ name: String) -> String? { try? String(contentsOf: folder.appending(path: name), encoding: .utf8) }

    private func keep(_ text: String, in name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // For this user's eyes only, from the first moment.
        let new = folder.appending(path: name + ".new")
        try? FileManager.default.removeItem(at: new)
        guard FileManager.default.createFile(atPath: new.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        _ = try FileManager.default.replaceItemAt(folder.appending(path: name), withItemAt: new)
    }

    var last: HealthReading? { text("health.json").flatMap { try? JSONDecoder().decode(HealthReading.self, from: Data($0.utf8)) } }

    private func key() throws -> String {
        if let key = text("health-key"), key.count == 64 { return key }
        let key = HealthPost.newKey()
        try keep(key, in: "health-key")
        return key
    }

    /// The name other devices at home find this Mac by.
    static var host: String? { (SCDynamicStoreCopyLocalHostName(nil) as String?).map { $0 + ".local" } }

    /// The network this Mac is on now, by the start of its address.
    static var network: String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        func text(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
            var words = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            return getnameinfo(address, socklen_t(address.pointee.sa_len), &words, socklen_t(words.count), nil, 0, NI_NUMERICHOST) == 0 ? String(cString: words) : nil
        }
        for item in sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap(\.self) {
            let at = item.pointee
            // "en" is Wi-Fi or a cable. A VPN has another name.
            guard String(cString: at.ifa_name).hasPrefix("en"), Int32(at.ifa_flags) & IFF_RUNNING != 0, let address = at.ifa_addr, address.pointee.sa_family == AF_INET, let mask = at.ifa_netmask else { continue }
            var full = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            full.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); full.sin_family = sa_family_t(AF_INET)
            let mine = text(address), covers = withUnsafeMutablePointer(to: &full) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { text($0) } }
            if let mine, let covers, let network = HealthPost.network(address: mine, mask: covers) { return network }
        }
        return nil
    }

    // MARK: Listening

    func start() {
        guard listener == nil else { return }
        do {
            let key = try key(), settings = NWParameters.tcp
            // Nothing from beyond the home network.
            settings.acceptLocalOnly = true
            settings.allowLocalEndpointReuse = true
            let listener = try NWListener(using: settings, on: NWEndpoint.Port(rawValue: HealthPost.port)!)
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    switch state {
                    case .ready: self?.onProblem(nil)
                    case .failed(let error):
                        NSLog("Cannot listen for the iPhone: \(error)")
                        self?.stop()
                        self?.onProblem("Another program is in the way.")
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in MainActor.assumeIsolated { self?.take(connection, key: key) } }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            NSLog("Cannot listen for the iPhone: \(error)")
            onProblem("The Mac cannot listen for your iPhone.")
        }
    }

    func stop() { listener?.cancel(); listener = nil }

    private func take(_ connection: NWConnection, key: String) {
        guard open.count < 8 else { return connection.cancel() }
        let id = ObjectIdentifier(connection)
        open.insert(id)
        let timeout = Task { try? await Task.sleep(for: .seconds(15)); if !Task.isCancelled { connection.cancel() } }
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed: connection.cancel()
                case .cancelled: timeout.cancel(); self?.open.remove(id); connection.stateUpdateHandler = nil
                default: break
                }
            }
        }
        connection.start(queue: .main)
        read(connection, Data(), key: key)
    }

    private func read(_ connection: NWConnection, _ before: Data, key: String) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 << 10) { [weak self] data, _, isDone, error in
            MainActor.assumeIsolated {
                guard let self else { return connection.cancel() }
                let all = before + (data ?? Data())
                switch HealthPost(all, key: key) {
                case .partial: if isDone || error != nil { connection.cancel() } else { self.read(connection, all, key: key) }
                case .refused(let code): self.answer(connection, code, "Not taken")
                case .accepted(let part):
                    var reading = self.last ?? HealthReading()
                    guard reading.take(part) else {
                        // How it looks, but not what it says.
                        func shape(_ text: String) -> String { String(text.prefix(40).map { $0.isNumber ? "0" : $0.isLetter ? "a" : $0 }) + " (\(text.components(separatedBy: .newlines).count) lines)" }
                        NSLog("Health sent unknown \(part.kind.rawValue): \(shape(part.now)) | \(shape(part.days)) | \(shape(part.values))")
                        return self.answer(connection, 400, "Not understood")
                    }
                    do {
                        try self.keep(String(decoding: JSONEncoder().encode(reading), as: UTF8.self), in: "health.json")
                        self.onReading(reading)
                        self.onPart(part)
                        self.answer(connection, 200, "Thank you")
                    } catch { NSLog("Cannot keep the Health numbers: \(error)"); self.answer(connection, 500, "Not saved") }
                }
            }
        }
    }

    private func answer(_ connection: NWConnection, _ code: Int, _ words: String) {
        let page = "HTTP/1.1 \(code) \(words)\r\nContent-Type: text/plain\r\nContent-Length: \(words.utf8.count)\r\nConnection: close\r\n\r\n\(words)"
        connection.send(content: Data(page.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: The shortcut

    /// Makes the shortcut for this Mac and has Apple's own tool sign it, since an iPhone only takes signed ones.
    func makeShortcut(for host: String, on network: String) async throws -> URL {
        guard let source = Bundle.main.url(forResource: "Notch Health", withExtension: "plist"),
              let words = HealthPost.shortcut(from: try String(contentsOf: source, encoding: .utf8), host: host, network: network, key: try key()) else { throw CocoaError(.fileReadCorruptFile) }
        let place = FileManager.default.temporaryDirectory.appending(path: "notch-health-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let plain = place.appending(path: "plain.shortcut"), signed = place.appending(path: "Notch Health.shortcut")
        try Data(words.utf8).write(to: plain)
        // The key is in it, so it does not stay longer than AirDrop needs.
        Task { try? await Task.sleep(for: .seconds(900)); try? FileManager.default.removeItem(at: place) }
        let status = try await Task.detached {
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            tool.arguments = ["sign", "--mode", "anyone", "--input", plain.path, "--output", signed.path]
            tool.standardOutput = FileHandle.nullDevice; tool.standardError = FileHandle.nullDevice
            try tool.run()
            tool.waitUntilExit()
            return tool.terminationStatus
        }.value
        try? FileManager.default.removeItem(at: plain)
        guard status == 0, FileManager.default.fileExists(atPath: signed.path) else { throw CocoaError(.fileWriteUnknown) }
        return signed
    }
}
