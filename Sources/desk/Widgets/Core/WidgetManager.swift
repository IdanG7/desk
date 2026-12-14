import AppKit
import DeskCore
import Observation
import SwiftUI

/// One widget on the desktop: its panel, container view and controller.
@MainActor
final class WidgetHost {
    let instanceID: UUID
    let descriptor: WidgetDescriptor
    let panel: DesktopPanel
    let container: WidgetContainerView
    let controller: WidgetController
    /// Layout frame at the start of an edit-mode drag.
    var dragStartFrame: CGRect?

    init(instanceID: UUID, descriptor: WidgetDescriptor, panel: DesktopPanel,
         container: WidgetContainerView, controller: WidgetController) {
        self.instanceID = instanceID
        self.descriptor = descriptor
        self.panel = panel
        self.container = container
        self.controller = controller
    }
}

/// Owns the layout: which widgets exist, where they are, edit mode and persistence.
@MainActor @Observable
final class WidgetManager {
    @ObservationIgnored let registry: WidgetRegistry
    @ObservationIgnored private let engine: DesktopEngine
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private var hosts: [UUID: WidgetHost] = [:]
    /// Supplies the right-click menu for a widget (set by the app delegate).
    @ObservationIgnored var contextMenu: ((UUID) -> NSMenu?)?
    /// Frame look shared by all widgets (from settings).
    @ObservationIgnored var theme = WidgetTheme() {
        didSet { hosts.values.forEach { $0.container.theme = theme } }
    }
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var toolbarPanel: DesktopPanel?
    @ObservationIgnored private var settingsPopover: NSPopover?
    @ObservationIgnored private let layoutName = "default"

    private(set) var layout = DeskLayout()
    private(set) var isEditing = false

    var snapToGrid: Bool {
        get { layout.snapToGrid }
        set { layout.snapToGrid = newValue; saveSoon() }
    }

    init(registry: WidgetRegistry, engine: DesktopEngine, services: AppServices) {
        self.registry = registry
        self.engine = engine
        self.services = services
        engine.onRelayout = { [weak self] in self?.placeAll() }
    }

    // MARK: - Loading and saving

    func load() {
        let url = services.paths.layout(named: layoutName)
        let (loaded, outcome) = JSONStore.load(DeskLayout.self, from: url, backups: services.paths.backups,
                                               default: DeskLayout(name: self.layoutName))
        switch outcome {
        case .loaded:
            layout = loaded.validated()
        case .missing:
            layout = makeDefaultLayout()
            saveNow()
        case .recovered(let backup, let reason):
            Log.persistence.error("layout unusable (\(reason, privacy: .public)); preserved at \(backup?.path ?? "nowhere", privacy: .public)")
            layout = makeDefaultLayout()
            saveNow()
        }
        for instance in layout.widgets { instantiate(instance) }
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        do {
            try JSONStore.save(layout, to: services.paths.layout(named: layoutName))
        } catch {
            Log.persistence.error("failed to save layout: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func saveSoon() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Stops every widget and persists the layout. Called once at termination.
    func shutdown() {
        setEditing(false)
        for host in hosts.values { host.controller.stop() }
        saveNow()
    }

    // MARK: - Queries

    func instance(_ id: UUID) -> WidgetInstance? {
        layout.widgets.first { $0.id == id }
    }

    func controllers<T>(ofType type: T.Type) -> [T] {
        layout.widgets.compactMap { hosts[$0.id]?.controller as? T }
    }

    // MARK: - Mutations

    func updateConfig<T: Encodable>(of id: UUID, to value: T) {
        guard let index = layout.widgets.firstIndex(where: { $0.id == id }),
              let encoded = try? JSONValue(encoding: value) else { return }
        layout.widgets[index].config = encoded
        saveSoon()
    }

    func setBackgroundOpacity(_ opacity: Double, of id: UUID) {
        guard let index = layout.widgets.firstIndex(where: { $0.id == id }) else { return }
        layout.widgets[index].backgroundOpacity = min(max(opacity, 0), 1)
        hosts[id]?.container.backgroundOpacity = layout.widgets[index].backgroundOpacity
        saveSoon()
    }

    @discardableResult
    func addWidget(typeID: String) -> UUID? {
        guard let descriptor = registry.descriptor(for: typeID),
              let screen = NSScreen.primary else { return nil }
        // A widget added while desk is hidden (e.g. from the palette) must be seen.
        if engine.isHidden { engine.setHidden(false) }
        let visible = DisplayGeometry.local(fromGlobal: screen.visibleFrame, displayFrame: screen.frame)
        var frame = Placement.centered(size: descriptor.defaultSize, in: visible)
        // Cascade so repeated additions do not stack exactly.
        let offset = CGFloat(layout.widgets.count % 8) * 24
        frame = Placement.clamp(frame.offsetBy(dx: offset, dy: offset), to: visible)
        let instance = WidgetInstance(type: typeID, frame: frame,
                                      backgroundOpacity: descriptor.defaultBackgroundOpacity)
        layout.widgets.append(instance)
        instantiate(instance)
        saveSoon()
        return instance.id
    }

    /// Removes a widget, asking first when the widget reports something would be lost.
    func removeWidget(_ id: UUID) {
        guard let host = hosts[id] else { return }
        if let warning = host.controller.removalWarning() {
            let alert = NSAlert()
            alert.messageText = "Remove \(host.descriptor.displayName)?"
            alert.informativeText = warning
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Remove")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        settingsPopover?.close()
        host.controller.stop()
        engine.remove(host.panel)
        hosts[id] = nil
        layout.widgets.removeAll { $0.id == id }
        saveSoon()
        Log.widgets.info("removed widget \(host.descriptor.typeID, privacy: .public)")
    }

    func resetLayout() {
        for id in Array(hosts.keys) {
            guard let host = hosts[id] else { continue }
            host.controller.stop()
            engine.remove(host.panel)
        }
        hosts.removeAll()
        settingsPopover?.close()
        let previousIDs = Dictionary(grouping: layout.widgets, by: \.type).mapValues { $0.map(\.id) }
        layout = makeDefaultLayout(reusing: previousIDs)
        for instance in layout.widgets { instantiate(instance) }
        saveNow()
    }

    // MARK: - Edit mode

    func setEditing(_ editing: Bool) {
        guard editing != isEditing else { return }
        isEditing = editing
        settingsPopover?.close()
        for host in hosts.values { host.container.isEditing = editing }
        if editing {
            showToolbar()
        } else {
            if let toolbarPanel { engine.remove(toolbarPanel) }
            toolbarPanel = nil
            saveNow()
        }
    }

    private func showToolbar() {
        guard let frame = toolbarFrame() else { return }
        let panel = engine.makePanel(frame: frame)
        let container = WidgetContainerView(content: FirstMouseHostingView.fixed(EditToolbarView(manager: self)))
        panel.contentView = container
        toolbarPanel = panel
        engine.show(panel)
    }

    private func toolbarFrame() -> NSRect? {
        guard let visible = NSScreen.primary?.visibleFrame else { return nil }
        let size = CGSize(width: 430, height: 44)
        return NSRect(x: (visible.midX - size.width / 2).rounded(), y: visible.maxY - size.height - 12,
                      width: size.width, height: size.height)
    }

    // MARK: - Placement

    /// Re-applies every widget's layout frame to its panel (after display changes etc.).
    func placeAll() {
        for instance in layout.widgets {
            if let host = hosts[instance.id] { place(host, at: instance) }
        }
        if let toolbarPanel, let frame = toolbarFrame() { toolbarPanel.setFrame(frame, display: true) }
    }

    private func place(_ host: WidgetHost, at instance: WidgetInstance) {
        guard let screen = engine.screen(forDisplayUUID: instance.displayUUID) else { return }
        let global = DisplayGeometry.global(fromLocal: instance.frame, displayFrame: screen.frame)
        // Keep it reachable without rewriting the stored frame: the Dock or a smaller
        // display may be temporary.
        let target = Placement.clamp(global, to: screen.visibleFrame)
        if target != host.panel.frame { host.panel.setFrame(target, display: true) }
    }

    private func instantiate(_ instance: WidgetInstance) {
        guard let descriptor = registry.descriptor(for: instance.type) else {
            // Unknown types stay in the file so a newer build's widgets are not lost.
            Log.widgets.notice("skipping unknown widget type \(instance.type, privacy: .public)")
            return
        }
        let context = WidgetContext(instanceID: instance.id, services: services, manager: self)
        let controller = descriptor.make(context)
        let container = WidgetContainerView(content: controller.contentView)
        container.backgroundOpacity = instance.backgroundOpacity
        container.theme = theme
        container.overlay.title = descriptor.displayName
        container.isEditing = isEditing

        let panel = engine.makePanel(frame: NSRect(origin: .zero, size: instance.frame.size))
        panel.contentView = container
        panel.contentHasOwnContextMenu = controller.hasOwnContextMenu
        let widgetID = instance.id
        panel.contextMenuProvider = { [weak self] in self?.contextMenu?(widgetID) }
        let host = WidgetHost(instanceID: instance.id, descriptor: descriptor, panel: panel,
                              container: container, controller: controller)
        hosts[instance.id] = host
        wireOverlay(of: host)
        place(host, at: instance)
        controller.start()
        if instance.isVisible { engine.show(panel) }
        if let responder = controller.preferredFirstResponder { panel.initialFirstResponder = responder }
    }

    private func wireOverlay(of host: WidgetHost) {
        let id = host.instanceID
        let overlay = host.container.overlay
        overlay.onDragBegan = { [weak self, weak host] in
            // Start from where the panel actually is. The stored frame can differ: panels
            // are clamped to the visible area without rewriting the layout.
            guard let self, let host,
                  let screen = self.engine.screen(forDisplayUUID: self.instance(id)?.displayUUID) else { return }
            host.dragStartFrame = DisplayGeometry.local(fromGlobal: host.panel.frame, displayFrame: screen.frame)
        }
        overlay.onDrag = { [weak self] region, translation in
            self?.applyDrag(to: id, region: region, translation: translation)
        }
        overlay.onDragEnded = { [weak self, weak host] in
            host?.dragStartFrame = nil
            self?.saveSoon()
        }
        // Deferred: removing the widget frees the button whose action is still on the stack.
        overlay.onRemove = { [weak self] in
            DispatchQueue.main.async { self?.removeWidget(id) }
        }
        overlay.onSettings = { [weak self] in self?.showSettings(for: id) }
    }

    private func applyDrag(to id: UUID, region: EditRegion, translation: CGSize) {
        guard let host = hosts[id], let start = host.dragStartFrame,
              let index = layout.widgets.firstIndex(where: { $0.id == id }),
              let screen = engine.screen(forDisplayUUID: layout.widgets[index].displayUUID) else { return }
        var frame = FrameEdit.apply(
            to: start, translation: translation, region: region,
            minimum: host.descriptor.minimumSize, maximum: host.descriptor.maximumSize,
            grid: layout.snapToGrid ? layout.gridSize : nil)
        let visible = DisplayGeometry.local(fromGlobal: screen.visibleFrame, displayFrame: screen.frame)
        frame = region == .move ? Placement.clamp(frame, to: visible) : frame.intersection(visible)
        guard !frame.isNull, frame.width >= host.descriptor.minimumSize.width,
              frame.height >= host.descriptor.minimumSize.height else { return }
        layout.widgets[index].frame = frame
        place(host, at: layout.widgets[index])
    }

    func displayName(of id: UUID) -> String? { hosts[id]?.descriptor.displayName }

    func showSettings(for id: UUID) {
        guard let host = hosts[id] else { return }
        settingsPopover?.close()
        let view = WidgetSettingsView(
            title: host.descriptor.displayName,
            opacity: instance(id)?.backgroundOpacity ?? 1,
            onOpacityChange: { [weak self] in self?.setBackgroundOpacity($0, of: id) },
            specific: host.controller.makeSettingsView())
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: view)
        if isEditing {
            let anchor = host.container.overlay.settingsButton
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        } else {
            // Outside edit mode the overlay (and its gear) is hidden: anchor to the widget.
            let bounds = host.container.bounds
            let corner = NSRect(x: bounds.maxX - 24, y: bounds.maxY - 24, width: 16, height: 16)
            popover.show(relativeTo: corner, of: host.container, preferredEdge: .maxY)
        }
        settingsPopover = popover
    }

    // MARK: - Default layout

    /// First-launch arrangement, built only from widget types that are registered.
    /// The right-hand column is left free: that is where Apple's desktop widgets usually are.
    private func makeDefaultLayout(reusing: [String: [UUID]] = [:]) -> DeskLayout {
        let slots: [(type: String, frame: CGRect)] = [
            ("clock", CGRect(x: 24, y: 52, width: 320, height: 110)),
            ("terminal", CGRect(x: 24, y: 176, width: 720, height: 440)),
            ("system-monitor", CGRect(x: 760, y: 176, width: 280, height: 250)),
            ("devices", CGRect(x: 760, y: 440, width: 280, height: 176)),
            ("scratchpad", CGRect(x: 24, y: 632, width: 440, height: 220)),
            ("launcher", CGRect(x: 480, y: 632, width: 264, height: 220)),
        ]
        // Fit the slots to the actual screen so that stored frames match what is shown.
        let visible = NSScreen.primary.map {
            DisplayGeometry.local(fromGlobal: $0.visibleFrame, displayFrame: $0.frame)
        }
        var reusable = reusing
        let widgets = slots.compactMap { slot -> WidgetInstance? in
            guard let descriptor = registry.descriptor(for: slot.type) else { return nil }
            let size = Grid.constrain(slot.frame.size, minimum: descriptor.minimumSize, maximum: descriptor.maximumSize)
            var frame = CGRect(origin: slot.frame.origin, size: size)
            if let visible { frame = Placement.clamp(frame, to: visible) }
            // Keep instance ids across a reset: data stored per instance (scratchpad
            // text) must stay attached to the widget that replaces it.
            let id = reusable[slot.type]?.first ?? UUID()
            reusable[slot.type]?.removeFirst()
            return WidgetInstance(id: id, type: slot.type, frame: frame,
                                  backgroundOpacity: descriptor.defaultBackgroundOpacity)
        }
        return DeskLayout(name: layoutName, widgets: widgets)
    }

    // MARK: - Diagnostics

    func diagnosticsSnapshot() -> [String: Any] {
        [
            "editing": isEditing,
            "widgets": layout.widgets.map { instance in
                [
                    "id": instance.id.uuidString,
                    "type": instance.type,
                    "layoutFrame": NSStringFromRect(instance.frame),
                    "instantiated": hosts[instance.id] != nil,
                    "panelFrame": hosts[instance.id].map { NSStringFromRect($0.panel.frame) } ?? "",
                ] as [String: Any]
            },
        ]
    }

    /// Renders every widget's content to `<directory>/<type>-<n>.png` (diagnostics only).
    func writeSnapshots(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var counts: [String: Int] = [:]
        for instance in layout.widgets {
            guard let host = hosts[instance.id] else { continue }
            let view = host.container
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds),
                  let context = NSGraphicsContext(bitmapImageRep: bitmap) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            // The blur surface cannot be captured in-process; paint a stand-in so the
            // content is judged against roughly the right backdrop.
            NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
            view.bounds.fill()
            if let layer = view.layer {
                // Layer-backed content is captured by rendering the layer tree. Surfaces the
                // window server composites (the terminal's text layer, blur) come out blank.
                layer.render(in: context.cgContext)
            }
            NSGraphicsContext.restoreGraphicsState()
            if view.layer == nil { view.cacheDisplay(in: view.bounds, to: bitmap) }
            let index = counts[instance.type, default: 0]
            counts[instance.type] = index + 1
            let url = directory.appendingPathComponent("\(instance.type)-\(index).png")
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
}
