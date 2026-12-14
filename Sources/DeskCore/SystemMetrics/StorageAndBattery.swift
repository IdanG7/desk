/// Capacity of a volume in bytes.
public struct StorageUsage: Sendable, Equatable {
    public var total: UInt64
    /// Space available for "important" usage (see the collector for why not raw free space).
    public var available: UInt64

    public init(total: UInt64, available: UInt64) {
        self.total = total
        self.available = available
    }

    public var used: UInt64 { total > available ? total - available : 0 }

    public var usedFraction: Double? {
        guard total > 0 else { return nil }
        return min(Double(used) / Double(total), 1)
    }
}

public enum PowerState: Sendable, Equatable {
    case charging
    /// On external power and full.
    case charged
    /// On external power, not charging and not reported full (e.g. optimised charging hold).
    case pluggedIn
    case onBattery
}

public struct BatteryStatus: Sendable, Equatable {
    /// 0...100.
    public var percent: Int
    public var state: PowerState

    public init(percent: Int, state: PowerState) {
        self.percent = percent
        self.state = state
    }

    /// Builds a status from IOKit power-source values. Returns nil if the capacity values
    /// make no sense (missing or non-positive maximum) — never a guessed percentage.
    public init?(currentCapacity: Int?, maxCapacity: Int?, isCharging: Bool, isCharged: Bool, onExternalPower: Bool) {
        guard let current = currentCapacity, let maximum = maxCapacity, maximum > 0, current >= 0 else { return nil }
        percent = min(Int((Double(current) / Double(maximum) * 100).rounded()), 100)
        if isCharging {
            state = .charging
        } else if onExternalPower {
            state = isCharged ? .charged : .pluggedIn
        } else {
            state = .onBattery
        }
    }

    public var fraction: Double { Double(percent) / 100 }
}

/// A battery reading: a Mac without an internal battery is a real, distinct answer.
public enum BatteryReading: Sendable, Equatable {
    case noBattery
    case battery(BatteryStatus)
}
