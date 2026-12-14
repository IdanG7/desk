import AppKit

/// Menu bar item. This is the escape hatch: it works regardless of the state of
/// the desktop panels, so desk can always be hidden or quit.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let engine: DesktopEngine
    private let visibilityItem = NSMenuItem(title: "Hide desk", action: #selector(toggleVisibility), keyEquivalent: "")

    init(engine: DesktopEngine) {
        self.engine = engine
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        let image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "desk")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "desk"

        let menu = NSMenu()
        menu.delegate = self
        visibilityItem.target = self
        menu.addItem(visibilityItem)
        let reload = menu.addItem(withTitle: "Reload desktop layer", action: #selector(reload), keyEquivalent: "")
        reload.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit desk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        visibilityItem.title = engine.isHidden ? "Show desk" : "Hide desk"
    }

    @objc private func toggleVisibility() {
        engine.setHidden(!engine.isHidden)
    }

    @objc private func reload() {
        engine.reassert(reason: "user request")
    }
}
