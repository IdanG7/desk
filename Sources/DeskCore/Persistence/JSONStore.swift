import Foundation

/// A persisted document that carries a schema version.
public protocol VersionedDocument: Codable {
    static var currentSchemaVersion: Int { get }
    var schemaVersion: Int { get set }
    /// Upgrades raw JSON written by an older schema to the current one.
    /// The default implementation decodes it unchanged.
    static func migrate(_ data: Data, from version: Int) throws -> Self
}

public extension VersionedDocument {
    static func migrate(_ data: Data, from version: Int) throws -> Self {
        var value = try JSONDecoder().decode(Self.self, from: data)
        value.schemaVersion = currentSchemaVersion
        return value
    }
}

/// Where desk keeps its data. Injectable so tests never touch the real directory.
public struct AppPaths: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    /// `~/Library/Application Support/desk`, or `$DESK_DATA_DIR` when set (development).
    public static func standard(environment: [String: String] = ProcessInfo.processInfo.environment) -> AppPaths {
        if let override = environment["DESK_DATA_DIR"], !override.isEmpty {
            return AppPaths(root: URL(fileURLWithPath: override, isDirectory: true))
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return AppPaths(root: base.appendingPathComponent("desk", isDirectory: true))
    }

    public var settings: URL { root.appendingPathComponent("settings.json") }
    public var devices: URL { root.appendingPathComponent("devices.json") }
    public var layouts: URL { root.appendingPathComponent("layouts", isDirectory: true) }
    public var scratchpads: URL { root.appendingPathComponent("scratchpads", isDirectory: true) }
    public var backups: URL { root.appendingPathComponent("backups", isDirectory: true) }

    public func layout(named name: String) -> URL {
        layouts.appendingPathComponent(Self.safeFileName(name) + ".json")
    }

    /// Reduces arbitrary text to a file-name-safe token (no separators, no traversal).
    public static func safeFileName(_ name: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let cleaned = String(name.map { allowed.contains($0) ? $0 : "-" }.prefix(64))
        return cleaned.isEmpty ? "untitled" : cleaned
    }
}

/// Outcome of loading a document.
public enum LoadOutcome: Equatable, Sendable {
    case loaded
    /// No file existed; defaults were used.
    case missing
    /// The file could not be used; it was moved to `backup` and defaults were used.
    case recovered(backup: URL?, reason: String)
}

/// Versioned JSON documents with atomic writes and corruption recovery.
public enum JSONStore {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    /// Loads `T` from `url`. Never throws: an unreadable, malformed or too-new file is
    /// preserved in `backups` and `defaultValue` is returned instead.
    public static func load<T: VersionedDocument>(
        _ type: T.Type = T.self, from url: URL, backups: URL, default defaultValue: @autoclosure () -> T
    ) -> (value: T, outcome: LoadOutcome) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return (defaultValue(), .missing)
        }
        do {
            let data = try Data(contentsOf: url)
            let version = try JSONDecoder().decode(VersionProbe.self, from: data).schemaVersion ?? 0
            if version > T.currentSchemaVersion {
                throw StoreError.newerSchema(found: version, supported: T.currentSchemaVersion)
            }
            if version < T.currentSchemaVersion {
                return (try T.migrate(data, from: version), .loaded)
            }
            return (try JSONDecoder().decode(T.self, from: data), .loaded)
        } catch {
            let backup = preserve(url, in: backups)
            return (defaultValue(), .recovered(backup: backup, reason: String(describing: error)))
        }
    }

    /// Writes atomically (temporary file + rename), creating parent directories.
    public static func save<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try encoder().encode(value)
        try data.write(to: url, options: .atomic)
    }

    /// Moves an unusable file into `backups` so the user can inspect or restore it.
    @discardableResult
    static func preserve(_ url: URL, in backups: URL) -> URL? {
        let stamp = Int(Date().timeIntervalSince1970)
        let name = "\(url.deletingPathExtension().lastPathComponent).corrupt-\(stamp)-\(UUID().uuidString.prefix(8)).json"
        let destination = backups.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        } catch {
            return nil
        }
    }

    private struct VersionProbe: Decodable { let schemaVersion: Int? }

    enum StoreError: Error, CustomStringConvertible {
        case newerSchema(found: Int, supported: Int)
        var description: String {
            switch self {
            case .newerSchema(let found, let supported):
                "file has schema version \(found); this build supports up to \(supported)"
            }
        }
    }
}
