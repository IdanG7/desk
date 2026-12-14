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
    /// Start in layout edit mode.
    var startInEditMode = false
    /// Diagnostic: after 2 s, open an SSH tab for the device with this name.
    var selfTestConnectDevice: String?
    /// Do not register the global palette shortcut (automated runs).
    var disableGlobalHotKey = false
    /// Diagnostic: render each widget's view hierarchy to a PNG in this directory.
    /// Uses in-process drawing, so it needs no Screen Recording permission (and
    /// therefore does not show window-server effects such as background blur).
    var snapshotDirectory: URL?
    /// Diagnostic: text typed into the first terminal session shortly after launch.
    var selfTestTerminalInput: String?
    /// Diagnostic: append activation / key-window / Command-key events to this file.
    var focusTraceFile: URL?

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
            case "--snapshot-dir":
                if let path = iterator.next(), path.hasPrefix("/") {
                    snapshotDirectory = URL(fileURLWithPath: path, isDirectory: true)
                }
            case "--selftest-terminal-input":
                selfTestTerminalInput = iterator.next()
            case "--trace-focus":
                if let path = iterator.next(), path.hasPrefix("/") { focusTraceFile = URL(fileURLWithPath: path) }
            case "--edit":
                startInEditMode = true
            case "--selftest-connect-device":
                selfTestConnectDevice = iterator.next()
            case "--no-hotkey":
                disableGlobalHotKey = true
            case "--exit-after-diagnostics":
                exitAfterDiagnostics = true
            default:
                break
            }
        }
    }
}
