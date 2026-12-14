import AppKit
import DeskCore
import Observation

/// The ordered sessions of one terminal widget.
@MainActor @Observable
final class TerminalTabs {
    private(set) var sessions: [TerminalSession] = []
    var selectedID: TerminalSession.ID?
    /// Incremented to ask the hosting view to give the selected terminal keyboard focus
    /// once it is on screen.
    var focusRequests = 0

    var selected: TerminalSession? {
        sessions.first { $0.id == selectedID } ?? sessions.first
    }

    var runningCount: Int { sessions.count { $0.isRunning } }

    func add(_ session: TerminalSession, select: Bool = true) {
        session.onEnd = { [weak self] session, userInitiated in
            self?.sessionEnded(session, userInitiated: userInitiated)
        }
        sessions.append(session)
        if select || selectedID == nil { selectedID = session.id }
        session.start()
    }

    func close(_ id: TerminalSession.ID) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        if session.isRunning {
            session.close()
        } else {
            remove(session)
        }
    }

    func closeAll() {
        for session in sessions { session.close() }
    }

    func selectNeighbour(offset: Int) {
        guard sessions.count > 1, let current = selected,
              let index = sessions.firstIndex(where: { $0.id == current.id }) else { return }
        selectedID = sessions[(index + offset + sessions.count) % sessions.count].id
    }

    private func sessionEnded(_ session: TerminalSession, userInitiated: Bool) {
        // A shell that exits just goes away, whatever its status: `exit`/Ctrl-D returns the
        // status of the last command. Anything else — a failed ssh, a command that could
        // not start — stays on screen so its output can be read.
        var shellExited = false
        if session.kind == .shell, case .exited = session.state { shellExited = true }
        if userInitiated || shellExited {
            remove(session)
        } else {
            let status: String
            switch session.state {
            case .exited(let code?): status = "exited with status \(code)"
            case .failedToStart: status = "could not be started"
            default: status = "ended"
            }
            session.view.feed(text: "\r\n\u{1B}[2m[process \(status)]\u{1B}[0m\r\n")
        }
    }

    private func remove(_ session: TerminalSession) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        sessions.remove(at: index)
        if selectedID == session.id {
            selectedID = sessions.isEmpty ? nil : sessions[min(index, sessions.count - 1)].id
        }
    }
}

/// Keeps terminal sessions alive independently of any view, keyed by widget instance.
@MainActor
final class TerminalSessionStore {
    private var tabsByWidget: [UUID: TerminalTabs] = [:]
    /// Widget ids in the order their terminals were created; the first is the default
    /// destination for sessions opened from elsewhere (e.g. SSH from the devices widget).
    private var order: [UUID] = []

    func tabs(for widgetID: UUID) -> TerminalTabs {
        if let existing = tabsByWidget[widgetID] { return existing }
        let tabs = TerminalTabs()
        tabsByWidget[widgetID] = tabs
        order.append(widgetID)
        return tabs
    }

    /// The terminal widget that should receive externally requested sessions.
    var primaryTabs: TerminalTabs? {
        order.first.flatMap { tabsByWidget[$0] }
    }

    func discard(widgetID: UUID) {
        tabsByWidget[widgetID]?.closeAll()
        tabsByWidget[widgetID] = nil
        order.removeAll { $0 == widgetID }
    }

    /// Application termination: hang up every session without waiting.
    func closeAll() {
        for tabs in tabsByWidget.values {
            for session in tabs.sessions { session.hangUpImmediately() }
        }
    }

    var allSessions: [TerminalSession] {
        order.compactMap { tabsByWidget[$0] }.flatMap(\.sessions)
    }

    // MARK: - Session factories

    func makeShellSession(appearance: TerminalAppearance, workingDirectory: String?) -> TerminalSession {
        let shell = Self.userShell()
        let environment = Self.environment(shell: shell)
        let home = NSHomeDirectory()
        var directory = home
        if let workingDirectory, !workingDirectory.isEmpty {
            let expanded = (workingDirectory as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory), isDirectory.boolValue {
                directory = expanded
            }
        }
        let launch = ShellLaunch.loginShell(shell: shell, environment: environment, workingDirectory: directory)
        return TerminalSession(launch: launch, kind: .shell,
                               title: (shell as NSString).lastPathComponent, appearance: appearance)
    }

    /// A session running an arbitrary executable with an argument vector (used for ssh).
    func makeCommandSession(executable: String, arguments: [String], kind: TerminalSession.Kind,
                            title: String, appearance: TerminalAppearance) -> TerminalSession {
        let launch = ProcessLaunch(executable: executable, arguments: arguments,
                                   environment: Self.environment(shell: Self.userShell()),
                                   workingDirectory: NSHomeDirectory())
        return TerminalSession(launch: launch, kind: kind, title: title, appearance: appearance)
    }

    static func userShell() -> String {
        var passwdShell: String?
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell {
            passwdShell = String(cString: shell)
        }
        return ShellLaunch.userShell(passwdShell: passwdShell,
                                     environment: ProcessInfo.processInfo.environment,
                                     isExecutable: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    static func environment(shell: String) -> [String] {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return ShellLaunch.environment(base: ProcessInfo.processInfo.environment,
                                       home: NSHomeDirectory(), user: NSUserName(),
                                       shell: shell, appVersion: version)
    }
}
