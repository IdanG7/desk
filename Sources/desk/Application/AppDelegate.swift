import AppKit
import DeskCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let options: LaunchOptions
    private let instanceLock = InstanceLock()
    private var services: AppServices?
    private var settings: SettingsStore?
    private var engine: DesktopEngine?
    private var manager: WidgetManager?
    private var statusItem: StatusItemController?
    private var signalSources: [DispatchSourceSignal] = []

    init(options: LaunchOptions) {
        self.options = options
    }

    private var focusTracer: FocusTracer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let paths = AppPaths.standard()
        guard instanceLock.acquire(in: paths.root) else {
            Log.lifecycle.notice("another desk instance is already running; exiting")
            exit(0)
        }

        // A bare SwiftPM executable starts as `.prohibited`. `.accessory` = no Dock icon,
        // not in Cmd-Tab, but windows can become key and the app can be activated by a click.
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = MainMenu.make()
        installSignalHandlers()
        if let url = options.focusTraceFile { focusTracer = FocusTracer(url: url) }

        let settings = SettingsStore(paths: paths)
        self.settings = settings
        let services = AppServices(paths: paths)
        let engine = DesktopEngine(
            nonactivatingPanels: options.nonactivatingPanels || settings.settings.nonactivatingPanels)
        let registry = WidgetRegistry()
        WidgetCatalog.registerAll(in: registry)
        let manager = WidgetManager(registry: registry, engine: engine, services: services)
        services.widgets = manager
        manager.theme = settings.settings.theme
        settings.onChange = { [weak manager] in manager?.theme = $0.theme }
        self.services = services
        self.engine = engine
        self.manager = manager

        services.openSettings = { [weak self] in self?.showSettings() }
        installDeviceCommands(services)
        services.commands.hideDesk = { [weak engine] in engine?.setHidden(true) }

        engine.start()
        manager.load()
        if options.startInEditMode { manager.setEditing(true) }
        let statusItem = StatusItemController(engine: engine, manager: manager, services: services)
        self.statusItem = statusItem
        manager.contextMenu = { [weak statusItem] in statusItem?.makeContextMenu(forWidget: $0) }
        if !options.disableGlobalHotKey, !applyPaletteShortcut() {
            Log.lifecycle.notice("command palette shortcut could not be registered")
        }
        Log.lifecycle.notice("desk launched")

        runDiagnosticsIfRequested()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening desk.app while it is running (Finder, Spotlight, `open`) brings a hidden
    /// desk back. This is the recovery path when the status item is not reachable.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        engine?.setHidden(false)
        engine?.reassert(reason: "reopen")
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        settings?.flush()
        manager?.shutdown()
        services?.shutdown()
        engine?.stop()
        Log.lifecycle.notice("desk terminating")
    }

    // MARK: - Menu actions

    @objc func toggleEditMode(_ sender: Any?) {
        guard let manager else { return }
        manager.setEditing(!manager.isEditing)
    }

    @objc func openSettings(_ sender: Any?) {
        services?.openSettings?()
    }

    /// Registers, changes or removes the palette's global shortcut to match settings.
    /// Returns false when the system refused the combination.
    @discardableResult
    private func applyPaletteShortcut() -> Bool {
        guard let services, let settings else { return false }
        guard settings.settings.paletteShortcutEnabled else {
            services.commands.stop()
            return true
        }
        return services.commands.start(hotKey: settings.settings.paletteHotKey)
    }

    /// Palette entries for registered devices: connect over SSH, or configure.
    private func installDeviceCommands(_ services: AppServices) {
        services.commands.addProvider(id: "devices") { [weak services] in
            guard let services else { return [] }
            return services.devices.devices.flatMap { device -> [CommandEntry] in
                var entries: [CommandEntry] = []
                if services.devices.sshBlockedReason(for: device) == nil {
                    entries.append(CommandEntry(
                        CommandItem(id: "device.ssh:\(device.id)", title: "SSH to \(device.name)",
                                    subtitle: "Open a terminal tab", keywords: ["ssh", "connect", "device"],
                                    category: .device, symbolName: "network"),
                        activation: .handledByCommand
                    ) { services.devices.connect(device.id, services: services) })
                }
                entries.append(CommandEntry(
                    CommandItem(id: "device.edit:\(device.id)", title: "Configure \(device.name)",
                                subtitle: "Device settings", keywords: ["device", "edit", "host"],
                                category: .device, symbolName: "gearshape"),
                    activation: .handledByCommand
                ) { DeviceEditor.show(device: device, service: services.devices) })
                return entries
            }
        }
    }

    private func showSettings() {
        guard let services, let settings else { return }
        let palette = PaletteSettingsSection(
            store: settings,
            apply: { [weak self] in self?.applyPaletteShortcut() ?? false },
            showPalette: { [weak services] in services?.commands.showPalette() })
        AuxiliaryWindow.show(id: "settings", title: "desk Settings", size: CGSize(width: 520, height: 640)) {
            SettingsView(store: settings, dataDirectory: services.paths.root, paletteSection: AnyView(palette))
        }
    }

    // MARK: - Private

    /// SIGTERM / SIGINT / SIGHUP terminate through the normal AppKit path so that state
    /// is persisted and child processes are cleaned up. Also the scripted escape hatch.
    ///
    /// The disposition is a no-op *handler*, deliberately not `SIG_IGN`: an ignored signal
    /// stays ignored across `exec`, so every shell started in a terminal widget would
    /// inherit it and Ctrl-C / `kill` would stop working there. Handlers are reset on exec.
    private func installSignalHandlers() {
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { NSApp.terminate(nil) }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func runDiagnosticsIfRequested() {
        if let input = options.selfTestTerminalInput {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.services?.terminals.allSessions.first?.view.send(txt: input + "\n")
            }
        }
        if let name = options.selfTestConnectDevice {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard let services = self?.services,
                      let device = services.devices.devices.first(where: { $0.name == name }) else { return }
                services.devices.connect(device.id, services: services)
            }
        }
        guard options.diagnosticsFile != nil || options.snapshotDirectory != nil else { return }
        let url = options.diagnosticsFile
        let snapshots = options.snapshotDirectory
        let exitAfter = options.exitAfterDiagnostics
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if let snapshots { self?.manager?.writeSnapshots(to: snapshots) }
            if let url, let self, let engine = self.engine, let manager = self.manager, let services = self.services {
                var snapshot = engine.diagnosticsSnapshot()
                snapshot.merge(manager.diagnosticsSnapshot()) { current, _ in current }
                snapshot["terminalSessions"] = services.terminals.allSessions.map { session in
                    ["running": session.isRunning, "pid": Int(session.processID ?? 0), "title": session.title,
                     "kind": String(describing: session.kind), "state": String(describing: session.state),
                     "appearance": session.view.effectiveAppearance.name.rawValue] as [String: Any]
                }
                do {
                    let data = try JSONSerialization.data(withJSONObject: snapshot, options: [.prettyPrinted, .sortedKeys])
                    try data.write(to: url, options: .atomic)
                } catch {
                    Log.lifecycle.error("failed to write diagnostics: \(error.localizedDescription, privacy: .public)")
                }
            }
            if exitAfter { NSApp.terminate(nil) }
        }
    }
}
