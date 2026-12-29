import Foundation

/// An app, folder, file or website that opens with one click.
public struct LaunchItem: Equatable, Sendable, Identifiable {
    public let url: URL
    public var id: String { url.absoluteString }
    public init(url: URL) { self.url = url }

    public var isWebsite: Bool { !url.isFileURL }

    public var name: String {
        if url.isFileURL { return url.pathExtension == "app" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent }
        let host = url.host() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Reads a saved item, or a copied link. Only websites and things on this Mac, since other links can make apps act.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let hasScheme = text.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) != nil
        guard let url = URL(string: hasScheme ? text : "https://" + text) else { return nil }
        switch url.scheme?.lowercased() {
        case "file" where url.path.hasPrefix("/"): break
        case "http", "https": guard let host = url.host(), host.contains(".") || host == "localhost" else { return nil }
        default: return nil
        }
        self.url = url
    }
}
