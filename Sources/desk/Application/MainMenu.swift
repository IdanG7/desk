import AppKit

/// The menu bar shown while desk is the active application. It supplies the standard
/// Edit key equivalents (⌘C, ⌘V, …) and the terminal commands through the responder chain.
@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About desk", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: ",")
        appMenu.addItem(withTitle: "Edit Layout", action: #selector(AppDelegate.toggleEditMode(_:)), keyEquivalent: "e")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit desk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu: appMenu)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z").keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu: edit)

        let shell = NSMenu(title: "Shell")
        shell.addItem(withTitle: "New Tab", action: #selector(DeskTerminalView.deskNewTab(_:)), keyEquivalent: "t")
        shell.addItem(withTitle: "Close Tab", action: #selector(DeskTerminalView.deskCloseTab(_:)), keyEquivalent: "w")
        shell.addItem(.separator())
        shell.addItem(withTitle: "Next Tab", action: #selector(DeskTerminalView.deskNextTab(_:)), keyEquivalent: "}")
        shell.addItem(withTitle: "Previous Tab", action: #selector(DeskTerminalView.deskPreviousTab(_:)), keyEquivalent: "{")
        shell.addItem(.separator())
        shell.addItem(withTitle: "Bigger Text", action: #selector(DeskTerminalView.deskBiggerText(_:)), keyEquivalent: "+")
        shell.addItem(withTitle: "Smaller Text", action: #selector(DeskTerminalView.deskSmallerText(_:)), keyEquivalent: "-")
        shell.addItem(withTitle: "Default Text Size", action: #selector(DeskTerminalView.deskDefaultTextSize(_:)), keyEquivalent: "0")
        main.addItem(submenu: shell)

        // After Shell on purpose: ⌘W resolves to the first enabled item, so it closes a
        // terminal tab when a terminal has focus and a window (settings, editors) otherwise.
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(submenu: window)

        return main
    }
}

private extension NSMenu {
    func addItem(submenu: NSMenu) {
        let item = NSMenuItem()
        item.submenu = submenu
        addItem(item)
    }
}
