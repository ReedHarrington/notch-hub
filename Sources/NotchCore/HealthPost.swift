import Foundation

/// What the iPhone's shortcut sends to this Mac: a small web request with the numbers from Apple Health and a secret key.
public enum HealthPost: Equatable, Sendable {
    /// Not all of it has arrived yet.
    case partial
    /// The answer to give when it is not taken.
    case refused(Int)
    case accepted(HealthPart)

    public static let port: UInt16 = 8733
    static let longestHead = 8 << 10, longestBody = 128 << 10

    public init(_ data: Data, key: String) {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { self = data.count > Self.longestHead ? .refused(431) : .partial; return }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        var fields: [String: String] = [:]
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { fields[parts[0].lowercased()] = parts[1] }
        }
        // The key comes first, so a stranger learns nothing else.
        guard !key.isEmpty, Self.isSame(fields["x-notch-key"] ?? "", key) else { self = .refused(403); return }
        guard lines[0].hasPrefix("POST /health ") else { self = .refused(404); return }
        guard let length = fields["content-length"].flatMap({ Int($0) }), length >= 0 else { self = .refused(411); return }
        guard length <= Self.longestBody else { self = .refused(413); return }
        let body = data[end.upperBound...]
        guard body.count >= length else { self = .partial; return }
        guard let part = try? JSONDecoder().decode(HealthPart.self, from: Data(body.prefix(length))) else { self = .refused(400); return }
        self = .accepted(part)
    }

    /// Takes the same time wherever the first difference is, so the key cannot be guessed letter by letter.
    static func isSame(_ one: String, _ other: String) -> Bool {
        let one = Array(one.utf8), other = Array(other.utf8)
        return one.count == other.count && zip(one, other).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    public static func newKey() -> String { (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }

    /// The start that all addresses on the same network share, such as "192.168.86." for a mask of 255.255.255.0.
    public static func network(address: String, mask: String) -> String? {
        let address = address.split(separator: ".").compactMap { UInt8($0) }, mask = mask.split(separator: ".").compactMap { UInt8($0) }
        guard address.count == 4, mask.count == 4, address[0] != 127, address[0] != 169 else { return nil }
        let shared = min(3, mask.prefix { $0 == 255 }.count)
        return shared >= 1 ? address.prefix(shared).map { "\($0)." }.joined() : nil
    }

    /// The shortcut for this Mac, from the one in the app that has only words in the places of its address, network and key.
    /// The part that sends is in it once for each network, so it works in every place it was made for.
    public static func shortcut(from template: Data, host: String, networks: [String], key: String) -> Data? {
        guard host.wholeMatch(of: #/[A-Za-z0-9.\-]+/#) != nil, !networks.isEmpty, networks.allSatisfy({ $0.wholeMatch(of: #/([0-9]+\.){1,3}/#) != nil }),
              var shortcut = (try? PropertyListSerialization.propertyList(from: template, format: nil)) as? [String: Any], let actions = shortcut["WFWorkflowActions"] as? [[String: Any]],
              let start = actions.firstIndex(where: { mode($0) == 0 }), let end = actions.lastIndex(where: { mode($0) == 2 }), start < end,
              let part = try? PropertyListSerialization.data(fromPropertyList: Array(actions[start...end]), format: .xml, options: 0) else { return nil }
        let words = String(decoding: part, as: UTF8.self)
        guard ["NOTCH_HOST", "NOTCH_NETWORK", "NOTCH_KEY"].allSatisfy(words.contains) else { return nil }
        // Each copy needs names of its own for its steps.
        let names = Set(actions[start...end].flatMap { action in
            let values = action["WFWorkflowActionParameters"] as? [String: Any]
            return [values?["UUID"], values?["GroupingIdentifier"]].compactMap { $0 as? String }
        })
        var copies: [[String: Any]] = []
        for (index, network) in networks.enumerated() {
            var copy = words.replacing("NOTCH_HOST", with: host).replacing("NOTCH_NETWORK", with: network).replacing("NOTCH_KEY", with: key)
            if index > 0 { for name in names { copy = copy.replacing(name, with: UUID().uuidString) } }
            guard let steps = (try? PropertyListSerialization.propertyList(from: Data(copy.utf8), format: nil)) as? [[String: Any]] else { return nil }
            copies += steps
        }
        shortcut["WFWorkflowActions"] = Array(actions[..<start]) + copies + Array(actions[(end + 1)...])
        return try? PropertyListSerialization.data(fromPropertyList: shortcut, format: .xml, options: 0)
    }

    /// 0 where a condition starts and 2 where it ends.
    private static func mode(_ action: [String: Any]) -> Int? { (action["WFWorkflowActionParameters"] as? [String: Any])?["WFControlFlowMode"] as? Int }
}

/// The networks the iPhone has sent its numbers over, the latest first.
public struct HealthPlaces: Equatable, Sendable {
    public private(set) var known: [String]
    static let most = 5

    public init(_ known: [String]) { self.known = known }

    /// Numbers arrived here, so the shortcut on the iPhone knows this network.
    public mutating func heard(on network: String) { known = Array(([network] + known.filter { $0 != network }).prefix(Self.most)) }

    /// The networks to put in a new shortcut: this one and all that worked before.
    public func all(with network: String) -> [String] { var all = self; all.heard(on: network); return all.known }

    /// Whether the shortcut has to be sent again to work here. `quiet` is how long nothing has come. It counts only while no network is known, as after an update of the app.
    public func isNew(_ network: String, quiet: TimeInterval?) -> Bool {
        guard known.isEmpty else { return !known.contains(network) }
        return quiet.map { $0 > 2 * 86_400 } ?? false
    }
}
