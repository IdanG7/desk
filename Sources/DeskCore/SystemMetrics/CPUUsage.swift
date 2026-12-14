/// Cumulative CPU tick counters for the whole host, as reported by
/// `host_statistics(HOST_CPU_LOAD_INFO)` (`natural_t`, i.e. 32-bit, wrapping).
public struct CPUTicks: Sendable, Equatable {
    public var user: UInt32
    public var system: UInt32
    public var idle: UInt32
    public var nice: UInt32

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

public enum CPUUsage {
    /// Fraction of time (0...1) the CPUs were busy between two snapshots:
    /// (user + system + nice) / (user + system + nice + idle), over the tick deltas.
    ///
    /// The counters are 32-bit and wrap, so deltas use wrapping subtraction: a counter that
    /// wrapped once between samples still yields the right delta. Returns nil when no ticks
    /// elapsed (samples taken too close together, or identical snapshots) — "unknown", not 0 %.
    public static func busyFraction(from old: CPUTicks, to new: CPUTicks) -> Double? {
        let user = Double(new.user &- old.user)
        let system = Double(new.system &- old.system)
        let nice = Double(new.nice &- old.nice)
        let idle = Double(new.idle &- old.idle)
        let busy = user + system + nice
        let total = busy + idle
        guard total > 0 else { return nil }
        return min(max(busy / total, 0), 1)
    }
}
