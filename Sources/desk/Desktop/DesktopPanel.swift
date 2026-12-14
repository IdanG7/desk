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

    /// When false the panel refuses key status (used for purely decorative widgets).
    var acceptsKeyboardFocus = true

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
    override var canBecomeKey: Bool { acceptsKeyboardFocus }
    override var canBecomeMain: Bool { false }

    /// Puts the panel back on the desktop layer. Safe to call at any time.
    func reassertDesktopLevel() {
        if level != Self.desktopLevel { level = Self.desktopLevel }
    }
}
