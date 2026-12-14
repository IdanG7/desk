import Foundation

/// What kind of machine a device is. Only drives the icon and defaults; never behaviour
/// that matters for security.
public enum DeviceCategory: String, Codable, CaseIterable, Sendable {
    case desktop
    case laptop
    case singleBoardComputer
    case server
    case other

    public var displayName: String {
        switch self {
        case .desktop: "Desktop"
        case .laptop: "Laptop"
        case .singleBoardComputer: "Single-board computer"
        case .server: "Server"
        case .other: "Other"
        }
    }

    /// An unknown category written by a newer build decodes as `.other` instead of
    /// failing the whole device list.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = DeviceCategory(rawValue: raw) ?? .other
    }
}

/// A machine the user can reach over SSH. Holds references only: no passwords, no key
/// material. `identityFile` is a path that is handed to ssh; desk never opens it.
public struct Device: Codable, Equatable, Identifiable, Sendable {
    public static let defaultPort = 22
    public static let defaultCheckInterval = 60
    /// Allowed reachability check intervals, in seconds.
    public static let checkIntervalRange: ClosedRange<Int> = 15...3600
    public static let maximumNameLength = 64
    public static let maximumNotesLength = 4000

    public var id: UUID
    public var name: String
    public var category: DeviceCategory
    /// Free-form operating system label ("Linux", "Windows", "macOS"…). Shown to the user
    /// and used to decide whether a POSIX remote command may be sent (see `SSHCommand`).
    public var osLabel: String
    /// Hostname or IP literal. Empty means not set.
    public var host: String
    /// Remote user name. Empty means "let ssh decide" (ssh_config `User` or the local name).
    public var username: String
    public var port: Int
    /// A `Host` alias from ~/.ssh/config. When set it takes precedence over host/user/port.
    public var sshAlias: String?
    /// Path to a private key, handed to `ssh -i`. A reference only; never read by desk.
    public var identityFile: String?
    /// Directory to change into after connecting (POSIX hosts only, see `SSHCommand`).
    public var remoteDirectory: String?
    public var notes: String
    public var checkIntervalSeconds: Int
    /// Whether desk checks reachability for this device. SSH stays available either way.
    public var isEnabled: Bool

    public init(id: UUID = UUID(), name: String, category: DeviceCategory = .other, osLabel: String = "",
                host: String = "", username: String = "", port: Int = Device.defaultPort,
                sshAlias: String? = nil, identityFile: String? = nil, remoteDirectory: String? = nil,
                notes: String = "", checkIntervalSeconds: Int = Device.defaultCheckInterval,
                isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.category = category
        self.osLabel = osLabel
        self.host = host
        self.username = username
        self.port = port
        self.sshAlias = sshAlias
        self.identityFile = identityFile
        self.remoteDirectory = remoteDirectory
        self.notes = notes
        self.checkIntervalSeconds = checkIntervalSeconds
        self.isEnabled = isEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Device"
        category = try c.decodeIfPresent(DeviceCategory.self, forKey: .category) ?? .other
        osLabel = try c.decodeIfPresent(String.self, forKey: .osLabel) ?? ""
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? Device.defaultPort
        sshAlias = try c.decodeIfPresent(String.self, forKey: .sshAlias)
        identityFile = try c.decodeIfPresent(String.self, forKey: .identityFile)
        remoteDirectory = try c.decodeIfPresent(String.self, forKey: .remoteDirectory)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        checkIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .checkIntervalSeconds)
            ?? Device.defaultCheckInterval
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }

    /// Trims surrounding whitespace, turns empty optionals into nil and clamps numbers.
    /// This is input tidying only: values that are still invalid afterwards are
    /// *rejected* by `DeviceValidator`, never silently repaired.
    public func normalized() -> Device {
        func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        func optional(_ s: String?) -> String? {
            guard let s else { return nil }
            let t = trim(s)
            return t.isEmpty ? nil : t
        }
        var d = self
        d.name = String(trim(name).prefix(Self.maximumNameLength))
        if d.name.isEmpty { d.name = "Device" }
        d.osLabel = trim(osLabel)
        d.host = trim(host)
        d.username = trim(username)
        d.sshAlias = optional(sshAlias)
        d.identityFile = optional(identityFile)
        d.remoteDirectory = optional(remoteDirectory)
        d.notes = String(notes.prefix(Self.maximumNotesLength))
        d.checkIntervalSeconds = Self.clampInterval(checkIntervalSeconds)
        return d
    }

    public static func clampInterval(_ seconds: Int) -> Int {
        min(max(seconds, checkIntervalRange.lowerBound), checkIntervalRange.upperBound)
    }

    /// True when there is something to connect to: an alias or a host. Says nothing
    /// about whether those values are valid — see `DeviceValidator`.
    public var isConfigured: Bool {
        !(sshAlias ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether the label describes a host with a POSIX shell. Deliberately an allow-list:
    /// anything unrecognised (including "Windows" and empty) is treated as non-POSIX.
    public var isPOSIXHost: Bool {
        Self.posixOSLabels.contains(osLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    public static let posixOSLabels: Set<String> = [
        "linux", "macos", "mac os", "os x", "freebsd", "openbsd", "netbsd", "unix",
        "raspberry pi os", "debian", "ubuntu", "fedora", "arch linux", "alpine",
    ]

    /// Suggestions offered by the editor; the label stays free text.
    public static let suggestedOSLabels = ["Linux", "macOS", "Windows", "FreeBSD", "Other"]
}

/// The persisted device list (`devices.json`).
public struct DeviceList: Codable, Equatable, Sendable, VersionedDocument {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var devices: [Device]

    public init(devices: [Device]) {
        schemaVersion = Self.currentSchemaVersion
        self.devices = devices
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        devices = try c.decodeIfPresent([Device].self, forKey: .devices) ?? []
    }

    /// Normalises every device and drops duplicate ids (first wins). Applied after loading.
    public func validated() -> DeviceList {
        var seen = Set<UUID>()
        var copy = self
        copy.devices = devices.compactMap { seen.insert($0.id).inserted ? $0.normalized() : nil }
        return copy
    }

    /// The first-run list: three placeholders with stable ids and no connection details.
    /// Nothing about their addresses, users or availability is assumed.
    public static let defaults = DeviceList(devices: [
        Device(id: UUID(uuidString: "6D65736B-0001-4000-8000-000000000001")!,
               name: "Desktop PC", category: .desktop, osLabel: "Windows"),
        Device(id: UUID(uuidString: "6D65736B-0001-4000-8000-000000000002")!,
               name: "Raspberry Pi", category: .singleBoardComputer, osLabel: "Linux"),
        Device(id: UUID(uuidString: "6D65736B-0001-4000-8000-000000000003")!,
               name: "Home VPS", category: .server, osLabel: "Linux"),
    ])
}
