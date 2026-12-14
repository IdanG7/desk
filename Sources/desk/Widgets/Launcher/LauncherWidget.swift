import AppKit
import DeskCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// One pinned application as displayed: the pin plus where it currently resolves to.
struct LauncherTile: Identifiable, Equatable {
    let index: Int
    let pin: PinnedApplication
    /// nil when the application cannot be found any more.
    let url: URL?
    let name: String
    var id: String { pin.path }
}

/// State of one launcher widget. Owns the config and persists every change.
@MainActor @Observable
final class LauncherModel {
    private(set) var config: LauncherConfig
    private(set) var tiles: [LauncherTile] = []
    /// Brief inline message (e.g. a failed launch); cleared automatically.
    private(set) var message: String?
    @ObservationIgnored private let persist: (LauncherConfig) -> Void
    @ObservationIgnored private var messageTask: Task<Void, Never>?
    @ObservationIgnored private var icons: [String: NSImage] = [:]

    init(config: LauncherConfig, persist: @escaping (LauncherConfig) -> Void) {
        self.config = config
        self.persist = persist
        resolve()
    }

    /// Re-resolves every pin. A pin whose path is gone but whose bundle identifier is
    /// known to Launch Services is updated to the new location; otherwise it stays,
    /// shown as missing. Pins are never dropped implicitly.
    func resolve() {
        var changed = false
        var tiles: [LauncherTile] = []
        for (index, pin) in config.pinned.enumerated() {
            let url = ApplicationLauncher.resolve(path: pin.path, bundleID: pin.bundleID)
            if let url, url.path != pin.path {
                config.updatePath(at: index, to: url.path)
                changed = true
            }
            let fallbackName = ((pin.path as NSString).lastPathComponent as NSString).deletingPathExtension
            tiles.append(LauncherTile(index: index, pin: config.pinned[index], url: url,
                                      name: url.map(ApplicationLauncher.displayName(for:)) ?? fallbackName))
        }
        self.tiles = tiles
        if changed { persist(config) }
    }

    func icon(for tile: LauncherTile) -> NSImage? {
        guard let url = tile.url else { return nil }
        if let icon = icons[url.path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: url.resolvingSymlinksInPath().path) // symlinked apps (Safari) would get an alias badge
        icons[url.path] = icon
        return icon
    }

    // MARK: - Actions

    func launch(_ tile: LauncherTile) {
        resolve()
        guard let current = tiles.first(where: { $0.index == tile.index }), let url = current.url else {
            show("\(tile.name) could not be found")
            return
        }
        ApplicationLauncher.launch(url, bundleID: current.pin.bundleID) { [weak self] failure in
            if let failure { self?.show(failure) }
        }
    }

    func reveal(_ tile: LauncherTile) {
        if let url = tile.url { ApplicationLauncher.revealInFinder(url) }
    }

    func remove(_ tile: LauncherTile) {
        mutate { $0.remove(at: tile.index) }
    }

    func move(_ tile: LauncherTile, by offset: Int) {
        mutate { $0.move(from: tile.index, to: tile.index + offset) }
    }

    func move(from source: Int, to destination: Int) {
        mutate { $0.move(from: source, to: destination) }
    }

    /// Pins application bundles (others are ignored). Returns how many were added.
    @discardableResult
    func add(urls: [URL], at index: Int? = nil) -> Int {
        let pins = urls.filter { $0.isFileURL && $0.pathExtension.lowercased() == "app" }.map {
            PinnedApplication(path: $0.standardizedFileURL.path, bundleID: ApplicationLauncher.bundleIdentifier(of: $0))
        }
        var added = 0
        mutate { added = $0.add(pins, at: index) }
        if added == 0, !pins.isEmpty { show("Already pinned") }
        return added
    }

    func setIconSize(_ size: Double) { mutate { $0.iconSize = size } }
    func setShowLabels(_ show: Bool) { mutate { $0.showLabels = show } }

    /// Lets the user pick applications. desk is an accessory app, so it must activate
    /// itself or the panel may open behind the frontmost application.
    func chooseApplications() {
        let panel = NSOpenPanel()
        panel.title = "Add Applications"
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        add(urls: panel.urls)
    }

    private func mutate(_ change: (inout LauncherConfig) -> Void) {
        var next = config
        change(&next)
        guard next != config else { return }
        config = next
        persist(config)
        resolve()
    }

    private func show(_ text: String) {
        message = text
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }
}

@MainActor
final class LauncherWidgetController: WidgetController {
    static let descriptor = WidgetDescriptor(
        typeID: "launcher",
        displayName: "Launcher",
        summary: "Pinned applications",
        symbolName: "square.grid.3x3",
        defaultSize: CGSize(width: 264, height: 220),
        minimumSize: CGSize(width: 120, height: 80),
        make: { LauncherWidgetController(context: $0) })

    private let model: LauncherModel
    let contentView: NSView

    init(context: WidgetContext) {
        model = LauncherModel(config: context.config(or: LauncherConfig()),
                              persist: { context.updateConfig($0) })
        contentView = FirstMouseHostingView.fixed(LauncherWidgetView(model: model))
    }

    func start() { model.resolve() }

    func makeSettingsView() -> AnyView? {
        AnyView(LauncherSettingsView(
            iconSize: model.config.iconSize,
            showLabels: model.config.showLabels,
            onIconSize: { [weak model] in model?.setIconSize($0) },
            onShowLabels: { [weak model] in model?.setShowLabels($0) }))
    }
}

private struct LauncherSettingsView: View {
    @State var iconSize: Double
    @State var showLabels: Bool
    let onIconSize: (Double) -> Void
    let onShowLabels: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Icon size: \(Int(iconSize)) pt").font(.system(size: 12))
                Slider(value: $iconSize, in: LauncherConfig.iconSizeRange, step: 4)
                    .onChange(of: iconSize) { _, value in onIconSize(value) }
            }
            Toggle("Show names", isOn: $showLabels)
                .font(.system(size: 12))
                .onChange(of: showLabels) { _, value in onShowLabels(value) }
        }
    }
}
