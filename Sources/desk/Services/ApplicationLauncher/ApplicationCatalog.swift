import AppKit
import DeskCore
import Foundation

/// An installed application found by `ApplicationCatalog`.
struct ApplicationEntry: Sendable, Hashable, Identifiable {
    let name: String
    let url: URL
    let bundleID: String?
    var id: String { url.path }
}

/// Installed applications from the standard locations, for the command palette.
///
/// Scans only: /Applications (plus one level of vendor subfolders), /Applications/Utilities,
/// /System/Applications(/Utilities), ~/Applications and /System/Library/CoreServices/Applications.
/// No recursive disk walk and no Spotlight. The scan runs off the main thread; results are
/// cached and refreshed at most every `maximumAge` unless forced (stale-while-revalidate).
@MainActor
final class ApplicationCatalog {
    private(set) var entries: [ApplicationEntry] = []
    private(set) var lastRefresh: Date?
    let maximumAge: TimeInterval
    private var refreshTask: Task<Void, Never>?
    private var iconCache: [String: NSImage] = [:]
    private static let iconCacheLimit = 256

    init(maximumAge: TimeInterval = 10 * 60) {
        self.maximumAge = maximumAge
    }

    /// Starts a background rescan unless the cache is fresh (or `force`). Returns the
    /// running refresh, which callers may await; current `entries` stay usable meanwhile.
    @discardableResult
    func refresh(force: Bool = false) -> Task<Void, Never>? {
        if let refreshTask { return refreshTask }
        if !force, let lastRefresh, Date().timeIntervalSince(lastRefresh) < maximumAge { return nil }
        let roots = Self.standardRoots()
        let task = Task { [weak self] in
            let found = await Task.detached(priority: .utility) { Self.scan(roots: roots) }.value
            guard let self else { return }
            self.entries = found
            self.lastRefresh = Date()
            self.refreshTask = nil
            Log.commands.info("application catalog: \(found.count) applications")
        }
        refreshTask = task
        return task
    }

    /// The Finder icon for an application, cached. Call only for rows being displayed.
    func icon(for url: URL) -> NSImage {
        if let cached = iconCache[url.path] { return cached }
        if iconCache.count >= Self.iconCacheLimit { iconCache.removeAll(keepingCapacity: true) }
        let image = NSWorkspace.shared.icon(forFile: url.resolvingSymlinksInPath().path) // symlinked apps (Safari) would get an alias badge
        iconCache[url.path] = image
        return image
    }

    // MARK: - Scanning (nonisolated, runs on a background task)

    struct Root: Sendable {
        let url: URL
        /// Also look one level into non-app subfolders (vendor folders in /Applications).
        let includeSubfolders: Bool
    }

    nonisolated static func standardRoots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Root] {
        [
            Root(url: URL(fileURLWithPath: "/Applications", isDirectory: true), includeSubfolders: true),
            Root(url: URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true), includeSubfolders: false),
            Root(url: URL(fileURLWithPath: "/System/Applications", isDirectory: true), includeSubfolders: false),
            Root(url: URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true), includeSubfolders: false),
            Root(url: home.appendingPathComponent("Applications", isDirectory: true), includeSubfolders: false),
            Root(url: URL(fileURLWithPath: "/System/Library/CoreServices/Applications", isDirectory: true), includeSubfolders: false),
        ]
    }

    /// Lists `.app` bundles in `roots`, de-duplicated by resolved path and bundle
    /// identifier (earlier roots win), sorted by name.
    nonisolated static func scan(roots: [Root]) -> [ApplicationEntry] {
        let fm = FileManager.default
        var seenPaths = Set<String>()
        var seenBundleIDs = Set<String>()
        var result: [ApplicationEntry] = []

        func consider(_ url: URL) {
            let resolved = url.resolvingSymlinksInPath().path
            guard seenPaths.insert(resolved).inserted else { return }
            let bundleID = Self.bundleIdentifier(of: url)
            if let bundleID { guard seenBundleIDs.insert(bundleID).inserted else { return } }
            let name = (fm.displayName(atPath: url.path) as NSString).deletingPathExtension
            result.append(ApplicationEntry(name: name.isEmpty ? url.deletingPathExtension().lastPathComponent : name,
                                           url: url, bundleID: bundleID))
        }

        func children(of directory: URL) -> [URL] {
            // Not `.skipsHiddenFiles`: /Applications/Safari.app is a symlink into the Safari
            // cryptex that carries the hidden flag, and would be skipped. Dot files are skipped by name.
            let items = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            return items.filter { !$0.lastPathComponent.hasPrefix(".") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }

        for root in roots {
            for child in children(of: root.url) {
                if child.pathExtension.lowercased() == "app" {
                    consider(child)
                } else if root.includeSubfolders, child.lastPathComponent != "Utilities",
                          (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    for grandchild in children(of: child) where grandchild.pathExtension.lowercased() == "app" {
                        consider(grandchild)
                    }
                }
            }
        }
        return result.sorted {
            let a = $0.name.lowercased(), b = $1.name.lowercased()
            return a != b ? a < b : $0.url.path < $1.url.path
        }
    }

    /// Reads CFBundleIdentifier from the bundle's Info.plist without creating (and
    /// permanently caching) a `Bundle` object.
    nonisolated static func bundleIdentifier(of appURL: URL) -> String? {
        let plist = appURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dictionary = object as? [String: Any],
              let identifier = dictionary["CFBundleIdentifier"] as? String, !identifier.isEmpty
        else { return nil }
        return identifier
    }
}
