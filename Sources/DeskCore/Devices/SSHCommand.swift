import Foundation

/// Why a device cannot be connected to.
public enum SSHCommandError: Error, Equatable, Sendable {
    /// Neither an SSH alias nor a host is set.
    case notConfigured
    /// At least one field failed validation; only `.error` issues are included.
    case invalid([DeviceIssue])

    public var message: String {
        switch self {
        case .notConfigured: "Not configured: set a host or an SSH alias."
        case .invalid(let issues): issues.first?.message ?? "The configuration is not valid."
        }
    }
}

/// Builds the argument vector for macOS's OpenSSH client (`/usr/bin/ssh`).
///
/// The result is passed to the executable directly (no local shell is involved).
///
/// Rules:
/// - **Alias set** → `[-t] -- <alias> [remote command]`. ~/.ssh/config governs host, user,
///   port, identity and ProxyJump; host/user/port/identity fields are ignored (the
///   validator warns) so that what the config says is what happens.
/// - **Host only** → `-p <port> [-l <user>] [-i <identity>] [-t] -- <host> [remote command]`.
///   The port is always explicit so the session uses exactly the port that the
///   reachability probe checks. No `IdentitiesOnly`: keys in the agent keep working.
/// - `--` always precedes the destination, so nothing after it can be read as an option.
/// - Never added: `StrictHostKeyChecking`, `UserKnownHostsFile`, `BatchMode` or any other
///   `-o`. Host-key, password and passphrase prompts reach the user in the terminal.
/// - Remote directory: only for POSIX OS labels (see `Device.isPOSIXHost`). Adds `-t` and
///   one remote command argument, `cd '<dir>' && exec "${SHELL:-/bin/sh}" -l`, which the
///   *remote* login shell interprets. The directory is POSIX single-quoted.
public enum SSHCommand {
    public static let executablePath = "/usr/bin/ssh"

    public static func arguments(for device: Device,
                                 homeDirectory: String = NSHomeDirectory()) throws(SSHCommandError) -> [String] {
        let alias = device.sshAlias ?? ""
        guard !alias.isEmpty || !device.host.isEmpty else { throw .notConfigured }
        let errors = DeviceValidator.issues(for: device, homeDirectory: homeDirectory)
            .filter { $0.severity == .error }
        guard errors.isEmpty else { throw .invalid(errors) }

        var args: [String] = []
        let destination: String
        if !alias.isEmpty {
            destination = alias
        } else {
            destination = device.host
            args += ["-p", String(device.port)]
            if !device.username.isEmpty { args += ["-l", device.username] }
            if let identity = device.identityFile {
                switch DeviceValidator.expandIdentityPath(identity, homeDirectory: homeDirectory) {
                case .success(let path): args += ["-i", path]
                case .failure(let error): throw .invalid([DeviceIssue(.identityFile, .error, error.message)])
                }
            }
        }

        var remote: [String] = []
        if device.isPOSIXHost, let directory = device.remoteDirectory,
           case .success(let operand?) = DeviceValidator.remoteDirectoryOperand(directory) {
            args.append("-t")
            remote = [remoteCommand(cdOperand: operand)]
        }
        return args + ["--", destination] + remote
    }

    /// `cd <operand> && exec "${SHELL:-/bin/sh}" -l` — `operand` must already be quoted.
    static func remoteCommand(cdOperand: String) -> String {
        "cd \(cdOperand) && exec \"${SHELL:-/bin/sh}\" -l"
    }

    /// A human-readable rendering of the command, for display only. It is never executed.
    public static func displayString(_ arguments: [String], executable: String = "ssh") -> String {
        ([executable] + arguments).map(displayToken).joined(separator: " ")
    }

    static func displayToken(_ s: String) -> String {
        let plain = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789@%+=:,./_-")
        return !s.isEmpty && s.allSatisfy({ plain.contains($0) }) ? s : POSIXShell.quote(s)
    }
}
