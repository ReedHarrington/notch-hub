import Foundation

/// The device the music comes out of.
public struct PlayingOn: Equatable, Sendable {
    public var name: String, symbol: String
    public init(name: String, symbol: String) { self.name = name; self.symbol = symbol }

    /// What Spotify says about where it plays.
    public enum Answer: Equatable, Sendable { case thisMac, other(PlayingOn) }

    /// Reads Spotify's answer about the player. It is empty when Spotify knows of no player, and nil comes back when it is something unknown.
    public static func spotify(_ data: Data, thisMac: String) -> Answer? {
        if data.isEmpty { return .thisMac }
        guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return place(answer["device"], thisMac: thisMac)
    }

    /// A device Spotify can play on.
    public struct Choice: Equatable, Sendable, Identifiable {
        public var id: String, place: Answer
        public init(id: String, place: Answer) { self.id = id; self.place = place }
    }

    /// The devices Spotify knows of right now, without those it lets no other app control. Nil when the answer is something unknown.
    public static func choices(_ data: Data, thisMac: String) -> [Choice]? {
        guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let devices = answer["devices"] as? [[String: Any]] else { return nil }
        return devices.compactMap { device in
            guard let id = device["id"] as? String, device["is_restricted"] as? Bool != true, let place = place(device, thisMac: thisMac) else { return nil }
            return Choice(id: id, place: place)
        }
    }

    private static func place(_ device: Any?, thisMac: String) -> Answer? {
        guard let device = device as? [String: Any], let name = device["name"] as? String, !name.isEmpty else { return nil }
        let kind = (device["type"] as? String ?? "").lowercased().filter(\.isLetter)
        if kind == "computer", plain(name) == plain(thisMac) { return .thisMac }
        let symbol = switch kind {
        case "computer": "desktopcomputer"
        case "smartphone": "iphone"
        case "tablet": "ipad"
        case "tv", "stb", "castvideo": "tv"
        case "automobile": "car.fill"
        case "gameconsole": "gamecontroller.fill"
        default: "hifispeaker.fill"
        }
        return .other(PlayingOn(name: name, symbol: symbol))
    }

    /// The apostrophe of a computer's name is written in more than one way.
    private static func plain(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// An output of this Mac.
    public static func output(_ name: String, isBuiltIn: Bool, isWireless: Bool, isScreen: Bool) -> PlayingOn {
        let words = name.lowercased()
        let symbol = if words.contains("airpods max") { "airpods.max" } else if words.contains("airpods pro") { "airpods.pro" } else if words.contains("airpods") { "airpods" }
            else if words.contains("headphone") || words.contains("beats") || words.contains("buds") { "headphones" }
            else if isBuiltIn { "laptopcomputer" } else if isScreen { "display" } else if isWireless { "headphones" } else { "hifispeaker.fill" }
        return PlayingOn(name: name, symbol: symbol)
    }
}
