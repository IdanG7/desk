import Darwin
import Foundation

/// Which editor field a validation message belongs to.
public enum DeviceField: String, Sendable, CaseIterable {
    case name, host, username, port, sshAlias, identityFile, remoteDirectory
}

/// A validation finding. Errors block SSH; warnings explain something that will be ignored.
public struct DeviceIssue: Equatable, Sendable {
    public enum Severity: Sendable { case error, warning }
    public var field: DeviceField
    public var severity: Severity
    public var message: String

    public init(_ field: DeviceField, _ severity: Severity, _ message: String) {
        self.field = field
        self.severity = severity
        self.message = message
    }
}

/// Strict validators for everything that ends up in ssh's argument vector.
///
/// Policy: values are **rejected**, never rewritten. Each rule exists because ssh (or a
/// shell that ssh_config tokens may reach, such as `ProxyCommand … %h`) would otherwise
/// interpret part of the value:
/// - a leading "-" would be parsed as an option (we also always put `--` before the
///   destination, so this is defence in depth);
/// - "@" in a destination splits `user@host`, "://" makes it an `ssh://` URI, ":" and "/"
///   are not hostname characters;
/// - "%" is expanded by ssh as a token in identity paths and config values; "$" as
///   `${ENV}` in identity paths;
/// - whitespace, control characters and shell metacharacters are never valid in a
///   hostname, alias or user name and are the raw material of injection through
///   `%h`/`%r` expansion into `ProxyCommand`, `LocalCommand` or `Match exec`.
public enum DeviceValidator {
    public static let maximumHostLength = 253
    public static let maximumUsernameLength = 128
    public static let maximumAliasLength = 128
    public static let maximumPathLength = 1024

    /// All findings for a (normalised) device.
    public static func issues(for device: Device, homeDirectory: String = NSHomeDirectory()) -> [DeviceIssue] {
        var result: [DeviceIssue] = []
        if device.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(.init(.name, .error, "Enter a name."))
        } else if device.name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            result.append(.init(.name, .error, "The name contains control characters."))
        }

        let alias = device.sshAlias ?? ""
        if !alias.isEmpty, let message = aliasError(alias) {
            result.append(.init(.sshAlias, .error, message))
        }
        if !device.host.isEmpty, let message = hostError(device.host) {
            result.append(.init(.host, .error, message))
        }
        if !device.username.isEmpty, let message = usernameError(device.username) {
            result.append(.init(.username, .error, message))
        }
        if let message = portError(device.port) {
            result.append(.init(.port, .error, message))
        }
        if let identity = device.identityFile {
            if case .failure(let error) = expandIdentityPath(identity, homeDirectory: homeDirectory) {
                result.append(.init(.identityFile, .error, error.message))
            }
        }
        if let directory = device.remoteDirectory {
            if case .failure(let error) = remoteDirectoryOperand(directory) {
                result.append(.init(.remoteDirectory, .error, error.message))
            } else if !device.isPOSIXHost {
                result.append(.init(.remoteDirectory, .warning,
                    "Ignored: only used when the OS label is a POSIX system such as Linux or macOS."))
            }
        }

        if !alias.isEmpty {
            let ignored = [(!device.host.isEmpty, DeviceField.host, "Host"),
                           (!device.username.isEmpty, .username, "User name"),
                           (device.port != Device.defaultPort, .port, "Port"),
                           (device.identityFile != nil, .identityFile, "Identity file")]
            for (present, field, label) in ignored where present {
                result.append(.init(field, .warning,
                    "\(label) is ignored while an SSH alias is set; ~/.ssh/config decides."))
            }
        }
        return result
    }

    // MARK: - Individual rules (nil = valid)

    /// A hostname (RFC 1123 labels), a strict dotted-quad IPv4 address, or a bracketless
    /// IPv6 literal without zone id.
    public static func hostError(_ host: String) -> String? {
        if host.isEmpty { return "Enter a host name or IP address." }
        if host.hasPrefix("-") { return "A host cannot start with “-”." }
        if host.utf8.count > maximumHostLength { return "The host name is too long." }
        if host.hasPrefix("[") || host.hasSuffix("]") {
            return "Enter IPv6 addresses without brackets."
        }
        if host.contains("%") { return "IPv6 zone ids (“%en0”) are not supported; use an SSH alias instead." }
        if host.contains("@") { return "Put the user name in the User field, not in the host." }
        if host.contains("://") { return "Enter a host name, not a URL." }

        if host.contains(":") {
            return isIPv6Literal(host) ? nil : "Not a valid IPv6 address."
        }
        if isStrictIPv4(host) { return nil }
        if isLegacyNumericAddress(host) {
            return "Ambiguous numeric address; use four decimal parts like 192.168.1.20."
        }
        return isHostname(host) ? nil
            : "Use letters, digits, “-” and “.” only (no spaces, “_” or other symbols)."
    }

    public static func usernameError(_ user: String) -> String? {
        if user.isEmpty { return nil }
        if user.hasPrefix("-") { return "A user name cannot start with “-”." }
        if user.utf8.count > maximumUsernameLength { return "The user name is too long." }
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-@\\")
        guard user.allSatisfy({ allowed.contains($0) }) else {
            return "Use letters, digits and . _ - only (plus one “@” or “\\” for Windows accounts)."
        }
        let ats = user.count { $0 == "@" }
        let slashes = user.count { $0 == "\\" }
        if ats + slashes > 1 {
            return "Use either user@domain or DOMAIN\\user, with a single separator."
        }
        if let first = user.first, !(first.isLetter || first.isNumber || first == "_") {
            return "A user name must start with a letter, digit or “_”."
        }
        if let last = user.last, last == "@" || last == "\\" {
            return "A user name cannot end with “@” or “\\”."
        }
        return nil
    }

    public static func portError(_ port: Int) -> String? {
        (1...65535).contains(port) ? nil : "Port must be between 1 and 65535."
    }

    /// Parses the editor's port text. Digits only; no signs, spaces or separators.
    public static func parsePort(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 5, t.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(t),
              (1...65535).contains(value) else { return nil }
        return value
    }

    /// One literal ssh_config `Host` token: no wildcards (`*`, `?`), negation (`!`),
    /// pattern-list commas, `%` tokens, whitespace or "@".
    public static func aliasError(_ alias: String) -> String? {
        if alias.isEmpty { return nil }
        if alias.hasPrefix("-") { return "An alias cannot start with “-”." }
        if alias.utf8.count > maximumAliasLength { return "The alias is too long." }
        if alias.contains(where: { "*?!".contains($0) }) {
            return "Use a concrete Host alias, not a pattern with * ? or !."
        }
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard alias.allSatisfy({ allowed.contains($0) }) else {
            return "Use letters, digits, “.”, “_” and “-” only."
        }
        return nil
    }

    // MARK: - Paths

    public struct PathError: Error, Equatable, Sendable {
        public var message: String
    }

    /// Expands a leading `~` or `~/` against `homeDirectory` and requires an absolute path.
    /// Existence is not checked (the file is never opened by desk). Rejects "%" and "$",
    /// which ssh expands in identity paths, and control characters.
    public static func expandIdentityPath(_ path: String, homeDirectory: String) -> Result<String, PathError> {
        if path.isEmpty { return .failure(.init(message: "Enter a path.")) }
        if path.utf8.count > maximumPathLength { return .failure(.init(message: "The path is too long.")) }
        if path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return .failure(.init(message: "The path contains control characters."))
        }
        if path.contains("%") || path.contains("$") {
            return .failure(.init(message: "ssh would expand “%” and “$” in this path; rename the file."))
        }
        var expanded = path
        if path == "~" {
            expanded = homeDirectory
        } else if path.hasPrefix("~/") {
            expanded = homeDirectory + path.dropFirst(1)
        } else if path.hasPrefix("~") {
            return .failure(.init(message: "Only “~/” is supported, not “~user/”."))
        }
        guard expanded.hasPrefix("/") else {
            return .failure(.init(message: "Use an absolute path or one starting with “~/”."))
        }
        return .success(expanded)
    }

    /// The `cd` operand for a remote directory, already POSIX single-quoted. A path
    /// beginning with "~/" becomes relative (sshd starts sessions in the home directory),
    /// so no tilde expansion is needed and the whole operand can be quoted. "~" alone
    /// yields nil: there is nothing to change into.
    static let remoteDirectoryForbidden = CharacterSet(charactersIn: "\\'\"$`!;&|<>(){}*?#")

    public static func remoteDirectoryOperand(_ directory: String) -> Result<String?, PathError> {
        if directory.isEmpty || directory == "~" || directory == "~/" { return .success(nil) }
        if directory.utf8.count > maximumPathLength { return .failure(.init(message: "The path is too long.")) }
        if directory.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return .failure(.init(message: "The path contains control characters or line breaks."))
        }
        // The operand is single-quoted below, which is sufficient for POSIX shells. The
        // remote *login* shell is not ours to choose, though: fish treats backslash as an
        // escape inside single quotes, csh expands `!` and `$`. So shell metacharacters
        // are refused outright rather than trusted to quoting.
        if directory.unicodeScalars.contains(where: { remoteDirectoryForbidden.contains($0) }) {
            return .failure(.init(message: "The path may not contain quotes, backslashes or any of $ ` ! ; & | < > ( ) { } * ? #."))
        }
        var path = directory
        if path.hasPrefix("~/") {
            path = String(path.dropFirst(2))
        } else if path.hasPrefix("~") {
            return .failure(.init(message: "Only “~/” is supported, not “~user/”."))
        }
        // A relative operand starting with "-" would be read by `cd` as an option.
        if path.hasPrefix("-") { path = "./" + path }
        return .success(POSIXShell.quote(path))
    }

    // MARK: - Address helpers

    static func isHostname(_ host: String) -> Bool {
        var labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if labels.count > 1, labels.last == "" { labels.removeLast() } // one trailing dot (FQDN)
        guard !labels.isEmpty else { return false }
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        for label in labels {
            guard (1...63).contains(label.count), label.allSatisfy({ allowed.contains($0) }),
                  label.first != "-", label.last != "-" else { return false }
        }
        // An all-numeric final label is an IPv4 address in disguise, not a hostname.
        if let last = labels.last, last.allSatisfy(\.isNumber) { return false }
        return true
    }

    /// Exactly four decimal parts 0…255 without leading zeros (which some resolvers read as octal).
    static func isStrictIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard (1...3).contains(part.count), part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  part == "0" || part.first != "0", let value = Int(part) else { return false }
            return value <= 255
        }
    }

    /// Forms the C resolver accepts as IPv4 but humans don't expect ("127.1", "0x7f000001").
    static func isLegacyNumericAddress(_ host: String) -> Bool {
        var address = in_addr()
        return inet_aton(host, &address) == 1
    }

    static func isIPv6Literal(_ host: String) -> Bool {
        guard !host.contains("%"), host.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }) else { return false }
        var address = in6_addr()
        return inet_pton(AF_INET6, host, &address) == 1
    }
}

public enum POSIXShell {
    /// Single-quotes `s` for a POSIX shell: everything is literal inside single quotes, and
    /// an embedded quote is written as `'\''`. Callers must reject NUL and newlines first.
    public static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
