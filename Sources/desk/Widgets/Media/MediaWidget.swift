import AVKit
import AppKit
import DeskCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// A picture-in-picture style player on the desktop: paste a page address (YouTube,
/// Twitch, a streaming site…) or open a local video file.
///
/// Web pages run in WebKit's sandboxed content process. Navigation is https only and
/// pop-up windows are refused. With "fill" on, one constant script is injected that
/// stretches the page's largest `<video>` over the widget; it passes nothing back to
/// desk (there is no message handler). Camera and microphone requests are denied.
@MainActor
final class MediaWidgetController: NSObject, WidgetController, WKNavigationDelegate, WKUIDelegate, NSTextFieldDelegate {
    static let descriptor = WidgetDescriptor(
        typeID: "media",
        displayName: "Media Player",
        summary: "A video page or file, picture-in-picture on the desktop",
        symbolName: "play.rectangle",
        defaultSize: CGSize(width: 480, height: 296),
        minimumSize: CGSize(width: 240, height: 160),
        make: { MediaWidgetController(context: $0) })

    private let context: WidgetContext
    private var config: MediaConfig
    private let container = HoverView()
    private let stage = NSView()
    private let addressField = FirstMouseTextField()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private var fillButton: NSButton!
    private var webView: FirstMouseWebView?
    private var playerView: AVPlayerView?
    private var started = false
    private var loadedPlayerURL: URL?
    private var urlObservation: NSKeyValueObservation?
    /// Origin given to the local page that frames YouTube's player (desk's bundle id).
    private static let dataStoreID = UUID(uuidString: "6D656469-6100-4000-8000-6465736B0001")!
    private static let frameOrigin = URL(string: "https://local.desk/")!
    private var isHovering = false
    private var bar: NSView!

    var contentView: NSView { container }
    var preferredFirstResponder: NSView? { webView ?? playerView ?? addressField }
    var hasOwnContextMenu: Bool { true }

    init(context: WidgetContext) {
        self.context = context
        config = context.config(or: MediaConfig())
        super.init()
        buildViews()
    }

    func start() {
        guard !started else { return }
        started = true
        addressField.stringValue = config.location
        if config.location.isEmpty {
            show(message: "Paste a video page address above, or open a file.")
        } else {
            open(config.location, remember: false)
        }
    }

    func stop() {
        clearStage()
    }

    // MARK: - Opening

    private func open(_ text: String, remember: Bool = true) {
        guard let location = MediaLocation.resolve(text) else {
            show(message: "That isn’t a web address or a file path.")
            return
        }
        addressField.stringValue = location.text
        if remember, config.location != location.text {
            config.location = location.text
            context.updateConfig(config)
        }
        switch location {
        case .web(let url):
            showWeb(url)
        case .file(let url):
            guard location.isPlayableFile else {
                show(message: "macOS can’t play “.\(url.pathExtension)” files here. MP4, MOV and M4V work.")
                return
            }
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                show(message: "The file can’t be read: \(url.lastPathComponent)")
                return
            }
            showFile(url)
        }
    }

    private func showWeb(_ url: URL) {
        clearStage()
        let configuration = WKWebViewConfiguration()
        // Its own cookie jar: pages opened here never see the chat widget's sign-ins.
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: Self.dataStoreID)
        configuration.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        if config.fillVideo, MediaLocation.playerURL(for: url) == url {
            configuration.userContentController.addUserScript(
                WKUserScript(source: Self.fillScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        let view = FirstMouseWebView(frame: stage.bounds, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        webView = view
        // In-page navigation (YouTube, Twitch) changes `url` without a page load.
        urlObservation = view.observe(\.url, options: [.new]) { [weak self] view, _ in
            MainActor.assumeIsolated { self?.follow(view) }
        }
        install(view)
        let playerURL = MediaLocation.playerURL(for: url)
        loadedPlayerURL = playerURL
        if playerURL != url {
            // YouTube's embedded player only starts inside a page that has an origin of
            // its own (it checks the referrer), so it is framed by a one-line local page.
            // `playerURL` is built from a validated video id, never from page content.
            let html = """
                <!doctype html><meta name="referrer" content="strict-origin-when-cross-origin">
                <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>
                <iframe src="\(playerURL.absoluteString)" allow="autoplay; encrypted-media; fullscreen; picture-in-picture" allowfullscreen></iframe>
                """
            view.loadHTMLString(html, baseURL: Self.frameOrigin)
        } else {
            view.load(URLRequest(url: url))
        }
        updateBarVisibility()
    }

    private func showFile(_ url: URL) {
        clearStage()
        let view = AVPlayerView(frame: stage.bounds)
        view.controlsStyle = .floating
        view.videoGravity = .resizeAspect
        view.player = AVPlayer(url: url)
        playerView = view
        install(view)
        view.player?.play()
        updateBarVisibility()
    }

    private func show(message: String) {
        clearStage()
        messageLabel.stringValue = message
        messageLabel.isHidden = false
        updateBarVisibility()
    }

    private func install(_ view: NSView) {
        messageLabel.isHidden = true
        view.frame = stage.bounds
        view.autoresizingMask = [.width, .height]
        stage.addSubview(view)
    }

    private func clearStage() {
        urlObservation = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
        playerView?.player?.pause()
        playerView?.player = nil
        playerView?.removeFromSuperview()
        playerView = nil
    }

    /// Stretches the largest video on the page over the viewport and keeps doing so as
    /// the page changes. A constant; it reads nothing and reports nothing.
    private static let fillScript = """
        (function () {
          var style = document.createElement('style');
          style.textContent =
            'video.desk-fill{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;' +
            'max-width:none!important;max-height:none!important;margin:0!important;z-index:2147483647!important;' +
            'background:#000!important;object-fit:contain!important;transform:none!important}' +
            '.desk-fill-parent{transform:none!important;filter:none!important;perspective:none!important;' +
            'contain:none!important;will-change:auto!important;overflow:visible!important;clip-path:none!important;' +
            'z-index:2147483646!important;opacity:1!important}' +
            'html.desk-filling,html.desk-filling body{overflow:hidden!important;background:#000!important}';
          document.documentElement.appendChild(style);
          function pick() {
            var best = null, area = 0;
            document.querySelectorAll('video').forEach(function (v) {
              var r = v.getBoundingClientRect(), a = r.width * r.height + 1;
              if (v.classList.contains('desk-fill')) { a = Infinity; }
              if (a > area) { best = v; area = a; }
            });
            document.querySelectorAll('video.desk-fill').forEach(function (v) { if (v !== best) v.classList.remove('desk-fill'); });
            if (!best) { return; }
            if (!best.classList.contains('desk-fill')) {
              document.querySelectorAll('.desk-fill-parent').forEach(function (e) { e.classList.remove('desk-fill-parent'); });
              best.classList.add('desk-fill');
              best.controls = true;
              document.documentElement.classList.add('desk-filling');
            }
            for (var p = best.parentElement; p && p !== document.documentElement; p = p.parentElement) {
              p.classList.add('desk-fill-parent');
            }
          }
          pick();
          setInterval(pick, 1500);
        })();
        """

    // MARK: - Actions

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        open(addressField.stringValue)
        return true
    }

    @objc private func goBack() { webView?.goBack() }
    @objc private func reload() {
        if let webView { webView.reload() } else if !config.location.isEmpty { open(config.location, remember: false) }
    }

    @objc private func toggleFill() {
        config.fillVideo.toggle()
        context.updateConfig(config)
        updateFillButton()
        // The YouTube player already fills the widget; reloading would only restart it.
        if webView != nil, case .web(let url)? = MediaLocation.resolve(config.location),
           MediaLocation.playerURL(for: url) == url {
            open(config.location, remember: false)
        }
    }

    @objc private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .audio]
        panel.allowsMultipleSelection = false
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.open(url.path) }
        }
    }

    /// The address bar floats over the video and shows only while the pointer is over
    /// the widget, or when there is nothing playing to cover.
    private func updateBarVisibility() {
        let playing = webView != nil || playerView != nil
        let editing = container.window?.firstResponder === addressField.currentEditor() && addressField.currentEditor() != nil
        bar.animator().alphaValue = (!playing || isHovering || editing) ? 1 : 0
    }

    private func updateFillButton() {
        fillButton.contentTintColor = config.fillVideo ? .controlAccentColor : .secondaryLabelColor
        fillButton.toolTip = config.fillVideo ? "Video fills the widget (click to show the whole page)"
                                              : "Showing the whole page (click to fill with the video)"
    }

    // MARK: - Views

    private func buildViews() {
        container.appearance = NSAppearance(named: .darkAqua)

        addressField.placeholderString = "Video page address or file path"
        addressField.font = .systemFont(ofSize: 11)
        addressField.isBordered = false
        addressField.drawsBackground = false
        addressField.focusRingType = .none
        addressField.textColor = .secondaryLabelColor
        addressField.lineBreakMode = .byTruncatingTail
        addressField.cell?.usesSingleLineMode = true
        addressField.delegate = self

        fillButton = barButton("rectangle.inset.filled", "Fill", #selector(toggleFill))
        updateFillButton()
        let bar = HoverBar(views: [
            addressField,
            barButton("chevron.left", "Back", #selector(goBack)),
            barButton("arrow.clockwise", "Reload", #selector(reload)),
            fillButton,
            barButton("folder", "Open a file", #selector(chooseFile)),
        ])
        bar.orientation = .horizontal
        bar.spacing = 6
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 8)
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        bar.layer?.cornerRadius = 6
        self.bar = bar
        container.onHover = { [weak self] inside in
            self?.isHovering = inside
            self?.updateBarVisibility()
        }
        addressField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        addressField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        stage.wantsLayer = true
        stage.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        stage.layer?.cornerRadius = 6
        stage.layer?.masksToBounds = true

        messageLabel.font = .systemFont(ofSize: 12)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center

        for view in [bar, stage, messageLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        container.addSubview(stage)
        container.addSubview(messageLabel)
        container.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            bar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            bar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            bar.heightAnchor.constraint(equalToConstant: 26),
            stage.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            stage.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            stage.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            stage.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
            messageLabel.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 16),
            messageLabel.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -16),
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

    // MARK: - WebKit

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard navigationAction.targetFrame?.isMainFrame ?? true, let url = navigationAction.request.url else {
            return .allow
        }
        return MediaLocation.allowsNavigation(to: url) ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        follow(webView)
    }

    /// Follow the page within the site the user opened (next episode, redirects) so a
    /// restart reopens where it was. A page cannot make another site the saved address.
    private func follow(_ view: WKWebView) {
        guard view === webView, let url = view.url, url.scheme == "https", url != loadedPlayerURL,
              url.host != Self.frameOrigin.host,
              case .web(let opened)? = MediaLocation.resolve(config.location), opened.host == url.host,
              config.location != url.absoluteString else { return }
        loadedPlayerURL = url
        config.location = url.absoluteString
        context.updateConfig(config)
        if addressField.currentEditor() == nil { addressField.stringValue = url.absoluteString }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        guard code != NSURLErrorCancelled, code != 102 else { return }
        show(message: "Couldn’t load the page: \(error.localizedDescription)")
    }

    /// Pop-up windows are refused; a link that wants a new window loads here instead.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url,
           MediaLocation.allowsNavigation(to: url) {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }
}

/// Reports pointer entry and exit for the whole widget.
final class HoverView: NSView {
    var onHover: ((Bool) -> Void)?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        self.area = area
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

/// Swallows clicks only while visible, so a hidden bar never blocks the video under it.
private final class HoverBar: NSStackView {
    override func hitTest(_ point: NSPoint) -> NSView? { alphaValue < 0.5 ? nil : super.hitTest(point) }
}

final class FirstMouseTextField: NSTextField {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
