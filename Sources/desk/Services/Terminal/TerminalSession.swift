import AppKit
import DeskCore
import Observation
import SwiftTerm

/// How a terminal looks. Persisted as part of the terminal widget's configuration.
struct TerminalAppearance: Codable, Equatable {
    static let defaultFontSize: Double = 12
    static let fontSizeRange: ClosedRange<Double> = 8...28

    var fontSize: Double = TerminalAppearance.defaultFontSize

    var font: NSFont {
        let size = min(max(fontSize, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound)
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

/// One pseudo-terminal and the process running in it.
///
/// The session owns the terminal view. SwiftUI only ever *hosts* that view, so
/// re-rendering, switching tabs, moving or resizing a widget never touches the process.
@MainActor @Observable
final class TerminalSession: Identifiable, LocalProcessTerminalViewDelegate {
    enum State: Equatable {
        case notStarted
        case running
        case exited(code: Int32?)
        case failedToStart
    }

    enum Kind: Equatable {
        case shell
        case ssh(deviceName: String)
    }

    nonisolated let id = UUID()
    let kind: Kind
    private(set) var title: String
    private(set) var state: State = .notStarted

    @ObservationIgnored let view: DeskTerminalView
    @ObservationIgnored private let launch: ProcessLaunch
    @ObservationIgnored private let baseTitle: String
    @ObservationIgnored private var closeRequested = false
    /// Strong reference: the view holds its delegate weakly.
    @ObservationIgnored private var delegateGuard: TerminalDelegateGuard?
    static let maximumTitleLength = 80
    /// Called once when the process has ended. `userInitiated` is true after `close()`.
    @ObservationIgnored var onEnd: ((_ session: TerminalSession, _ userInitiated: Bool) -> Void)?

    init(launch: ProcessLaunch, kind: Kind, title: String, appearance: TerminalAppearance) {
        self.launch = launch
        self.kind = kind
        self.title = title
        self.baseTitle = title
        // DECRQCRA lets a program read screen contents back through checksums; SwiftTerm
        // enables it in debug builds. Never wanted here.
        var options = TerminalOptions.default
        options.enableRectangularAreaChecksum = false
        view = DeskTerminalView(frame: NSRect(x: 0, y: 0, width: 640, height: 400), font: nil, options: options)
        view.processDelegate = self
        delegateGuard = TerminalDelegateGuard(view: view)
        view.terminalDelegate = delegateGuard
        apply(appearance)
    }

    var isRunning: Bool { state == .running }

    /// The child's process id while it is running.
    var processID: pid_t? {
        let pid = view.process.shellPid
        return isRunning && pid > 0 ? pid : nil
    }

    func apply(_ appearance: TerminalAppearance) {
        view.font = appearance.font
        // Mostly transparent default background so the panel surface shows through;
        // cells with explicit backgrounds stay opaque.
        view.nativeBackgroundColor = NSColor(calibratedWhite: 0.06, alpha: 0.35)
        view.nativeForegroundColor = NSColor(calibratedWhite: 0.90, alpha: 1)
        view.caretColor = NSColor(calibratedWhite: 0.85, alpha: 1)
    }

    func start() {
        guard state == .notStarted else { return }
        state = .running
        view.startProcess(executable: launch.executable, args: launch.arguments,
                          environment: launch.environment, execName: launch.argv0,
                          currentDirectory: launch.workingDirectory)
        Log.terminal.info("session started")
    }

    /// Ends the session: SIGHUP (what a closing terminal sends), then SIGKILL if the
    /// child is still alive after a grace period. Interactive shells ignore SIGTERM.
    func close() {
        closeRequested = true
        guard let pid = processID else {
            if state != .running { finish() }
            return
        }
        kill(pid, SIGHUP)
        Task { [self] in
            try? await Task.sleep(for: .seconds(2))
            // Same pid still attached to this session: it ignored SIGHUP.
            if isRunning, view.process.shellPid == pid {
                Log.terminal.notice("session did not exit after SIGHUP; sending SIGKILL")
                kill(pid, SIGKILL)
            }
        }
    }

    /// Signals the child without waiting. Used at application termination, where the
    /// pty closing delivers SIGHUP to the foreground process group as well.
    func hangUpImmediately() {
        closeRequested = true
        if let pid = processID { kill(pid, SIGHUP) }
    }

    private func finish() {
        let handler = onEnd
        onEnd = nil
        handler?(self, closeRequested)
    }

    // MARK: - LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        // The title is set by whatever runs in the terminal, including a remote host.
        // An SSH tab therefore always leads with the device name, so it cannot be made
        // to look like a local shell.
        let cleaned = String(String.UnicodeScalarView(
            title.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        let trimmed = String(cleaned.trimmingCharacters(in: .whitespaces).prefix(Self.maximumTitleLength))
        switch kind {
        case .shell:
            self.title = trimmed.isEmpty ? baseTitle : trimmed
        case .ssh:
            self.title = trimmed.isEmpty || trimmed == baseTitle ? baseTitle : "\(baseTitle) — \(trimmed)"
        }
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        state = .exited(code: exitCode)
        Log.terminal.info("session ended, status \(exitCode.map(String.init) ?? "unknown", privacy: .public)")
        finish()
    }

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        state = .failedToStart
        Log.terminal.error("session failed to start: \(String(describing: error), privacy: .public)")
        finish()
    }
}
