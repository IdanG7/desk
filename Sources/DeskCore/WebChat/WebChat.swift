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

    /// The provider's own registrable domains (any subdomain is the provider).
    var ownDomains: [String] {
        switch self {
        case .claude: ["claude.ai", "claude.com", "anthropic.com"]
        case .chatGPT: ["chatgpt.com", "openai.com"]
        }
    }

    /// Exact third-party sign-in hosts. Deliberately not whole domains: google.com,
    /// live.com and the like also host pages anyone can write (Forms, Sites…), which
    /// would otherwise load inside a widget that looks like the provider.
    static let signInHosts: Set<String> = [
        "accounts.google.com", "accounts.youtube.com", "appleid.apple.com",
        "login.microsoftonline.com", "login.live.com",
    ]

    public func isOwnHost(_ host: String) -> Bool {
        let host = host.lowercased()
        return ownDomains.contains { host == $0 || host.hasSuffix("." + $0) }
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

    /// Whether a page may open `url` as a pop-up window: real sign-in pages only, never a
    /// blank window a script could fill in.
    public static func allowsPopup(to url: URL, provider: ChatProvider) -> Bool {
        url.scheme?.lowercased() == "https" && decision(for: url, provider: provider) == .allow
    }

    public static func decision(for url: URL, provider: ChatProvider) -> Decision {
        guard let scheme = url.scheme?.lowercased() else { return .block }
        if scheme == "about" { return .allow }
        guard scheme == "https", let host = url.host?.lowercased(), !host.isEmpty else {
            return scheme == "http" ? .openInBrowser : .block
        }
        // Google signs in through country hosts too (accounts.google.co.uk, …).
        let isSignIn = ChatProvider.signInHosts.contains(host) || host.hasPrefix("accounts.google.")
        return provider.isOwnHost(host) || isSignIn ? .allow : .openInBrowser
    }
}
