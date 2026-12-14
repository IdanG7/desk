import AppKit
import DeskCore
import Foundation

/// Shared services handed to widgets. Created once at launch.
@MainActor
final class AppServices {
    let paths: AppPaths
    let terminals: TerminalSessionStore
    /// Installed applications (standard locations), for the command palette.
    let applications: ApplicationCatalog
    /// Command palette registry and global shortcut. Add commands with `commands.addProvider`.
    let commands: CommandCenter
    let devices: DeviceService
    /// The layout owner. Set right after construction; widgets may use it to add
    /// widgets or toggle edit mode (e.g. from the command palette).
    weak var widgets: WidgetManager?
    /// Opens the settings window; installed by the settings module.
    var openSettings: (() -> Void)?
    /// Additional teardown registered by services that own timers, sockets or processes.
    private var shutdownHandlers: [() -> Void] = []

    init(paths: AppPaths) {
        self.paths = paths
        self.terminals = TerminalSessionStore()
        self.devices = DeviceService(paths: paths)
        let applications = ApplicationCatalog()
        self.applications = applications
        self.commands = CommandCenter(paths: paths, applications: applications)
        commands.installBuiltInProviders(services: self)
        onShutdown { [commands] in commands.stop() }
    }

    func onShutdown(_ handler: @escaping () -> Void) {
        shutdownHandlers.append(handler)
    }

    /// Shows `session` as a new tab in a terminal widget, creating a terminal widget
    /// if the layout has none. Returns false only if no terminal could be created.
    @discardableResult
    func openInTerminal(_ session: TerminalSession) -> Bool {
        guard let widgets else { return false }
        if widgets.controllers(ofType: TerminalWidgetController.self).isEmpty {
            widgets.addWidget(typeID: TerminalWidgetController.descriptor.typeID)
        }
        guard let terminal = widgets.controllers(ofType: TerminalWidgetController.self).first else { return false }
        terminal.add(session)
        terminal.focus()
        return true
    }

    /// Stops everything that owns processes, timers or sockets.
    func shutdown() {
        for handler in shutdownHandlers { handler() }
        shutdownHandlers.removeAll()
        terminals.closeAll()
    }
}
