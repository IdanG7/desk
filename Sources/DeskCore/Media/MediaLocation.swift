import Foundation

/// What a media widget is showing: a web page with a video on it, or a local file.
public enum MediaLocation: Equatable, Sendable {
    case web(URL)
    case file(URL)

    /// File types AVFoundation plays. Anything else (mkv, avi, webm…) is refused with a
    /// message instead of showing an empty player.
    public static let playableExtensions: Set<String> = [
        "mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav", "aiff", "caf", "flac",
    ]

    /// Interprets what the user typed, pasted or picked. Web addresses are https only:
    /// a missing scheme or `http://` becomes `https://`. Nil when it is neither a path
    /// nor something that looks like a web address.
    public static func resolve(_ text: String, homeDirectory: String = NSHomeDirectory()) -> MediaLocation? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isNewline) else { return nil }
        if text.hasPrefix("/") { return .file(URL(fileURLWithPath: text)) }
        if text == "~" || text.hasPrefix("~/") {
            return .file(URL(fileURLWithPath: homeDirectory + text.dropFirst()))
        }
        if text.lowercased().hasPrefix("file://") {
            guard let url = URL(string: text), url.isFileURL, !url.path.isEmpty else { return nil }
            return .file(url)
        }
        var candidate = text
        if candidate.lowercased().hasPrefix("http://") { candidate = "https://" + candidate.dropFirst(7) }
        if candidate.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) == nil {
            guard !candidate.contains(" ") else { return nil }
            candidate = "https://" + candidate
        }
        guard let url = URL(string: candidate), url.scheme?.lowercased() == "https",
              let host = url.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        return .web(url)
    }

    public var isPlayableFile: Bool {
        guard case .file(let url) = self else { return false }
        return Self.playableExtensions.contains(url.pathExtension.lowercased())
    }

    /// The text stored in the widget's configuration and shown in its address field.
    public var text: String {
        switch self {
        case .web(let url): url.absoluteString
        case .file(let url): url.path
        }
    }

    /// The address actually loaded for a web location. YouTube links are turned into the
    /// bare embedded player, which fills the widget with just the video and its controls.
    public static func playerURL(for url: URL) -> URL {
        guard let id = youTubeVideoID(url) else { return url }
        return URL(string: "https://www.youtube.com/embed/\(id)?autoplay=1&playsinline=1&rel=0")!
    }

    /// The video id in watch, short-link, shorts, live and embed addresses; nil otherwise.
    public static func youTubeVideoID(_ url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        var id: String?
        if host == "youtu.be" {
            id = parts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            if parts.first == "watch" {
                id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
            } else if parts.count >= 2, ["shorts", "live", "embed"].contains(parts[0]) {
                id = parts[1]
            }
        }
        guard let id, (6...20).contains(id.count),
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        return id
    }

    /// Whether the media widget may navigate its page to `url`: https pages only.
    public static func allowsNavigation(to url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "https": url.host?.isEmpty == false
        case "about", "blob": true
        default: false
        }
    }
}

/// Persisted configuration of a media widget.
public struct MediaConfig: Codable, Equatable, Sendable {
    /// Address or file path; empty when nothing has been opened yet.
    public var location = ""
    /// Stretch the page's largest video over the whole widget.
    public var fillVideo = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        location = try c.decodeIfPresent(String.self, forKey: .location) ?? ""
        fillVideo = try c.decodeIfPresent(Bool.self, forKey: .fillVideo) ?? true
    }
}
