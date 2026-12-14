import CoreGraphics

/// Pure frame arithmetic for placing widget panels on a display.
/// All rectangles are in AppKit global screen coordinates (origin bottom-left, points).
public enum Placement {
    /// Returns `frame` adjusted so it lies entirely inside `bounds`.
    /// The size is preserved unless it exceeds `bounds`, in which case it is reduced to fit.
    public static func clamp(_ frame: CGRect, to bounds: CGRect) -> CGRect {
        guard !bounds.isEmpty else { return frame }
        var result = frame.standardized
        result.size.width = min(result.width, bounds.width)
        result.size.height = min(result.height, bounds.height)
        result.origin.x = min(max(result.minX, bounds.minX), bounds.maxX - result.width)
        result.origin.y = min(max(result.minY, bounds.minY), bounds.maxY - result.height)
        return result
    }

    /// A frame of `size` centred in `bounds`, reduced to fit if necessary.
    /// The origin is rounded to whole points: AppKit snaps fractional window frames
    /// outward, which would silently grow the window.
    public static func centered(size: CGSize, in bounds: CGRect) -> CGRect {
        let origin = CGPoint(x: (bounds.midX - size.width / 2).rounded(.down),
                             y: (bounds.midY - size.height / 2).rounded(.down))
        return clamp(CGRect(origin: origin, size: size), to: bounds)
    }
}
