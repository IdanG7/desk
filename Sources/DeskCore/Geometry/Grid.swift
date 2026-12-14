import CoreGraphics

/// Grid snapping and coordinate conversion for widget frames.
public enum Grid {
    public static func snap(_ value: CGFloat, to step: CGFloat) -> CGFloat {
        guard step > 0 else { return value }
        return (value / step).rounded() * step
    }

    /// Snaps the origin and size of `rect` to multiples of `step`, never below `minimumSize`.
    public static func snap(_ rect: CGRect, to step: CGFloat, minimumSize: CGSize = .zero) -> CGRect {
        guard step > 0 else { return rect }
        return CGRect(x: snap(rect.minX, to: step),
                      y: snap(rect.minY, to: step),
                      width: max(snap(rect.width, to: step), minimumSize.width),
                      height: max(snap(rect.height, to: step), minimumSize.height))
    }

    /// Constrains a size to `minimum` and, when given, `maximum`.
    public static func constrain(_ size: CGSize, minimum: CGSize, maximum: CGSize? = nil) -> CGSize {
        var width = max(size.width, minimum.width)
        var height = max(size.height, minimum.height)
        if let maximum {
            width = min(width, max(maximum.width, minimum.width))
            height = min(height, max(maximum.height, minimum.height))
        }
        return CGSize(width: width, height: height)
    }
}

/// Converts between the layout's display-relative, top-left-origin frames and
/// AppKit's global, bottom-left-origin screen frames.
public enum DisplayGeometry {
    /// `local` is relative to the top-left of `displayFrame`; result is in AppKit global coordinates.
    public static func global(fromLocal local: CGRect, displayFrame: CGRect) -> CGRect {
        CGRect(x: displayFrame.minX + local.minX,
               y: displayFrame.maxY - local.minY - local.height,
               width: local.width, height: local.height)
    }

    /// Inverse of `global(fromLocal:displayFrame:)`.
    public static func local(fromGlobal global: CGRect, displayFrame: CGRect) -> CGRect {
        CGRect(x: global.minX - displayFrame.minX,
               y: displayFrame.maxY - global.maxY,
               width: global.width, height: global.height)
    }
}
