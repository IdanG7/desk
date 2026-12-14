import AppKit
import SwiftUI

/// Ordinary titled windows for things that need reliable text entry and standard
/// window behaviour: settings, the device editor, pickers. Unlike desktop panels
/// these live at the normal window level and come to the front.
@MainActor
enum AuxiliaryWindow {
    private static var windows: [String: NSWindow] = [:]
    private static var closeObservers: [String: NSObjectProtocol] = [:]

    /// Shows the window identified by `id`, creating it on first use. Showing an
    /// already-open window replaces its content and brings it forward.
    ///
    /// - Parameter keepExistingContent: when the window is already open, only bring it
    ///   forward. Use for editors, where replacing the content would discard unsaved input.
    static func show<Content: View>(id: String, title: String, size: CGSize, keepExistingContent: Bool = false,
                                    @ViewBuilder content: () -> Content) {
        if keepExistingContent, let existing = windows[id] {
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let controller = NSHostingController(rootView: content())
        let window: NSWindow
        if let existing = windows[id] {
            window = existing
            window.contentViewController = controller
            window.setContentSize(size)
        } else {
            window = MenuRoutingWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(size)
            window.center()
            windows[id] = window
            closeObservers[id] = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { _ in
                MainActor.assumeIsolated { forget(id) }
            }
        }
        window.title = title
        // desk is an accessory app: without explicit activation the window may open
        // behind the frontmost application.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    static func close(id: String) {
        windows[id]?.close()
    }

    private static func forget(_ id: String) {
        if let observer = closeObservers.removeValue(forKey: id) {
            NotificationCenter.default.removeObserver(observer)
        }
        windows[id] = nil
    }
}

/// desk is an accessory app and never owns the menu bar; observed on macOS 26, its
/// windows then do not get the main menu's key equivalents (⌘W, ⌘C, ⌘V, ⌘Q…) by
/// themselves. Offer unhandled Command-key events to the main menu explicitly.
final class MenuRoutingWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        // ⌘W is listed twice in the main menu (Close Tab, Close Window); the menu stops
        // at the first, which is disabled outside a terminal.
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false
    }
}
