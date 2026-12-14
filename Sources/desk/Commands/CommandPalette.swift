import AppKit
import DeskCore
import Observation
import SwiftUI

/// What the palette list shows.
@MainActor @Observable
final class PaletteModel {
    var results: [CommandItem] = []
    var selectedIndex = 0

    var selected: CommandItem? { results.indices.contains(selectedIndex) ? results[selectedIndex] : nil }

    func moveSelection(by offset: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + offset, 0), results.count - 1)
    }
}

/// Owns the palette window and the global shortcut that toggles it.
///
/// Focus: desk is an `.accessory` app, so opening activates desk explicitly and makes
/// the search field first responder. The application that was frontmost before is
/// remembered and re-activated on close, unless the performed command brings something
/// forward itself (`CommandActivation.handledByCommand`) or a desk window became key.
/// Commands run only on Return or click, never on highlight.
@MainActor
final class CommandPaletteController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    static let width: CGFloat = 620
    static let rowHeight: CGFloat = 36
    static let maxVisibleRows = 8
    static let searchHeight: CGFloat = 50
    static let listPadding: CGFloat = 6

    private unowned let center: CommandCenter
    private let model = PaletteModel()
    private let matcher = FuzzyMatcher()
    private var hotKeyRegistration: GlobalHotKey?
    private(set) var hotKey: HotKeyCombination?

    private var panel: PalettePanel?
    private var searchField: NSTextField?
    private var allItems: [CommandItem] = []
    private var recents: [String] = []
    private var previousApp: NSRunningApplication?
    private weak var previousKeyWindow: NSWindow?
    private var isClosing = false
    private var refreshTask: Task<Void, Never>?

    init(center: CommandCenter) {
        self.center = center
    }

    // MARK: - Hot key

    func start(hotKey: HotKeyCombination) -> Bool {
        let registration = hotKeyRegistration ?? GlobalHotKey { [weak self] in self?.toggle() }
        hotKeyRegistration = registration
        do {
            try registration.register(hotKey)
            self.hotKey = hotKey
            return true
        } catch {
            return false
        }
    }

    func updateHotKey(_ hotKey: HotKeyCombination) -> Bool {
        // GlobalHotKey keeps the previous combination active when the new one fails.
        start(hotKey: hotKey)
    }

    func stop() {
        hotKeyRegistration?.unregister()
        hotKeyRegistration = nil
        hotKey = nil
        close(restoringFocus: false)
    }

    // MARK: - Showing and closing

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        if isVisible { close(restoringFocus: true) } else { show() }
    }

    func show() {
        let panel = self.panel ?? makePanel()
        if panel.isVisible {
            focus(panel)
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
        previousKeyWindow = NSApp.keyWindow

        searchField?.stringValue = ""
        reloadItems()
        filter(keepingSelection: false)
        place(panel, on: Self.screenUnderPointer())

        // Stale-while-revalidate: show the cached application list now, refresh behind it.
        if let refresh = center.applications.refresh() {
            refreshTask?.cancel()
            refreshTask = Task { [weak self] in
                await refresh.value
                guard let self, !Task.isCancelled, self.isVisible else { return }
                self.reloadItems()
                self.filter(keepingSelection: true)
            }
        }
        focus(panel)
    }

    private func focus(_ panel: PalettePanel) {
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        if let searchField { panel.makeFirstResponder(searchField) }
    }

    private func close(restoringFocus: Bool) {
        guard let panel, panel.isVisible, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        refreshTask?.cancel()
        refreshTask = nil
        panel.orderOut(nil)
        if restoringFocus { restoreFocus() }
        previousApp = nil
    }

    private func restoreFocus() {
        if let previousApp, !previousApp.isTerminated {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        } else if let previousKeyWindow, previousKeyWindow.isVisible {
            previousKeyWindow.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Results

    private func reloadItems() {
        allItems = center.items()
        recents = center.recentIDs
    }

    private func filter(keepingSelection: Bool) {
        let selectedID = keepingSelection ? model.selected?.id : nil
        model.results = matcher.rank(allItems, query: searchField?.stringValue ?? "", recents: recents)
        model.selectedIndex = selectedID.flatMap { id in model.results.firstIndex { $0.id == id } } ?? 0
        if let panel { resize(panel) }
    }

    private func performSelection(at index: Int? = nil) {
        if let index { model.selectedIndex = index }
        guard let item = model.selected else {
            NSSound.beep()
            return
        }
        let activation = center.entry(id: item.id)?.activation ?? .restorePreviousApp
        let previous = previousApp
        let previousKey = previousKeyWindow
        // Close first so windows and alerts the command opens are not behind the palette.
        close(restoringFocus: false)
        let performed = center.perform(id: item.id)
        guard !performed || activation == .restorePreviousApp else { return }
        // Nothing of desk's took focus (an alert or window would be key): hand focus back.
        guard NSApp.keyWindow == nil || NSApp.keyWindow === previousKey else { return }
        previousApp = previous
        previousKeyWindow = previousKey
        restoreFocus()
        previousApp = nil
    }

    private func icon(for item: CommandItem) -> NSImage? {
        guard let url = center.entry(id: item.id)?.iconURL else { return nil }
        return center.applications.icon(for: url)
    }

    // MARK: - Window

    private func makePanel() -> PalettePanel {
        let panel = PalettePanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 200))
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close(restoringFocus: true) }

        let field = PaletteSearchField()
        field.delegate = self
        let results = FirstMouseHostingView.fixed(PaletteResultsView(
            model: model,
            icon: { [weak self] in self?.icon(for: $0) },
            perform: { [weak self] in self?.performSelection(at: $0) }))
        panel.contentView = PaletteContentView(searchField: field, results: results)
        panel.initialFirstResponder = field
        self.panel = panel
        searchField = field
        return panel
    }

    private var listHeight: CGFloat {
        let rows = min(max(model.results.count, 1), Self.maxVisibleRows)
        return CGFloat(rows) * Self.rowHeight + Self.listPadding * 2
    }

    private func resize(_ panel: NSPanel) {
        let height = Self.searchHeight + 1 + listHeight
        var frame = panel.frame
        guard frame.height != height else { return }
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
    }

    private func place(_ panel: NSPanel, on screen: NSScreen?) {
        guard let visible = screen?.visibleFrame else { return }
        let height = Self.searchHeight + 1 + listHeight
        let top = visible.maxY - (visible.height * 0.2).rounded()
        panel.setFrame(NSRect(x: (visible.midX - Self.width / 2).rounded(), y: top - height,
                              width: Self.width, height: height), display: true)
    }

    private static func screenUnderPointer() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) } ?? NSScreen.main
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // Clicking outside or switching apps: whatever took focus keeps it.
        close(restoringFocus: false)
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) {
        filter(keepingSelection: false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        // ↑/↓ and the standard Emacs bindings ⌃P/⌃N map to these.
        case #selector(NSResponder.moveUp(_:)): model.moveSelection(by: -1)
        case #selector(NSResponder.moveDown(_:)): model.moveSelection(by: 1)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)):
            model.moveSelection(by: -Self.maxVisibleRows)
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)):
            model.moveSelection(by: Self.maxVisibleRows)
        case #selector(NSResponder.insertNewline(_:)): performSelection()
        case #selector(NSResponder.cancelOperation(_:)): close(restoringFocus: true)
        default: return false
        }
        return true
    }
}

/// Borderless floating panel that can become key although it has no title bar.
final class PalettePanel: NSPanel {
    var onCancel: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .fullSizeContentView],
                   backing: .buffered, defer: true)
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    /// See `MenuRoutingWindow`: lets ⌘V / ⌘A / ⌘C work in the search field.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        return NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false
    }
}

/// Search field without bezel or focus ring.
private final class PaletteSearchField: NSTextField {
    init() {
        super.init(frame: .zero)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 17, weight: .regular)
        textColor = .labelColor
        placeholderString = "Search commands and applications"
        cell?.usesSingleLineMode = true
        cell?.wraps = false
        cell?.isScrollable = true
        setAccessibilityLabel("Search commands")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Translucent rounded surface: search row, hairline, results.
private final class PaletteContentView: NSView {
    static let cornerRadius: CGFloat = 12
    private let surface = NSVisualEffectView()
    private let border = NSView()
    private let glass = NSImageView()
    private let separator = NSView()
    private let searchField: NSTextField
    private let results: NSView

    init(searchField: NSTextField, results: NSView) {
        self.searchField = searchField
        self.results = results
        super.init(frame: .zero)
        surface.material = .hudWindow
        surface.blendingMode = .behindWindow
        surface.state = .active
        surface.maskImage = Self.roundedMask(radius: Self.cornerRadius)

        border.wantsLayer = true
        border.layer?.cornerRadius = Self.cornerRadius
        border.layer?.borderWidth = 0.5
        border.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor

        glass.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        glass.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        glass.contentTintColor = .secondaryLabelColor

        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor

        for view in [surface, glass, searchField, separator, results, border] { addSubview(view) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let search = CommandPaletteController.searchHeight
        surface.frame = bounds
        border.frame = bounds
        glass.frame = NSRect(x: 16, y: (search - 20) / 2, width: 20, height: 20)
        let fieldHeight = searchField.intrinsicContentSize.height
        searchField.frame = NSRect(x: 44, y: ((search - fieldHeight) / 2).rounded(),
                                   width: bounds.width - 60, height: fieldHeight)
        separator.frame = NSRect(x: 0, y: search, width: bounds.width, height: 1)
        results.frame = NSRect(x: 0, y: search + 1, width: bounds.width, height: max(bounds.height - search - 1, 0))
    }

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

private struct PaletteResultsView: View {
    let model: PaletteModel
    let icon: (CommandItem) -> NSImage?
    let perform: (Int) -> Void

    var body: some View {
        Group {
            if model.results.isEmpty {
                Text("No matching commands")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(model.results.enumerated()), id: \.element.id) { index, item in
                                PaletteRow(item: item, isSelected: index == model.selectedIndex, icon: icon)
                                    .id(item.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { perform(index) }
                            }
                        }
                        .padding(CommandPaletteController.listPadding)
                    }
                    .scrollIndicators(.automatic)
                    .onChange(of: model.selectedIndex) { _, index in
                        guard model.results.indices.contains(index) else { return }
                        proxy.scrollTo(model.results[index].id)
                    }
                    .onChange(of: model.results.first?.id) { _, first in
                        if let first { proxy.scrollTo(first, anchor: .top) }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct PaletteRow: View {
    let item: CommandItem
    let isSelected: Bool
    let icon: (CommandItem) -> NSImage?

    var body: some View {
        HStack(spacing: 10) {
            iconView.frame(width: 20, height: 20)
            Text(item.title)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .layoutPriority(1)
            if let subtitle = item.subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(item.category.displayName)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10)
        .frame(height: CommandPaletteController.rowHeight)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isSelected ? 0.09 : 0)))
    }

    @ViewBuilder private var iconView: some View {
        if let image = icon(item) {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: item.symbolName ?? "command")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
    }
}
