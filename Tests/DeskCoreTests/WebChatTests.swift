import Foundation
import Testing
@testable import DeskCore

@Suite struct WebChatTests {
    func decide(_ string: String, _ provider: ChatProvider = .claude) -> WebChatPolicy.Decision {
        WebChatPolicy.decision(for: URL(string: string)!, provider: provider)
    }

    @Test func ownSiteAndSignInStayInTheWidget() {
        #expect(decide("https://claude.ai/new") == .allow)
        #expect(decide("https://accounts.google.com/o/oauth2/auth") == .allow)
        #expect(decide("https://chatgpt.com/", .chatGPT) == .allow)
        #expect(decide("https://auth.openai.com/authorize", .chatGPT) == .allow)
        #expect(decide("about:blank") == .allow)
    }

    @Test func otherSitesGoToTheBrowser() {
        #expect(decide("https://example.com/article") == .openInBrowser)
        #expect(decide("http://claude.ai/") == .openInBrowser)
        #expect(decide("https://chatgpt.com/", .claude) == .openInBrowser)
    }

    @Test func lookalikeHostsAreNotTheSite() {
        #expect(decide("https://claude.ai.evil.example/") == .openInBrowser)
        #expect(decide("https://notclaude.ai/") == .openInBrowser)
        #expect(decide("https://evil.example/?claude.ai") == .openInBrowser)
    }

    @Test func userWritablePagesOnSignInDomainsAreNotTheSite() {
        #expect(decide("https://docs.google.com/forms/d/x") == .openInBrowser)
        #expect(decide("https://sites.google.com/view/x") == .openInBrowser)
        #expect(decide("https://onedrive.live.com/x", .chatGPT) == .openInBrowser)
        #expect(decide("https://login.live.com/oauth20", .chatGPT) == .allow)
        #expect(decide("https://appleid.apple.com/auth") == .allow)
        #expect(decide("https://accounts.google.co.uk/accounts/SetSID") == .allow)
        #expect(decide("https://accounts.youtube.com/accounts/SetSID") == .allow)
        #expect(decide("https://xaccounts.google.com.evil.example/") == .openInBrowser)
    }

    @Test func popupsNeedARealSignInAddress() {
        #expect(WebChatPolicy.allowsPopup(to: URL(string: "https://accounts.google.com/gsi/select")!, provider: .claude))
        #expect(!WebChatPolicy.allowsPopup(to: URL(string: "about:blank")!, provider: .claude))
        #expect(!WebChatPolicy.allowsPopup(to: URL(string: "https://example.com/")!, provider: .claude))
    }

    @Test func nonWebSchemesAreBlocked() {
        #expect(decide("file:///etc/passwd") == .block)
        #expect(decide("javascript:alert(1)") == .block)
        #expect(decide("x-apple.systempreferences:foo") == .block)
    }

    @Test func configClampsZoomAndSurvivesUnknownProvider() throws {
        let config = try JSONDecoder().decode(WebChatConfig.self, from: Data(#"{"provider":"gemini","zoom":9}"#.utf8))
        #expect(config.provider == .claude)
        #expect(config.zoom == WebChatConfig.zoomRange.upperBound)
        #expect(try JSONDecoder().decode(WebChatConfig.self, from: Data("{}".utf8)) == WebChatConfig())
    }
}
