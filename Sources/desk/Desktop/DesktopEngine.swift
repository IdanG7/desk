import AppKit
import DeskCore

/// Owns the desktop panels and keeps them on the desktop layer across display
/// changes, Space switches and sleep/wake. It knows nothing about widgets.
@MainActor
final class DesktopEngine: NSObject {
    private let nonactivatingPanels: Bool
    private(set) var panels: [DesktopPanel] = []
    private(set) var isHidden = false
    private var pendingReassert: Task<Void, Never>?
    private var pendingDeadline: ContinuousClock.Instant?

    /// Called after levels were re-applied; the owner re-places panels from its layout.
    var onRelayout: (() -> Void)?

    init(nonactivatingPanels: Bool) {
        self.nonactivatingPanels = nonactivatingPanels
    }

    // MARK: - Lifecycle

    func start() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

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

    func makePanel(frame: NSRect) -> DesktopPanel {
        let panel = DesktopPanel(contentRect: frame, nonactivating: nonactivatingPanels)
        panels.append(panel)
        return panel
    }

    func show(_ panel: DesktopPanel) {
        if !isHidden { panel.orderFront(nil) }
    }

    func remove(_ panel: DesktopPanel) {
        panel.orderOut(nil)
        panel.contentView = nil
        panels.removeAll { $0 === panel }
    }

    func setHidden(_ hidden: Bool) {
        isHidden = hidden
        for panel in panels {
            if hidden { panel.orderOut(nil) } else { panel.orderFront(nil) }
        }
        Log.desktop.info("desk \(hidden ? "hidden" : "shown", privacy: .public)")
    }

    /// Re-applies the desktop level to every panel and asks the owner to re-place them.
    func reassert(reason: String) {
        Log.desktop.info("reassert: \(reason, privacy: .public)")
        for panel in panels {
            panel.reassertDesktopLevel()
        }
        onRelayout?()
        if !isHidden {
            for panel in panels { panel.orderFront(nil) }
        }
    }

    /// The screen for a persisted display UUID, falling back to the primary display.
    func screen(forDisplayUUID uuid: String?) -> NSScreen? {
        if let uuid, let match = NSScreen.screens.first(where: { $0.displayUUID == uuid }) {
            return match
        }
        return NSScreen.primary
    }

    // MARK: - Diagnostics

    func diagnosticsSnapshot() -> [String: Any] {
        [
            "activationPolicy": NSApp.activationPolicy().rawValue,
            "appIsActive": NSApp.isActive,
            "desktopIconLevel": Int(CGWindowLevelForKey(.desktopIconWindow)),
            "expectedLevel": DesktopPanel.desktopLevel.rawValue,
            "nonactivatingPanels": nonactivatingPanels,
            "hidden": isHidden,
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
                    "screenUUID": panel.screen?.displayUUID ?? "none",
                ] as [String: Any]
            },
        ]
    }

    // MARK: - Private

    /// Screen-parameter notifications arrive in bursts while displays settle. Requests
    /// coalesce, and a shorter delay never pulls an already-scheduled longer one forward.
    private func scheduleReassert(reason: String, delay: Duration) {
        let clock = ContinuousClock()
        let deadline = max(clock.now + delay, pendingDeadline ?? clock.now)
        pendingDeadline = deadline
        pendingReassert?.cancel()
        pendingReassert = Task { [weak self] in
            try? await clock.sleep(until: deadline)
            guard !Task.isCancelled, let self else { return }
            self.pendingDeadline = nil
            self.reassert(reason: reason)
        }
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
}
