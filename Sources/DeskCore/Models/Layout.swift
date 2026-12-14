import CoreGraphics
import Foundation

/// One widget placed on the desktop.
public struct WidgetInstance: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// Stable widget type identifier, e.g. "terminal". Unknown types are preserved
    /// on disk but not instantiated.
    public var type: String
    /// Frame relative to the display's full frame, origin at the **top-left**, in points.
    /// Top-left because that is what stays put when the Dock or resolution changes.
    public var frame: CGRect
    /// `CGDisplayCreateUUIDFromDisplayID` of the display, or nil for the primary display.
    public var displayUUID: String?
    /// Opacity of the widget's background surface, 0…1. Content stays opaque.
    public var backgroundOpacity: Double
    public var isVisible: Bool
    /// Widget-specific configuration, owned and interpreted by the widget type.
    public var config: JSONValue

    public init(id: UUID = UUID(), type: String, frame: CGRect, displayUUID: String? = nil,
                backgroundOpacity: Double = 1, isVisible: Bool = true, config: JSONValue = .object([:])) {
        self.id = id
        self.type = type
        self.frame = frame
        self.displayUUID = displayUUID
        self.backgroundOpacity = backgroundOpacity
        self.isVisible = isVisible
        self.config = config
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        type = try c.decode(String.self, forKey: .type)
        frame = try c.decode(CGRect.self, forKey: .frame)
        displayUUID = try c.decodeIfPresent(String.self, forKey: .displayUUID)
        backgroundOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? 1
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        config = try c.decodeIfPresent(JSONValue.self, forKey: .config) ?? .object([:])
    }
}

/// A named arrangement of widgets. One layout file per profile.
public struct DeskLayout: Codable, Equatable, Sendable, VersionedDocument {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var name: String
    public var widgets: [WidgetInstance]
    public var snapToGrid: Bool
    public var gridSize: Double

    public init(name: String = "default", widgets: [WidgetInstance] = [],
                snapToGrid: Bool = true, gridSize: Double = 10) {
        self.schemaVersion = Self.currentSchemaVersion
        self.name = name
        self.widgets = widgets
        self.snapToGrid = snapToGrid
        self.gridSize = gridSize
    }

    /// Returns a copy with values forced into sane ranges. Applied after loading, because
    /// a hand-edited or damaged file must never produce an unusable desktop.
    public func validated(minimumSize: CGSize = CGSize(width: 80, height: 40)) -> DeskLayout {
        var copy = self
        copy.gridSize = gridSize.isFinite ? min(max(gridSize, 2), 200) : 10
        var seen = Set<UUID>()
        copy.widgets = widgets.compactMap { widget in
            guard seen.insert(widget.id).inserted else { return nil }
            var w = widget
            let f = w.frame
            guard f.origin.x.isFinite, f.origin.y.isFinite, f.width.isFinite, f.height.isFinite else { return nil }
            w.frame = CGRect(x: f.minX, y: f.minY,
                             width: max(f.width, minimumSize.width), height: max(f.height, minimumSize.height))
            w.backgroundOpacity = w.backgroundOpacity.isFinite ? min(max(w.backgroundOpacity, 0), 1) : 1
            return w
        }
        return copy
    }
}
