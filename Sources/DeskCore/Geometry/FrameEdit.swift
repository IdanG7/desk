import CoreGraphics

/// Which part of a widget the pointer grabbed in edit mode.
public struct EditRegion: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let left = EditRegion(rawValue: 1 << 0)
    public static let right = EditRegion(rawValue: 1 << 1)
    public static let top = EditRegion(rawValue: 1 << 2)
    public static let bottom = EditRegion(rawValue: 1 << 3)
    /// No edges: the whole frame moves.
    public static let move: EditRegion = []

    /// Hit-tests `point` (top-left origin, inside a frame of `size`) against `margin`-wide edge bands.
    public static func hitTest(point: CGPoint, size: CGSize, margin: CGFloat) -> EditRegion {
        var region: EditRegion = []
        if point.x <= margin { region.insert(.left) } else if point.x >= size.width - margin { region.insert(.right) }
        if point.y <= margin { region.insert(.top) } else if point.y >= size.height - margin { region.insert(.bottom) }
        return region
    }
}

/// Pure move/resize arithmetic. Frames use a top-left origin with y growing downwards.
public enum FrameEdit {
    /// Applies a pointer translation to `start`.
    /// - Parameters:
    ///   - grid: snap step for the edges that move, or nil for free positioning.
    public static func apply(to start: CGRect, translation: CGSize, region: EditRegion,
                             minimum: CGSize, maximum: CGSize? = nil, grid: CGFloat? = nil) -> CGRect {
        func snap(_ value: CGFloat) -> CGFloat { grid.map { Grid.snap(value, to: $0) } ?? value }

        if region == .move {
            return CGRect(x: snap(start.minX + translation.width), y: snap(start.minY + translation.height),
                          width: start.width, height: start.height)
        }

        var left = start.minX, right = start.maxX, top = start.minY, bottom = start.maxY
        let maxWidth = max(maximum?.width ?? .greatestFiniteMagnitude, minimum.width)
        let maxHeight = max(maximum?.height ?? .greatestFiniteMagnitude, minimum.height)

        if region.contains(.left) {
            left = snap(left + translation.width)
            left = min(max(left, right - maxWidth), right - minimum.width)
        } else if region.contains(.right) {
            right = snap(right + translation.width)
            right = max(min(right, left + maxWidth), left + minimum.width)
        }
        if region.contains(.top) {
            top = snap(top + translation.height)
            top = min(max(top, bottom - maxHeight), bottom - minimum.height)
        } else if region.contains(.bottom) {
            bottom = snap(bottom + translation.height)
            bottom = max(min(bottom, top + maxHeight), top + minimum.height)
        }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}
