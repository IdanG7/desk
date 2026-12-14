import AppKit

/// Menu bar item. This is the escape hatch: it works regardless of the state of
/// the desktop panels, so desk can always be hidden or quit.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let engine: DesktopEngine
    private let manager: WidgetManager
    private let services: AppServices
    private let menu = NSMenu()

    init(engine: DesktopEngine, manager: WidgetManager, services: AppServices) {
        self.engine = engine
        self.manager = manager
        self.services = services
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        let image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "desk")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "desk"
        // A status item the user dragged out of the menu bar stays hidden across
        // launches; this item is the escape hatch, so always bring it back.
        item.isVisible = true
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        populate(menu, widget: nil)
    }

    /// The same menu for a right-click on a widget, with that widget's own items first.
    func makeContextMenu(forWidget id: UUID) -> NSMenu {
        let menu = NSMenu()
        populate(menu, widget: id)
        return menu
    }

    private func populate(_ menu: NSMenu, widget: UUID?) {
        menu.removeAllItems()
        if let widget, let name = manager.displayName(of: widget) {
            let settings = add("\(name) Settings…", #selector(widgetSettings(_:)), to: menu)
            settings.representedObject = widget
            let remove = add("Remove \(name)", #selector(removeWidget(_:)), to: menu)
            remove.representedObject = widget
            menu.addItem(.separator())
        }
        add(engine.isHidden ? "Show desk" : "Hide desk", #selector(toggleVisibility), to: menu)
        add("Command Palette…", #selector(showPalette), to: menu)
        menu.addItem(.separator())
        add(manager.isEditing ? "Done Editing Layout" : "Edit Layout", #selector(toggleEditing), to: menu)

        let addItem = NSMenuItem(title: "Add Widget", action: nil, keyEquivalent: "")
        let addMenu = NSMenu()
        for descriptor in manager.registry.descriptors {
            let entry = NSMenuItem(title: descriptor.displayName, action: #selector(addWidget(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = descriptor.typeID
            entry.image = NSImage(systemSymbolName: descriptor.symbolName, accessibilityDescription: nil)
            addMenu.addItem(entry)
        }
        addItem.submenu = addMenu
        menu.addItem(addItem)

        menu.addItem(.separator())
        let settings = menu.addItem(withTitle: "Settings…", action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: "")
        settings.target = NSApp.delegate
        add("Reload Desktop Layer", #selector(reload), to: menu)
        add("Reset Layout…", #selector(resetLayout), to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit desk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func widgetSettings(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        manager.showSettings(for: id)
    }

    @objc private func removeWidget(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        // Deferred: the menu that sent this belongs to the panel being removed.
        DispatchQueue.main.async { [manager] in manager.removeWidget(id) }
    }

    @objc private func toggleVisibility() { engine.setHidden(!engine.isHidden) }

    @objc private func toggleEditing() {
        if engine.isHidden { engine.setHidden(false) }
        manager.setEditing(!manager.isEditing)
    }

    @objc private func addWidget(_ sender: NSMenuItem) {
        guard let typeID = sender.representedObject as? String else { return }
        if engine.isHidden { engine.setHidden(false) }
        manager.addWidget(typeID: typeID)
    }

    @objc private func showPalette() { services.commands.showPalette() }

    @objc private func reload() { engine.reassert(reason: "user request") }

    @objc private func resetLayout() {
        let alert = NSAlert()
        alert.messageText = "Reset the layout?"
        alert.informativeText = "All widgets return to the default arrangement. Running terminal sessions are terminated. Scratchpad text and device settings are kept."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { manager.resetLayout() }
    }
}
