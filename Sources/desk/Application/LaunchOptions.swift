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

    init(arguments: [String]) {
        var iterator = arguments.dropFirst().makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--nonactivating":
                nonactivatingPanels = true
            case "--diagnostics-file":
                if let path = iterator.next() { diagnosticsFile = URL(fileURLWithPath: path) }
            case "--exit-after-diagnostics":
                exitAfterDiagnostics = true
            default:
                break
            }
        }
    }
}
