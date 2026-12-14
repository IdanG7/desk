import Foundation

/// `Host` aliases desk publishes for its devices, so `ssh desktop-pc` works in any
/// terminal. desk owns one file, `~/.ssh/desk_hosts`, rewritten from the device list;
/// the user's `~/.ssh/config` gets a single `Include desk_hosts` line and is otherwise
/// left alone. Only connection facts are written (HostName, User, Port, IdentityFile):
/// never options that weaken host-key checking, and nothing secret.
public enum SSHHostAliases {
    public static let fileName = "desk_hosts"
    public static let includeLine = "Include desk_hosts"

    public struct Entry: Equatable, Sendable {
        public var alias: String
        public var device: Device
    }

    /// "Desktop PC" → "desktop-pc". Only [a-z0-9-] survives, so the result is always a
    /// safe `Host` pattern and a safe command-line word.
    public static func aliasName(for name: String) -> String {
        var out = ""
        for scalar in name.lowercased().unicodeScalars {
            let isAllowed = ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar)
            if isAllowed {
                out.unicodeScalars.append(scalar)
            } else if !out.isEmpty, !out.hasSuffix("-") {
                out.append("-")
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "device" : out
    }

    /// Devices that get an alias: a host is set, the device does not already point at an
    /// alias from the user's own config, and nothing about it fails validation.
    /// Names are made unique in list order ("pi", "pi-2", …).
    ///
    /// `reserved` are names the user's own configuration already defines. They are never
    /// reused: desk's file is included first, so a clash would silently redirect the
    /// user's existing `ssh <name>` to a different machine.
    public static func entries(for devices: [Device], reserved: Set<String> = [],
                               homeDirectory: String = NSHomeDirectory()) -> [Entry] {
        var used = reserved
        var result: [Entry] = []
        for device in devices {
            guard !device.host.isEmpty, (device.sshAlias ?? "").isEmpty else { continue }
            let issues = DeviceValidator.issues(for: device, homeDirectory: homeDirectory)
            guard !issues.contains(where: { $0.severity == .error }) else { continue }
            let base = aliasName(for: device.name)
            var alias = base
            var suffix = 2
            while used.contains(alias) {
                alias = "\(base)-\(suffix)"
                suffix += 1
            }
            used.insert(alias)
            result.append(Entry(alias: alias, device: device))
        }
        return result
    }

    /// The whole content of `desk_hosts`.
    public static func render(_ entries: [Entry], homeDirectory: String = NSHomeDirectory()) -> String {
        var text = "# Managed by desk. Rewritten whenever devices change; edits here are lost.\n"
        for entry in entries {
            let device = entry.device
            text += "\nHost \(entry.alias)\n    HostName \(device.host)\n"
            if !device.username.isEmpty { text += "    User \(device.username)\n" }
            text += "    Port \(device.port)\n"
            if let identity = device.identityFile, !identity.isEmpty,
               case .success(let path) = DeviceValidator.expandIdentityPath(identity, homeDirectory: homeDirectory),
               !path.contains(where: { $0 == "\"" || $0 == "\\" || $0.isNewline }) {
                text += "    IdentityFile \"\(path)\"\n"
            }
        }
        return text
    }

    /// Literal host names defined by `Host` lines in an ssh config (lowercased; patterns
    /// with `*`, `?` or `!` are ignored). Files it includes are not followed.
    public static func definedHosts(in config: String) -> Set<String> {
        var names: Set<String> = []
        for line in config.split(whereSeparator: \.isNewline) {
            var tokens = line.replacingOccurrences(of: "=", with: " ")
                .split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let keyword = tokens.first, keyword.lowercased() == "host" else { continue }
            tokens.removeFirst()
            for token in tokens {
                let name = token.trimmingCharacters(in: CharacterSet(charactersIn: "\"")).lowercased()
                if !name.isEmpty, !name.contains(where: { "*?!".contains($0) }) { names.insert(name) }
            }
        }
        return names
    }

    /// `config` with the include line added at the top (an `Include` only applies to every
    /// host when it comes before the first `Host`/`Match`). Nil when it is already there.
    public static func addingInclude(to config: String) -> String? {
        let present = config.split(whereSeparator: \.isNewline).contains {
            $0.trimmingCharacters(in: .whitespaces).lowercased() == includeLine.lowercased()
        }
        if present { return nil }
        let header = "# Added by desk: aliases for the devices configured in desk.\n\(includeLine)\n"
        return config.isEmpty ? header : header + "\n" + config
    }
}
