import AppKit

/// A borderless window that lives on the desktop layer: above the wallpaper and
/// Finder's desktop window, below every ordinary application window.
///
/// See docs/decisions/0001-desktop-window-architecture.md.
final class DesktopPanel: NSPanel {
    /// One above Finder's desktop-icon window. At `.desktopWindow` Finder's full-screen
    /// desktop window sits above us and swallows every click. Apple's own desktop
    /// widgets sit at desktopIcon + 2.
    static let desktopLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    init(contentRect: NSRect, nonactivating: Bool) {
        var style: NSWindow.StyleMask = [.borderless]
        if nonactivating { style.insert(.nonactivatingPanel) }
        super.init(contentRect: contentRect, styleMask: style, backing: .buffered, defer: false)

        // Order matters: `isFloatingPanel` rewrites `level`, so it must precede it.
        isFloatingPanel = false
        level = Self.desktopLevel
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]

        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        worksWhenModal = false
        isReleasedWhenClosed = false
        isRestorable = false
        isExcludedFromWindowsMenu = true
        // "Hide Others" / Cmd-Opt-H in another app must not take the desktop away.
        canHide = false
        animationBehavior = .none

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
    }

    // Borderless windows refuse key status unless told otherwise.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Same reason as `MenuRoutingWindow`: an accessory app's windows have to offer
    /// Command-key events to the main menu themselves (⌘T, ⌘W, ⌘C, ⌘V, ⌘Q…).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        return NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false
    }

    /// Observed on macOS 26: a click on a desktop-level panel does not always activate
    /// desk or make the panel key (the click is delivered, but typing then goes
    /// nowhere). Claim focus explicitly on every mouse-down instead of relying on it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            if !styleMask.contains(.nonactivatingPanel), !NSApp.isActive { NSApp.activate() }
            if !isKeyWindow { makeKey() }
        }
        if event.type == .rightMouseDown, showsDeskMenu(for: event),
           let menu = contextMenuProvider?(), let view = contentView {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
            return
        }
        super.sendEvent(event)
    }

    /// Builds desk's menu for a right-click on this widget.
    var contextMenuProvider: (() -> NSMenu?)?
    /// True when the widget's content has a context menu of its own (web pages, text).
    /// A plain right-click then goes to the content; Option-right-click still shows desk's.
    var contentHasOwnContextMenu = false

    private func showsDeskMenu(for event: NSEvent) -> Bool {
        !contentHasOwnContextMenu || event.modifierFlags.contains(.option)
    }

    /// Puts the panel back on the desktop layer. Safe to call at any time.
    func reassertDesktopLevel() {
        if level != Self.desktopLevel { level = Self.desktopLevel }
    }
}
