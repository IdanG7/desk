import Foundation

/// Persisted configuration of a scratchpad widget.
public struct ScratchpadConfig: Codable, Equatable, Sendable {
    public static let fontSizeRange: ClosedRange<Double> = 9...32
    public static let defaultFontSize: Double = 13

    public var fontSize: Double = ScratchpadConfig.defaultFontSize
    public var monospaced = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let size = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? Self.defaultFontSize
        fontSize = min(max(size, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound)
        monospaced = try c.decodeIfPresent(Bool.self, forKey: .monospaced) ?? false
    }
}

/// One UTF-8 text file per scratchpad instance, `<directory>/<instanceID>.txt`.
/// The text lives outside the layout JSON so it survives layout resets and is easy to back up.
public struct ScratchpadStore: Sendable {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public func url(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".txt")
    }

    /// The note's text. A note that was never saved is an empty note; other read errors throw.
    public func load(_ id: UUID) throws -> String {
        let url = url(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else { throw StoreError.notUTF8 }
        return text
    }

    /// Writes atomically (temporary file + rename), creating the directory if needed.
    public func save(_ text: String, for id: UUID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url(for: id), options: .atomic)
    }

    public enum StoreError: Error { case notUTF8 }
}
