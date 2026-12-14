import AppKit
import DeskCore

/// The content view of a widget's panel: background surface, widget content and,
/// in edit mode, an overlay that intercepts all mouse input for move/resize.
final class WidgetContainerView: NSView {
    let surface = PanelSurfaceView()
    let overlay = EditOverlayView()
    private let content: NSView
    private let tint = PassthroughView()
    private let border = PassthroughView()

    init(content: NSView) {
        self.content = content
        super.init(frame: .zero)
        tint.wantsLayer = true
        border.wantsLayer = true
        for view in [surface, tint, content, border, overlay] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        overlay.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var backgroundOpacity: Double = 1 {
        didSet {
            surface.alphaValue = backgroundOpacity
            surface.isHidden = backgroundOpacity <= 0.001
            tint.alphaValue = backgroundOpacity
        }
    }

    /// The shared frame look. The border is drawn above the content so web pages and
    /// the terminal cannot cover it.
    var theme = WidgetTheme() {
        didSet { applyTheme() }
    }

    private func applyTheme() {
        let radius = CGFloat(theme.cornerRadius)
        surface.setCornerRadius(radius)
        tint.layer?.cornerRadius = radius
        tint.layer?.backgroundColor = NSColor(theme.tintColor, alpha: theme.tintOpacity).cgColor
        border.layer?.cornerRadius = radius
        border.layer?.borderWidth = CGFloat(theme.borderWidth)
        border.layer?.borderColor = NSColor(theme.borderColor, alpha: theme.borderOpacity).cgColor
    }

    var isEditing: Bool = false {
        didSet { overlay.isHidden = !isEditing }
    }
}

/// Decoration that never takes mouse input.
private final class PassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

extension NSColor {
    convenience init(_ color: HexColor, alpha: Double = 1) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }
}

/// Edit-mode overlay. While visible it sits above the widget content, so drags and
/// clicks never reach the terminal or other controls underneath.
final class EditOverlayView: NSView {
    static let edgeMargin: CGFloat = 8

    var title: String = "" { didSet { titleLabel.stringValue = title } }
    /// Called during a drag with the pointer translation since mouse-down (points, y down).
    var onDrag: ((_ region: EditRegion, _ translation: CGSize) -> Void)?
    var onDragBegan: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onRemove: (() -> Void)?
    var onSettings: (() -> Void)?

    private let titleLabel = NSTextField(labelWithString: "")
    private let removeButton = NSButton()
    private(set) var settingsButton = NSButton()
    private var dragRegion: EditRegion?
    private var dragOrigin = NSPoint.zero

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = PanelSurfaceView.cornerRadius
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor
        layer?.borderWidth = 1.5

        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = .white
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        configure(removeButton, symbol: "xmark.circle.fill", tooltip: "Remove widget", action: #selector(removeClicked))
        configure(settingsButton, symbol: "gearshape.fill", tooltip: "Widget settings", action: #selector(settingsClicked))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        let button = NSSize(width: 22, height: 22)
        removeButton.frame = NSRect(x: 8, y: 8, width: button.width, height: button.height)
        settingsButton.frame = NSRect(x: bounds.width - button.width - 8, y: 8, width: button.width, height: button.height)
        titleLabel.frame = NSRect(x: 36, y: bounds.midY - 9, width: max(bounds.width - 72, 0), height: 18)
    }

    override func resetCursorRects() {
        let m = Self.edgeMargin
        let w = bounds.width, h = bounds.height
        guard w > 3 * m, h > 3 * m else { return }
        addCursorRect(NSRect(x: m, y: m, width: w - 2 * m, height: h - 2 * m), cursor: .openHand)
        addCursorRect(NSRect(x: 0, y: m, width: m, height: h - 2 * m), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: w - m, y: m, width: m, height: h - 2 * m), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: m, y: 0, width: w - 2 * m, height: m), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: m, y: h - m, width: w - 2 * m, height: m), cursor: .resizeUpDown)
        for corner in [NSRect(x: 0, y: 0, width: m, height: m), NSRect(x: w - m, y: 0, width: m, height: m),
                       NSRect(x: 0, y: h - m, width: m, height: m), NSRect(x: w - m, y: h - m, width: m, height: m)] {
            addCursorRect(corner, cursor: .crosshair)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        dragRegion = EditRegion.hitTest(point: point, size: bounds.size, margin: Self.edgeMargin)
        // Screen coordinates: the window itself moves during the drag, so window-relative
        // locations would feed back into the translation.
        dragOrigin = NSEvent.mouseLocation
        onDragBegan?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragRegion else { return }
        let now = NSEvent.mouseLocation
        // AppKit screen y grows upwards; layout frames use y down.
        onDrag?(dragRegion, CGSize(width: now.x - dragOrigin.x, height: dragOrigin.y - now.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard dragRegion != nil else { return }
        dragRegion = nil
        onDragEnded?()
    }

    private func configure(_ button: NSButton, symbol: String, tooltip: String, action: Selector) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        button.imageScaling = .scaleProportionallyUpOrDown
        button.isBordered = false
        button.contentTintColor = .white
        button.toolTip = tooltip
        button.target = self
        button.action = action
        addSubview(button)
    }

    @objc private func removeClicked() { onRemove?() }
    @objc private func settingsClicked() { onSettings?() }
}
