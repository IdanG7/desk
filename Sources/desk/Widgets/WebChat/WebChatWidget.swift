import AppKit
import DeskCore
import SwiftUI
import WebKit

/// Shows claude.ai or chatgpt.com in a desktop widget, using the account the user signs
/// in with on the site itself.
///
/// Security model (see docs/security.md): this is remote web content. It runs in
/// WebKit's sandboxed content process with no script bridge into desk; top-level
/// navigation is confined to the provider and its sign-in hosts (`WebChatPolicy`),
/// other links open in the default browser; camera and microphone requests are denied.
/// Cookies live in desk's own WebKit data store, separate from Safari's.
@MainActor
final class WebChatWidgetController: NSObject, WidgetController, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    static let descriptor = WidgetDescriptor(
        typeID: "web-chat",
        displayName: "AI Chat",
        summary: "Claude or ChatGPT, signed in on the web",
        symbolName: "bubble.left.and.bubble.right",
        defaultSize: CGSize(width: 430, height: 440),
        minimumSize: CGSize(width: 320, height: 300),
        make: { WebChatWidgetController(context: $0) })

    private let context: WidgetContext
    private var config: WebChatConfig
    private let container = NSView()
    private let webView: FirstMouseWebView
    private let titleLabel = NSTextField(labelWithString: "")
    private var hasLoaded = false
    private var popups: [NSWindow] = []

    var contentView: NSView { container }
    var preferredFirstResponder: NSView? { webView }
    var hasOwnContextMenu: Bool { true }

    init(context: WidgetContext) {
        self.context = context
        config = context.config(or: WebChatConfig())
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        // Sites refuse sign-in to user agents that look like an embedded view.
        configuration.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        webView = FirstMouseWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.pageZoom = config.zoom
        buildViews()
    }

    func start() {
        guard !hasLoaded else { return }
        hasLoaded = true
        goHome()
    }

    func stop() {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        popups.forEach { $0.close() }
        popups.removeAll()
    }

    func makeSettingsView() -> AnyView? {
        AnyView(WebChatSettingsView(config: config) { [weak self] in self?.apply($0) })
    }

    private func apply(_ new: WebChatConfig) {
        guard new != config else { return }
        let providerChanged = new.provider != config.provider
        config = new
        webView.pageZoom = new.zoom
        context.updateConfig(new)
        if providerChanged {
            popups.forEach { $0.close() }
            popups.removeAll()
            goHome()
        }
    }

    @objc private func goHome() {
        titleLabel.stringValue = config.provider.displayName
        webView.load(URLRequest(url: config.provider.homeURL))
    }

    @objc private func goBack() { webView.goBack() }
    @objc private func reload() { webView.reload() }

    // MARK: - Views

    private func buildViews() {
        container.appearance = NSAppearance(named: .darkAqua)
        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = .secondaryLabelColor

        let bar = NSStackView(views: [
            titleLabel, NSView(),
            barButton("chevron.left", "Back", #selector(goBack)),
            barButton("arrow.clockwise", "Reload", #selector(reload)),
            barButton("house", "Start page", #selector(goHome)),
        ])
        bar.orientation = .horizontal
        bar.spacing = 6
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 8)

        webView.wantsLayer = true
        webView.layer?.cornerRadius = 6
        webView.layer?.masksToBounds = true

        for view in [bar, webView] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: container.topAnchor),
            bar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 26),
            webView.topAnchor.constraint(equalTo: bar.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])
    }

    private func barButton(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
        let button = FirstMouseButton(image: image, target: self, action: action)
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = label
        return button
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Frames inside the page (captcha, embedded sign-in) are the site's business.
        guard navigationAction.targetFrame?.isMainFrame ?? true, let url = navigationAction.request.url else {
            return .allow
        }
        switch WebChatPolicy.decision(for: url, provider: config.provider) {
        case .allow:
            return .allow
        case .openInBrowser:
            // Only links the user clicked leave for the browser. Script-driven navigations
            // and redirects are dropped, so a page cannot flood the browser with tabs.
            if navigationAction.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
            return .cancel
        case .block:
            return .cancel
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        showLocation(of: webView)
        Log.lifecycle.notice("web chat loaded \(webView.url?.host ?? "?", privacy: .public)")
    }

    /// Always say where the page really is: the provider's name on its own hosts, the
    /// actual host anywhere else (sign-in pages), so a look-alike page cannot pose as it.
    private func showLocation(of view: WKWebView) {
        let host = view.url?.host ?? ""
        if view === webView {
            titleLabel.stringValue = config.provider.isOwnHost(host) || host.isEmpty
                ? config.provider.displayName : "\(config.provider.displayName) — \(host)"
        } else if let window = popups.first(where: { $0.contentView === view }) {
            window.title = host.isEmpty ? "Sign in" : "Sign in — \(host)"
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        showLocation(of: webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === self.webView { showFailure(error) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === self.webView { showFailure(error) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        titleLabel.stringValue = "\(config.provider.displayName) — stopped, press reload"
    }

    private func showFailure(_ error: Error) {
        let code = (error as NSError).code
        // -999: a navigation we cancelled ourselves (sent to the browser, or superseded).
        guard code != NSURLErrorCancelled, code != 102 else { return }
        titleLabel.stringValue = "\(config.provider.displayName) — \(error.localizedDescription)"
        Log.lifecycle.error("web chat load failed: \(code, privacy: .public)")
    }

    // MARK: - WKUIDelegate

    /// `window.open` and target=_blank. Sign-in pop-ups (Google, Apple, Microsoft) must be
    /// real child views created from the configuration WebKit hands us: the opener talks
    /// to them through `window.opener`, so loading them in the main view shows a blank page.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        if WebChatPolicy.allowsPopup(to: url, provider: config.provider), popups.count < Self.maximumPopups {
            return openPopup(configuration: configuration, features: windowFeatures)
        }
        if WebChatPolicy.decision(for: url, provider: config.provider) == .openInBrowser,
           navigationAction.navigationType == .linkActivated {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    private static let maximumPopups = 2

    func webViewDidClose(_ webView: WKWebView) {
        guard let index = popups.firstIndex(where: { $0.contentView === webView }) else { return }
        popups.remove(at: index).close()
    }

    func windowWillClose(_ notification: Notification) {
        popups.removeAll { $0 === notification.object as? NSWindow }
    }

    private func openPopup(configuration: WKWebViewConfiguration, features: WKWindowFeatures) -> WKWebView {
        let size = NSSize(width: min(max(features.width?.doubleValue ?? 480, 360), 900),
                          height: min(max(features.height?.doubleValue ?? 640, 400), 900))
        let popupView = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        popupView.navigationDelegate = self
        popupView.uiDelegate = self
        let window = MenuRoutingWindow(contentRect: NSRect(origin: .zero, size: size),
                                       styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Sign in"
        window.isReleasedWhenClosed = false
        window.contentView = popupView
        window.delegate = self
        window.center()
        popups.append(window)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        return popupView
    }

    /// File attachments.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        NSApp.activate()
        return await panel.begin() == .OK ? panel.urls : nil
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }
}

/// Delivers the click that focuses desk to the page as well.
final class FirstMouseWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct WebChatSettingsView: View {
    @State var config: WebChatConfig
    let onChange: (WebChatConfig) -> Void

    init(config: WebChatConfig, onChange: @escaping (WebChatConfig) -> Void) {
        _config = State(initialValue: config)
        self.onChange = onChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Site", selection: $config.provider) {
                ForEach(ChatProvider.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Text("Zoom: \(Int((config.zoom * 100).rounded()))%").font(.system(size: 12))
                Slider(value: $config.zoom, in: WebChatConfig.zoomRange, step: 0.05)
            }
        }
        .onChange(of: config) { _, value in onChange(value) }
    }
}
