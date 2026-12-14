import Foundation

/// What an SSH alias resolves to, from `ssh -G -- <alias>` output.
public enum SSHAliasResolution: Equatable, Sendable {
    /// ssh would connect straight to `host:port`, so a TCP probe tests the real path.
    case direct(host: String, port: Int)
    /// ssh would connect through ProxyJump/ProxyCommand, or to an address desk does not
    /// probe; a direct probe would say nothing useful.
    case indeterminate(String)
}

/// Parses the effective configuration printed by `ssh -G`.
///
/// `ssh -G` evaluates ~/.ssh/config and /etc/ssh/ssh_config and prints one lowercase
/// `keyword value` per line without connecting. Only `hostname`, `port`, `proxyjump`
/// and `proxycommand` are read; everything else (including identity paths) is ignored and
/// never logged.
public enum SSHConfigOutput {
    /// Upper bound on what desk reads from `ssh -G` (its output is normally ~4 KB).
    public static let maximumOutputBytes = 256 * 1024

    public static func parse(_ output: String) -> SSHAliasResolution? {
        var values: [String: String] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased()
            guard ["hostname", "port", "proxyjump", "proxycommand"].contains(key), values[key] == nil else { continue }
            values[key] = String(parts[1]).trimmingCharacters(in: .whitespaces)
        }
        guard let host = values["hostname"], !host.isEmpty else { return nil }

        for key in ["proxyjump", "proxycommand"] {
            if let value = values[key], !value.isEmpty, value.lowercased() != "none" {
                return .indeterminate("Connects through a proxy (\(key == "proxyjump" ? "ProxyJump" : "ProxyCommand")); not checked directly.")
            }
        }
        let port: Int
        if let text = values["port"] {
            guard let parsed = DeviceValidator.parsePort(text) else { return nil }
            port = parsed
        } else {
            port = Device.defaultPort
        }
        guard DeviceValidator.hostError(host) == nil else {
            return .indeterminate("The alias resolves to an address desk does not check.")
        }
        return .direct(host: host, port: port)
    }
}
