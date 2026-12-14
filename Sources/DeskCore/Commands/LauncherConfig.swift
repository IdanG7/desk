import Foundation

/// An application pinned to a launcher widget. `path` is the bundle path when pinned;
/// `bundleID` lets the pin follow the app if it is moved or reinstalled elsewhere.
public struct PinnedApplication: Codable, Sendable, Hashable {
    public var path: String
    public var bundleID: String?

    public init(path: String, bundleID: String? = nil) {
        self.path = path
        self.bundleID = bundleID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID)
    }

    /// Same application: same standardized path, or same bundle identifier.
    public func refersToSameApplication(as other: PinnedApplication) -> Bool {
        if let a = bundleID, let b = other.bundleID, !a.isEmpty, a == b { return true }
        return Self.standardize(path) == Self.standardize(other.path)
    }

    /// Lexical normalisation: removes ".", "..", repeated and trailing slashes.
    /// Symlinks are deliberately not resolved (no filesystem access here).
    static func standardize(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch part {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(part)
            }
        }
        return (path.hasPrefix("/") ? "/" : "") + parts.joined(separator: "/")
    }
}

/// Configuration of a launcher widget instance. Lives in DeskCore so it is unit-tested.
public struct LauncherConfig: Codable, Sendable, Equatable {
    public static let iconSizeRange: ClosedRange<Double> = 24...72
    public static let defaultIconSize: Double = 40

    public var pinned: [PinnedApplication]
    public var iconSize: Double { didSet { iconSize = Self.clampIconSize(iconSize) } }
    public var showLabels: Bool

    public init(pinned: [PinnedApplication] = [], iconSize: Double = LauncherConfig.defaultIconSize,
                showLabels: Bool = true) {
        self.pinned = pinned
        self.iconSize = Self.clampIconSize(iconSize)
        self.showLabels = showLabels
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let pinned = try c.decodeIfPresent([PinnedApplication].self, forKey: .pinned) ?? []
        self.init(pinned: pinned.filter { !$0.path.isEmpty },
                  iconSize: try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? Self.defaultIconSize,
                  showLabels: try c.decodeIfPresent(Bool.self, forKey: .showLabels) ?? true)
    }

    private enum CodingKeys: String, CodingKey { case pinned, iconSize, showLabels }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(iconSize, forKey: .iconSize)
        try c.encode(showLabels, forKey: .showLabels)
    }

    static func clampIconSize(_ value: Double) -> Double {
        guard value.isFinite else { return defaultIconSize }
        return min(max(value, iconSizeRange.lowerBound), iconSizeRange.upperBound)
    }

    // MARK: - Editing

    /// Inserts applications that are not pinned yet at `index` (default: the end).
    /// Returns how many were added.
    @discardableResult
    public mutating func add(_ apps: [PinnedApplication], at index: Int? = nil) -> Int {
        var position = min(max(index ?? pinned.count, 0), pinned.count)
        var added = 0
        for app in apps where !app.path.isEmpty {
            guard !pinned.contains(where: { $0.refersToSameApplication(as: app) }) else { continue }
            pinned.insert(app, at: position)
            position += 1
            added += 1
        }
        return added
    }

    public mutating func remove(at index: Int) {
        guard pinned.indices.contains(index) else { return }
        pinned.remove(at: index)
    }

    /// Moves the pin at `source` so it ends up at position `destination` of the result.
    public mutating func move(from source: Int, to destination: Int) {
        guard pinned.indices.contains(source) else { return }
        let target = min(max(destination, 0), pinned.count - 1)
        guard target != source else { return }
        let item = pinned.remove(at: source)
        pinned.insert(item, at: target)
    }

    /// Records that a pin was found at a new location (re-resolved by bundle identifier).
    public mutating func updatePath(at index: Int, to path: String) {
        guard pinned.indices.contains(index), !path.isEmpty else { return }
        pinned[index].path = path
    }
}
