import AppKit
import DeskCore
import Foundation

/// Launching and locating applications. Shared by the launcher widget and the palette.
@MainActor
enum ApplicationLauncher {
    /// Opens (or brings forward) the application at `url`. `completion` receives a short
    /// user-facing message on failure, nil on success, on the main actor.
    static func launch(_ url: URL, bundleID: String? = nil, completion: @escaping @MainActor (String?) -> Void = { _ in }) {
        // desk may be the active app (palette, a clicked widget). Under cooperative
        // activation (macOS 14+) explicitly hand activation over to the launched app.
        // Pins come from the layout file, which is only data: open application bundles and
        // nothing else, whatever path it names.
        guard url.pathExtension.lowercased() == "app" else {
            Task { @MainActor in completion("Not an application") }
            return
        }
        if let bundleID { NSApp.yieldActivation(toApplicationWithBundleIdentifier: bundleID) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let name = displayName(for: url)
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            let message = error.map { _ in "Could not open \(name)" }
            if let error {
                let description = error.localizedDescription
                Log.commands.error("failed to open \(url.path, privacy: .public): \(description, privacy: .public)")
            }
            Task { @MainActor in completion(message) }
        }
    }

    /// Where `path` / `bundleID` currently live: the path if it still exists, otherwise the
    /// location Launch Services knows for the bundle identifier, otherwise nil.
    static func resolve(path: String, bundleID: String?) -> URL? {
        if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        if let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { return url }
        return nil
    }

    static func displayName(for url: URL) -> String {
        let name = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
        return name.isEmpty ? url.deletingPathExtension().lastPathComponent : name
    }

    static func bundleIdentifier(of url: URL) -> String? {
        ApplicationCatalog.bundleIdentifier(of: url)
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// `path` with the home directory abbreviated to "~".
    static func abbreviated(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
