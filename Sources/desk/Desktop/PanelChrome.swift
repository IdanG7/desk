import AppKit
import SwiftUI

/// Hosting view that delivers the first click to its content even when desk is not
/// the active application. Without this the first click only focuses the window.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A hosting view sized by its panel, never the other way round.
    static func fixed(_ rootView: Content) -> FirstMouseHostingView<Content> {
        let view = FirstMouseHostingView(rootView: rootView)
        view.sizingOptions = []
        return view
    }
}

/// The translucent rounded surface behind a widget.
final class PanelSurfaceView: NSVisualEffectView {
    static let cornerRadius: CGFloat = 10

    init() {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        // `.active` keeps the surface from greying out whenever desk is not frontmost,
        // which for a desktop layer is nearly always.
        state = .active
        maskImage = Self.roundedMask(radius: Self.cornerRadius)
    }

    func setCornerRadius(_ radius: CGFloat) {
        maskImage = Self.roundedMask(radius: radius)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
