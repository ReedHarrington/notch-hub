import CryptoKit
import Foundation

/// A song or podcast episode in the queue of Spotify.
public struct QueueSong: Equatable, Sendable {
    public var uri: String, title: String, artists: [String], seconds: TimeInterval
    public init(uri: String, title: String, artists: [String], seconds: TimeInterval = 0) { self.uri = uri; self.title = title; self.artists = artists; self.seconds = seconds }

    public init?(_ item: Any?) {
        guard let item = item as? [String: Any], let uri = item["uri"] as? String, let title = item["name"] as? String else { return nil }
        let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        let show = (item["show"] as? [String: Any])?["name"] as? String
        self.init(uri: uri, title: title, artists: artists ?? [show].compactMap { $0 }, seconds: (item["duration_ms"] as? Double ?? 0) / 1000)
    }

    /// The answer to "what comes next". Nil when it is something else.
    public static func queue(_ data: Data) -> (now: QueueSong?, next: [QueueSong])? {
        guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let next = answer["queue"] as? [Any] else { return nil }
        return (QueueSong(answer["currently_playing"]), next.compactMap { QueueSong($0) })
    }

    public static func found(_ data: Data) -> [QueueSong]? {
        let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return ((answer?["tracks"] as? [String: Any])?["items"] as? [Any])?.compactMap { QueueSong($0) }
    }

    /// How many songs come before the wanted ones start. Those were queued by hand, and Spotify plays them first. Nil when the wanted ones are not there.
    public static func leftovers(in queue: [QueueSong], before wanted: [QueueSong]) -> Int? {
        guard !wanted.isEmpty else { return nil }
        return queue.indices.first { start in
            let rest = queue[start...]
            // Spotify tells only the next 20, so the end of the wanted ones may be cut off.
            return (rest.count >= wanted.count || queue.count >= 20 && rest.count * 2 >= wanted.count) && zip(rest, wanted).allSatisfy { $0.uri == $1.uri }
        }
    }

    /// Whether macOS reports this song as playing. It knows no address, only the names.
    public func isPlaying(as track: Track) -> Bool {
        track.app == "Spotify" && track.title == title && (artists.isEmpty || artists.contains { track.artist.localizedCaseInsensitiveContains($0) })
    }
}

/// Songs taken out of the queue. Spotify lets no other app remove one, so they are hidden, and skipped when their turn comes.
public struct SkipList: Equatable, Sendable {
    public private(set) var songs: [QueueSong] = []
    public init() {}

    public mutating func add(_ song: QueueSong) { songs.append(song) }
    public mutating func putBack(_ song: QueueSong) { if let index = songs.firstIndex(where: { $0.uri == song.uri }) { songs.remove(at: index) } }

    /// True once for each song that was taken out, when it starts.
    public mutating func skips(_ track: Track) -> Bool {
        guard let index = songs.firstIndex(where: { $0.isPlaying(as: track) }) else { return false }
        songs.remove(at: index)
        return true
    }

    /// The queue without the songs taken out. Forgets songs that are no longer coming, so that one played on purpose later is not skipped.
    public mutating func filter(_ queue: [QueueSong]) -> [QueueSong] {
        var left = songs, coming: [QueueSong] = [], shown: [QueueSong] = []
        for song in queue {
            if let index = left.firstIndex(where: { $0.uri == song.uri }) { coming.append(left.remove(at: index)) } else { shown.append(song) }
        }
        songs = coming
        return shown
    }
}

/// Liked songs that follow when the queue of Spotify is short, so there are always enough to see.
public struct QueueFill: Equatable, Sendable {
    public static let size = 20
    private var pool: [QueueSong] = [], gone: Set<String> = []
    public init() {}

    public mutating func add(_ songs: [QueueSong]) {
        for song in songs where song.uri.hasPrefix("spotify:track:") && !gone.contains(song.uri) && !pool.contains(where: { $0.uri == song.uri }) { pool.append(song) }
    }

    /// It was taken out, or is in the queue of Spotify now, so it does not come again.
    public mutating func drop(_ song: QueueSong) {
        gone.insert(song.uri)
        pool.removeAll { $0.uri == song.uri }
    }

    /// The same ones in the same order each time, as long as the queue does not change.
    public func songs(after queue: [QueueSong], playing now: QueueSong?) -> [QueueSong] {
        let there = Set((queue + [now].compactMap(\.self)).map(\.uri))
        return Array(pool.filter { !there.contains($0.uri) }.prefix(max(0, Self.size - queue.count)))
    }

    /// The answer to "which songs are liked", and how many there are in all.
    public static func liked(_ data: Data) -> (songs: [QueueSong], total: Int)? {
        guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let items = answer["items"] as? [[String: Any]] else { return nil }
        return (items.compactMap { QueueSong($0["track"] ?? $0["item"]) }, answer["total"] as? Int ?? items.count)
    }
}

/// Which songs are liked, learned ahead of time, so the heart is there the moment a song starts.
public struct LikeBook: Equatable, Sendable {
    private var songs: [QueueSong] = [], likes: [String: Bool] = [:]
    public init() {}

    /// The newest stay.
    public mutating func learn(_ song: QueueSong, _ isLiked: Bool) {
        songs.removeAll { $0.uri == song.uri }
        songs.append(song)
        likes[song.uri] = isLiked
        if songs.count > 200 { likes[songs.removeFirst().uri] = nil }
    }

    public func find(_ track: Track) -> (song: QueueSong, isLiked: Bool)? {
        songs.last { $0.isPlaying(as: track) }.flatMap { song in likes[song.uri].map { (song, $0) } }
    }

    /// The songs Spotify can be asked about, each once, and no more than it takes at a time.
    public static func askable(_ songs: [QueueSong]) -> [QueueSong] {
        var seen: Set<String> = []
        return Array(songs.filter { $0.uri.hasPrefix("spotify:") && !$0.uri.hasPrefix("spotify:local:") && seen.insert($0.uri).inserted }.prefix(40))
    }
}

/// Signing in to Spotify without a password or secret in this app ("PKCE").
public struct SpotifySignIn: Sendable {
    public static let redirect = "http://127.0.0.1:8732/callback"
    public static let scopes = "user-read-playback-state user-modify-playback-state user-library-read user-library-modify"
    /// Whether a sign-in may see and change the Liked Songs. Older ones may not.
    public static func canLike(_ scopes: String?) -> Bool { Set(["user-library-read", "user-library-modify"]).isSubset(of: (scopes ?? "").split(separator: " ").map(String.init)) }
    public let verifier: String, state: String
    public init() { verifier = Self.random(); state = Self.random() }
    init(verifier: String, state: String) { self.verifier = verifier; self.state = state }

    private static func random() -> String { plain(Data((0..<48).map { _ in UInt8.random(in: 0...255) })) }
    private static func plain(_ data: Data) -> String { data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "") }
    public static func challenge(_ verifier: String) -> String { plain(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    public func page(clientID: String, base: String) -> URL {
        var parts = URLComponents(string: base + "/authorize")!
        parts.queryItems = ["client_id": clientID, "response_type": "code", "redirect_uri": Self.redirect, "scope": Self.scopes, "state": state,
                            "code_challenge_method": "S256", "code_challenge": Self.challenge(verifier)].sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url!
    }

    public enum Answer: Equatable, Sendable { case code(String), refused, notOurs }
    /// Reads the first line of what the browser sends back. An answer to another sign-in does not count.
    public func answer(_ request: String) -> Answer {
        let words = request.prefix { !$0.isNewline }.split(separator: " ")
        guard words.count >= 2, words[0] == "GET", let parts = URLComponents(string: String(words[1])), parts.path == "/callback" else { return .notOurs }
        let values = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
        guard values["state"] == state else { return .notOurs }
        return values["code"].flatMap { $0.isEmpty ? nil : .code($0) } ?? .refused
    }

    /// Spotify's client IDs are 32 letters and digits.
    public static func clientID(_ text: String) -> String? {
        let id = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.count == 32 && id.allSatisfy { $0.isASCII && $0.isHexDigit } ? id.lowercased() : nil
    }

    public static func form(_ values: [String: String]) -> Data {
        var safe = CharacterSet.alphanumerics
        safe.insert(charactersIn: "-._~")
        return Data(values.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe)!)" }.joined(separator: "&").utf8)
    }
}
