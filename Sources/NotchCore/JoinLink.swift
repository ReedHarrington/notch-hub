import Foundation

/// Finds a video call link in the texts of a calendar event.
public func joinLink(in texts: [String?]) -> URL? {
    let services = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]
    guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
    for text in texts.compactMap({ $0 }) {
        for match in finder.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, url.scheme == "https", let host = url.host()?.lowercased() else { continue }
            if services.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
        }
    }
    return nil
}
