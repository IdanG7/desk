import Foundation

/// Most-recently-used command ids, newest first, bounded. Stored at
/// `<AppPaths.root>/recent-commands.json`.
public struct RecentCommands: VersionedDocument, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let defaultCapacity = 20

    public var schemaVersion: Int
    public private(set) var ids: [String]
    public private(set) var capacity: Int

    public init(ids: [String] = [], capacity: Int = RecentCommands.defaultCapacity) {
        schemaVersion = Self.currentSchemaVersion
        self.capacity = max(1, capacity)
        self.ids = []
        for id in ids.reversed() { record(id) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let capacity = max(1, try c.decodeIfPresent(Int.self, forKey: .capacity) ?? Self.defaultCapacity)
        let ids = try c.decodeIfPresent([String].self, forKey: .ids) ?? []
        self.init(ids: ids, capacity: capacity)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, ids, capacity }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(ids, forKey: .ids)
        try c.encode(capacity, forKey: .capacity)
    }

    /// Moves `id` to the front, dropping the oldest entry beyond capacity.
    public mutating func record(_ id: String) {
        guard !id.isEmpty else { return }
        ids.removeAll { $0 == id }
        ids.insert(id, at: 0)
        if ids.count > capacity { ids.removeLast(ids.count - capacity) }
    }

    public mutating func remove(_ id: String) {
        ids.removeAll { $0 == id }
    }
}
