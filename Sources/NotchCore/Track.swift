import Foundation

public struct Track: Equatable {
    public var title: String
    public var artist: String
    public var isPlaying: Bool
    public var duration: TimeInterval
    public var position: TimeInterval
    /// When `position` was right.
    public var readAt: Date
    /// The name of the app that plays it.
    public var app: String

    public init(title: String, artist: String, isPlaying: Bool, duration: TimeInterval, position: TimeInterval, readAt: Date, app: String = "") {
        self.title = title; self.artist = artist; self.isPlaying = isPlaying
        self.duration = duration; self.position = position; self.readAt = readAt; self.app = app
    }

    /// Reads one report of the media bridge.
    public init?(report: [String: Any], at now: Date) {
        guard let title = report["title"] as? String else { return nil }
        let date = (report["timestamp"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? now
        self.init(title: title, artist: report["artist"] as? String ?? "", isPlaying: report["playing"] as? Bool ?? false,
                  duration: report["duration"] as? Double ?? 0, position: report["elapsed"] as? Double ?? 0, readAt: date, app: report["app"] as? String ?? "")
    }

    public func position(at now: Date) -> TimeInterval {
        let moved = isPlaying ? position + max(0, now.timeIntervalSince(readAt)) : position
        return duration > 0 ? min(moved, duration) : moved
    }
}

/// 4:05 or 1:02:03.
public func clock(_ seconds: TimeInterval) -> String {
    let whole = Int(max(0, seconds))
    let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
}
