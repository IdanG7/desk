import Foundation

/// Command-line switches. These exist for development and diagnostics only;
/// user-facing configuration lives in the settings file.
struct LaunchOptions {
    /// Use `.nonactivatingPanel` for desktop panels: they take keyboard focus
    /// without making desk the active application. Experimental — see ADR 0001.
    var nonactivatingPanels = false
    /// Write a JSON snapshot of engine state to this path shortly after launch.
    var diagnosticsFile: URL?
    /// Terminate after writing the diagnostics snapshot.
    var exitAfterDiagnostics = false
    /// Diagnostic: text typed into the first terminal session shortly after launch.
    var selfTestTerminalInput: String?

    init(arguments: [String]) {
        var iterator = arguments.dropFirst().makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--nonactivating":
                nonactivatingPanels = true
            case "--diagnostics-file":
                // Launched through `open`, the working directory is "/", so only
                // absolute paths are meaningful.
                if let path = iterator.next(), path.hasPrefix("/") { diagnosticsFile = URL(fileURLWithPath: path) }
            case "--selftest-terminal-input":
                selfTestTerminalInput = iterator.next()
            case "--exit-after-diagnostics":
                exitAfterDiagnostics = true
            default:
                break
            }
        }
    }
}
