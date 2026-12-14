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
    static func show<Content: View>(id: String, title: String, size: CGSize, @ViewBuilder content: () -> Content) {
        let controller = NSHostingController(rootView: content())
        let window: NSWindow
        if let existing = windows[id] {
            window = existing
            window.contentViewController = controller
        } else {
            window = NSWindow(contentViewController: controller)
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
        window.setContentSize(size)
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
