import Foundation

/// What a terminal session runs. Always an executable plus an argument vector —
/// never a shell command string.
public struct ProcessLaunch: Equatable, Sendable {
    public var executable: String
    public var arguments: [String]
    /// `argv[0]` override. A leading "-" makes a shell behave as a login shell.
    public var argv0: String?
    public var environment: [String]
    public var workingDirectory: String?

    public init(executable: String, arguments: [String] = [], argv0: String? = nil,
                environment: [String], workingDirectory: String? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.argv0 = argv0
        self.environment = environment
        self.workingDirectory = workingDirectory
    }
}

public enum ShellLaunch {
    /// The user's login shell: passwd entry, then `$SHELL`, then /bin/zsh.
    public static func userShell(passwdShell: String?, environment: [String: String],
                                 isExecutable: (String) -> Bool) -> String {
        for candidate in [passwdShell, environment["SHELL"]] {
            if let candidate, candidate.hasPrefix("/"), isExecutable(candidate) { return candidate }
        }
        return "/bin/zsh"
    }

    /// Environment for a child running inside a desk terminal.
    /// Starts from the app's own environment so that things like `SSH_AUTH_SOCK`
    /// and `TMPDIR` survive, then sets the terminal-related variables. The login
    /// shell's own startup files build the real `PATH`.
    public static func environment(base: [String: String], home: String, user: String,
                                   shell: String, appVersion: String) -> [String] {
        var env = base
        // Variables that describe the *parent* terminal or process must not leak in.
        for key in ["TERM_SESSION_ID", "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "ITERM_SESSION_ID",
                    "ITERM_PROFILE", "COLORFGBG", "LINES", "COLUMNS", "OLDPWD", "PWD", "SHLVL",
                    "TMUX", "TMUX_PANE", "STY", "WINDOWID", "DESK_DATA_DIR",
                    "XPC_SERVICE_NAME", "XPC_FLAGS", "__CFBundleIdentifier"] {
            env.removeValue(forKey: key)
        }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "desk"
        env["TERM_PROGRAM_VERSION"] = appVersion
        env["HOME"] = home
        env["USER"] = user
        env["LOGNAME"] = user
        env["SHELL"] = shell
        if env["PATH"]?.isEmpty ?? true { env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin" }
        // GUI apps start without a locale; without a UTF-8 one, tools emit mojibake.
        if env["LANG"] == nil && env["LC_ALL"] == nil && env["LC_CTYPE"] == nil {
            env["LANG"] = "en_US.UTF-8"
        }
        return env.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
    }

    /// A login shell launch: `argv[0]` is the shell's base name prefixed with "-".
    public static func loginShell(shell: String, environment: [String], workingDirectory: String?) -> ProcessLaunch {
        let name = (shell as NSString).lastPathComponent
        return ProcessLaunch(executable: shell, arguments: [], argv0: "-" + name,
                             environment: environment, workingDirectory: workingDirectory)
    }
}
