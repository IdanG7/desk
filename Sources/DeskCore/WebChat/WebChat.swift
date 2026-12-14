import Foundation

/// The chat sites the web chat widget can show.
public enum ChatProvider: String, Codable, CaseIterable, Sendable {
    case claude
    case chatGPT

    public var displayName: String {
        switch self {
        case .claude: "Claude"
        case .chatGPT: "ChatGPT"
        }
    }

    public var homeURL: URL {
        switch self {
        case .claude: URL(string: "https://claude.ai/new")!
        case .chatGPT: URL(string: "https://chatgpt.com/")!
        }
    }

    /// Registrable domains the widget itself may navigate to: the site and what its
    /// sign-in flow passes through. Everything else opens in the default browser.
    var domains: [String] {
        let signIn = ["google.com", "apple.com", "microsoft.com", "microsoftonline.com", "live.com"]
        switch self {
        case .claude: return ["claude.ai", "anthropic.com", "claude.com"] + signIn
        case .chatGPT: return ["chatgpt.com", "openai.com"] + signIn
        }
    }

    /// An unknown provider written by a newer build falls back to Claude.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ChatProvider(rawValue: raw) ?? .claude
    }
}

/// Persisted configuration of a web chat widget.
public struct WebChatConfig: Codable, Equatable, Sendable {
    public static let zoomRange: ClosedRange<Double> = 0.6...1.5
    public static let defaultZoom: Double = 0.85

    public var provider: ChatProvider = .claude
    public var zoom: Double = WebChatConfig.defaultZoom

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(ChatProvider.self, forKey: .provider) ?? .claude
        let value = try c.decodeIfPresent(Double.self, forKey: .zoom) ?? Self.defaultZoom
        zoom = min(max(value, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
    }
}

/// Where a top-level navigation in the web chat widget may go.
public enum WebChatPolicy {
    public enum Decision: Equatable, Sendable {
        /// Load it in the widget.
        case allow
        /// Hand it to the default browser (an ordinary link in a chat answer).
        case openInBrowser
        /// Refuse: not a web address (file:, javascript:, custom schemes…).
        case block
    }

    public static func decision(for url: URL, provider: ChatProvider) -> Decision {
        guard let scheme = url.scheme?.lowercased() else { return .block }
        if scheme == "about" { return .allow }
        guard scheme == "https", let host = url.host?.lowercased(), !host.isEmpty else {
            return scheme == "http" ? .openInBrowser : .block
        }
        let isOwn = provider.domains.contains { host == $0 || host.hasSuffix("." + $0) }
        return isOwn ? .allow : .openInBrowser
    }
}
