import DeskCore
import Foundation

/// Shared services handed to widgets. Created once at launch.
@MainActor
final class AppServices {
    let paths: AppPaths
    let terminals: TerminalSessionStore
    /// Opens the settings window; installed by the settings module.
    var openSettings: (() -> Void)?

    init(paths: AppPaths) {
        self.paths = paths
        self.terminals = TerminalSessionStore()
    }

    /// Stops everything that owns processes, timers or sockets.
    func shutdown() {
        terminals.closeAll()
    }
}
