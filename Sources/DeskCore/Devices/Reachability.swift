import Foundation

/// Where a reachability probe should connect.
public enum ProbeEndpoint: Hashable, Sendable {
    /// Probe `host:port` directly.
    case host(String, port: Int)
    /// Resolve the alias with `ssh -G` first (see `SSHConfigOutput`), then probe.
    case alias(String)
}

/// Why a TCP connection attempt did not complete. Only what the network stack reported.
public enum UnreachableReason: String, Sendable, CaseIterable {
    case timedOut, refused, hostNotFound, noRoute, other

    public var label: String {
        switch self {
        case .timedOut: "timed out"
        case .refused: "connection refused"
        case .hostNotFound: "host name not found"
        case .noRoute: "no route to host"
        case .other: "connection failed"
        }
    }
}

/// The result of one reachability check.
public enum ProbeOutcome: Equatable, Sendable {
    /// A TCP handshake with the SSH port completed. Nothing else is known (no auth attempted).
    case reachable
    case unreachable(UnreachableReason)
    /// Checking directly would not test the real path (e.g. the alias uses ProxyJump).
    case indeterminate(String)
    /// The check itself could not run (local network access denied, ssh config unreadable…).
    case failed(String)
}

/// What the scheduler should do with a device, derived from its configuration.
public enum ReachabilityTarget: Equatable, Sendable {
    case notConfigured
    case invalid(String)
    case disabled
    case probe(ProbeEndpoint, interval: TimeInterval)

    public init(device: Device, homeDirectory: String = NSHomeDirectory()) {
        guard device.isConfigured else { self = .notConfigured; return }
        let errors = DeviceValidator.issues(for: device, homeDirectory: homeDirectory).filter { $0.severity == .error }
        if let first = errors.first { self = .invalid(first.message); return }
        guard device.isEnabled else { self = .disabled; return }
        let interval = TimeInterval(Device.clampInterval(device.checkIntervalSeconds))
        if let alias = device.sshAlias, !alias.isEmpty {
            self = .probe(.alias(alias), interval: interval)
        } else {
            self = .probe(.host(device.host, port: device.port), interval: interval)
        }
    }
}

/// The last known reachability of a device. "Unreachable" means a TCP connection to the
/// SSH port did not complete — not that the machine is off.
public enum ReachabilityState: Equatable, Sendable {
    case notConfigured
    case invalid(String)
    case disabled
    /// Scheduled but never checked yet.
    case pending
    case reachable
    case unreachable(UnreachableReason)
    case indeterminate(String)
    case failed(String)
}

/// How a device's status is shown: a label, a colour class and an optional detail line.
public struct DeviceStatusPresentation: Equatable, Sendable {
    public enum Tone: Sendable { case positive, neutral, caution, critical }

    public var label: String
    public var tone: Tone
    public var detail: String?
    /// A check is running; the UI may animate the dot but keeps the last result.
    public var isChecking: Bool

    public init(state: ReachabilityState, isChecking: Bool, hasOpenSession: Bool) {
        self.isChecking = isChecking
        detail = nil
        if hasOpenSession {
            label = "Session open"; tone = .positive
            return
        }
        switch state {
        case .notConfigured: label = "Not configured"; tone = .neutral
        case .invalid(let message): label = "Configuration error"; tone = .critical; detail = message
        case .disabled: label = "Checks off"; tone = .neutral
        case .pending: label = isChecking ? "Checking…" : "Not checked yet"; tone = .neutral
        case .reachable: label = "SSH reachable"; tone = .positive
        case .unreachable(let reason): label = "SSH unreachable"; tone = .caution; detail = reason.label
        case .indeterminate(let message): label = "Reachability unknown"; tone = .neutral; detail = message
        case .failed(let message): label = "Can’t check"; tone = .caution; detail = message
        }
    }
}

public enum RelativeTime {
    /// "just now", "4m ago", "3h ago", "2d ago". Coarse on purpose: it is redrawn rarely.
    public static func short(since date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 45 { return "just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(max(minutes, 1))m ago" }
        let hours = Int(seconds / 3600)
        if hours < 24 { return "\(hours)h ago" }
        return "\(Int(seconds / 86400))d ago"
    }
}
