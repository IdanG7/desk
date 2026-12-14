import AppKit
import DeskCore
import SwiftUI

/// Owns the desktop panels and keeps them on the desktop layer and on screen
/// across display changes, Space switches and sleep/wake.
@MainActor
final class DesktopEngine: NSObject {
    private let nonactivatingPanels: Bool
    private(set) var panels: [DesktopPanel] = []
    private(set) var isHidden = false
    private var pendingReassert: Task<Void, Never>?
    private let probeModel = ProbeModel()

    init(nonactivatingPanels: Bool) {
        self.nonactivatingPanels = nonactivatingPanels
    }

    // MARK: - Lifecycle

    func start() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(screenParametersChanged),
                           name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(focusStateChanged),
                           name: NSApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(focusStateChanged),
                           name: NSApplication.didResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(focusStateChanged),
                           name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(focusStateChanged),
                           name: NSWindow.didResignKeyNotification, object: nil)

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(systemDidWake),
                              name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(systemDidWake),
                              name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(activeSpaceChanged),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    func stop() {
        pendingReassert?.cancel()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
    }

    // MARK: - Panels

    @discardableResult
    func addPanel(frame: NSRect, content: NSView) -> DesktopPanel {
        let panel = DesktopPanel(contentRect: frame, nonactivating: nonactivatingPanels)
        panel.contentView = PanelSurfaceView(content: content)
        panels.append(panel)
        place(panel)
        if !isHidden { panel.orderFront(nil) }
        Log.desktop.info("panel added, level \(panel.level.rawValue, privacy: .public)")
        return panel
    }

    /// Phase 1 validation content: a control, a text field and focus indicators.
    func installProbePanel() {
        guard let screen = NSScreen.primary else {
            Log.display.error("no screens available; probe panel not created")
            return
        }
        let frame = Placement.centered(size: CGSize(width: 420, height: 300), in: screen.visibleFrame)
        let view = FirstMouseHostingView(rootView: ProbeView(model: probeModel))
        // The panel owns its size; SwiftUI content must not resize the window.
        view.sizingOptions = []
        probeModel.level = DesktopPanel.desktopLevel.rawValue
        probeModel.nonactivating = nonactivatingPanels
        addPanel(frame: frame, content: view)
        refreshProbe()
    }

    func setHidden(_ hidden: Bool) {
        isHidden = hidden
        for panel in panels {
            if hidden { panel.orderOut(nil) } else { panel.orderFront(nil) }
        }
        Log.desktop.info("desk \(hidden ? "hidden" : "shown", privacy: .public)")
    }

    /// Re-applies level and on-screen placement to every panel.
    func reassert(reason: String) {
        Log.desktop.info("reassert: \(reason, privacy: .public)")
        for panel in panels {
            panel.reassertDesktopLevel()
            place(panel)
            if !isHidden { panel.orderFront(nil) }
        }
        refreshProbe()
    }

    // MARK: - Diagnostics

    func diagnosticsSnapshot() -> [String: Any] {
        [
            "activationPolicy": NSApp.activationPolicy().rawValue,
            "appIsActive": NSApp.isActive,
            "desktopIconLevel": Int(CGWindowLevelForKey(.desktopIconWindow)),
            "expectedLevel": DesktopPanel.desktopLevel.rawValue,
            "nonactivatingPanels": nonactivatingPanels,
            "screens": NSScreen.screens.map { screen in
                [
                    "uuid": screen.displayUUID ?? "unknown",
                    "frame": NSStringFromRect(screen.frame),
                    "visibleFrame": NSStringFromRect(screen.visibleFrame),
                    "scale": screen.backingScaleFactor,
                ] as [String: Any]
            },
            "panels": panels.map { panel in
                [
                    "windowNumber": panel.windowNumber,
                    "level": panel.level.rawValue,
                    "frame": NSStringFromRect(panel.frame),
                    "isVisible": panel.isVisible,
                    "isOnActiveSpace": panel.isOnActiveSpace,
                    "isKeyWindow": panel.isKeyWindow,
                    "canBecomeKey": panel.canBecomeKey,
                    "occluded": !panel.occlusionState.contains(.visible),
                    "screenUUID": panel.screen?.displayUUID ?? "none",
                ] as [String: Any]
            },
        ]
    }

    // MARK: - Private

    private func place(_ panel: DesktopPanel) {
        // A panel whose display went away has `screen == nil`; fall back to the primary.
        guard let bounds = (panel.screen ?? NSScreen.primary)?.visibleFrame else { return }
        let target = Placement.clamp(panel.frame, to: bounds)
        if target != panel.frame { panel.setFrame(target, display: true) }
    }

    /// Screen-parameter notifications arrive in bursts while displays settle.
    private func scheduleReassert(reason: String, delay: Duration) {
        pendingReassert?.cancel()
        pendingReassert = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.reassert(reason: reason)
        }
    }

    private func refreshProbe() {
        let panel = panels.first
        probeModel.isKey = panel?.isKeyWindow ?? false
        probeModel.appIsActive = NSApp.isActive
        probeModel.level = panel?.level.rawValue ?? 0
    }

    @objc private func screenParametersChanged() {
        scheduleReassert(reason: "screen parameters changed", delay: .milliseconds(750))
    }

    @objc private func systemDidWake() {
        scheduleReassert(reason: "wake", delay: .seconds(1))
    }

    @objc private func activeSpaceChanged() {
        scheduleReassert(reason: "active space changed", delay: .milliseconds(200))
    }

    @objc private func focusStateChanged() {
        refreshProbe()
    }
}
