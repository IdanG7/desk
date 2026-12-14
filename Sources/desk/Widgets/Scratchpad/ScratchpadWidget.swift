import AppKit
import DeskCore
import OSLog
import SwiftUI

private let log = Logger(subsystem: "desk", category: "scratchpad")

/// Plain-text note. The text lives in `<AppPaths.scratchpads>/<instanceID>.txt`, not in the layout.
///
/// Removal policy: removing the widget from the layout deliberately does NOT delete the note
/// file. Notes are user writing; an accidental removal (or a layout reset) must never destroy
/// them, and orphaned files are tiny. `removalWarning()` is therefore nil.
@MainActor
final class ScratchpadWidgetController: NSObject, WidgetController, NSTextViewDelegate {
    static let descriptor = WidgetDescriptor(
        typeID: "scratchpad",
        displayName: "Scratchpad",
        summary: "Plain-text notes, saved automatically",
        symbolName: "note.text",
        defaultSize: CGSize(width: 440, height: 220),
        minimumSize: CGSize(width: 160, height: 100),
        make: { ScratchpadWidgetController(context: $0) })

    private static let autosaveDelay: Duration = .milliseconds(800)

    private let context: WidgetContext
    private let store: ScratchpadStore
    private let scrollView = ScratchpadScrollView()
    private let textView = ScratchpadTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    private var config: ScratchpadConfig
    private var saveTask: Task<Void, Never>?
    private var isDirty = false
    /// False when the existing file could not be read; saving is then disabled so an
    /// unreadable note is never overwritten with an empty one.
    private var canSave = true

    var contentView: NSView { scrollView }
    var preferredFirstResponder: NSView? { textView }
    var hasOwnContextMenu: Bool { true }

    init(context: WidgetContext) {
        self.context = context
        store = ScratchpadStore(directory: context.services.paths.scratchpads)
        config = context.config(or: ScratchpadConfig())
        super.init()
        configureViews()
        do {
            textView.string = try store.load(context.instanceID)
        } catch {
            canSave = false
            textView.isEditable = false
            textView.string = "This note could not be read, so it is locked to protect the file on disk."
            log.error("scratchpad load failed: \(String(describing: type(of: error)), privacy: .public)")
        }
        textView.undoManager?.removeAllActions()
    }

    func stop() {
        saveTask?.cancel()
        saveTask = nil
        flush()
    }

    func makeSettingsView() -> AnyView? {
        AnyView(ScratchpadSettingsView(config: config) { [weak self] in self?.apply($0) })
    }

    // MARK: - Editing

    func textDidChange(_ notification: Notification) {
        guard canSave else { return }
        isDirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.autosaveDelay) } catch { return }
            self?.flush()
        }
    }

    /// Writes the text now if it has unsaved edits.
    private func flush() {
        guard isDirty, canSave else { return }
        do {
            try store.save(textView.string, for: context.instanceID)
            isDirty = false
        } catch {
            // Stays dirty so the next edit or stop() retries. Never log the text itself.
            log.error("scratchpad save failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    private func apply(_ new: ScratchpadConfig) {
        guard new != config else { return }
        config = new
        applyFont()
        context.updateConfig(new)
    }

    private func applyFont() {
        let size = config.fontSize
        let font = config.monospaced
            ? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
            : NSFont.systemFont(ofSize: size)
        textView.font = font
        textView.typingAttributes = [.font: font, .foregroundColor: Self.textColor]
    }

    private static let textColor = NSColor(white: 0.92, alpha: 1)

    private func configureViews() {
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.appearance = NSAppearance(named: .darkAqua)
        scrollView.usesPredominantAxisScrolling = false

        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 200, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 8, height: 8)

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = false
        textView.textColor = Self.textColor
        textView.insertionPointColor = .white
        textView.delegate = self
        applyFont()

        scrollView.documentView = textView
    }
}

/// Accepts the click that activates the panel so the first click places the caret.
final class ScratchpadScrollView: NSScrollView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Keep the text view at least as tall as the visible area. Otherwise a short note
    /// leaves most of the widget as bare clip view, and clicks there focus nothing.
    override func tile() {
        super.tile()
        guard let textView = documentView as? NSTextView else { return }
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        if textView.frame.height < contentSize.height {
            textView.setFrameSize(NSSize(width: textView.frame.width, height: contentSize.height))
        }
    }
}

final class ScratchpadTextView: NSTextView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ScratchpadSettingsView: View {
    @State var config: ScratchpadConfig
    let onChange: (ScratchpadConfig) -> Void

    init(config: ScratchpadConfig, onChange: @escaping (ScratchpadConfig) -> Void) {
        _config = State(initialValue: config)
        self.onChange = onChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Stepper(value: $config.fontSize, in: ScratchpadConfig.fontSizeRange, step: 1) {
                Text("Text size: \(Int(config.fontSize)) pt").font(.system(size: 12))
            }
            Toggle("Monospaced font", isOn: $config.monospaced)
                .font(.system(size: 12))
        }
        .onChange(of: config) { _, value in onChange(value) }
    }
}
