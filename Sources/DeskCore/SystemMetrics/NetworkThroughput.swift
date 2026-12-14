/// Cumulative byte counters for one network interface.
public struct InterfaceCounters: Sendable, Equatable {
    public var received: UInt64
    public var sent: UInt64

    public init(received: UInt64, sent: UInt64) {
        self.received = received
        self.sent = sent
    }
}

/// A snapshot of per-interface byte counters.
public struct NetworkCounters: Sendable, Equatable {
    /// Width of the kernel counters the values came from: 64 for `NET_RT_IFLIST2`
    /// (`if_data64`), 32 for `getifaddrs` (`if_data`, `u_int32_t`, wraps every 4 GiB).
    public enum Width: Sendable, Equatable { case bits32, bits64 }

    public var interfaces: [String: InterfaceCounters]
    public var width: Width

    public init(interfaces: [String: InterfaceCounters], width: Width) {
        self.interfaces = interfaces
        self.width = width
    }
}

/// Bytes per second.
public struct NetworkRate: Sendable, Equatable {
    public var received: Double
    public var sent: Double

    public init(received: Double, sent: Double) {
        self.received = received
        self.sent = sent
    }
}

public enum NetworkThroughput {
    /// Throughput summed over the interfaces present in both snapshots.
    ///
    /// - Interfaces that appeared or disappeared between the snapshots are skipped; their
    ///   delta is unknown.
    /// - 32-bit counters are differenced with wrapping arithmetic, which is correct as long as
    ///   fewer than 4 GiB moved on that interface in the interval (≈ 2 GB/s at a 2 s cadence).
    /// - A 64-bit counter that went backwards from above 2^32 means the interface was reset;
    ///   it is skipped. Below 2^32 it is treated as a 32-bit wrap (see `delta`).
    /// - Returns nil for a non-positive interval or when the counter widths differ.
    public static func rate(from old: NetworkCounters, to new: NetworkCounters, interval: Double) -> NetworkRate? {
        guard interval > 0, interval.isFinite, old.width == new.width else { return nil }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        for (name, now) in new.interfaces {
            guard let before = old.interfaces[name] else { continue }
            guard let rx = delta(before.received, now.received, width: new.width),
                  let tx = delta(before.sent, now.sent, width: new.width) else { continue }
            received &+= rx
            sent &+= tx
        }
        return NetworkRate(received: Double(received) / interval, sent: Double(sent) / interval)
    }

    static func delta(_ old: UInt64, _ new: UInt64, width: NetworkCounters.Width) -> UInt64? {
        switch width {
        case .bits32:
            return UInt64(UInt32(truncatingIfNeeded: new) &- UInt32(truncatingIfNeeded: old))
        case .bits64:
            if new >= old { return new - old }
            // Observed on macOS 26: for an unprivileged process the kernel fills the 64-bit
            // `if_data64` byte fields with the 32-bit (wrapping) value. A decrease where both
            // values fit in 32 bits is therefore a wrap, not a reset.
            if old <= UInt64(UInt32.max) {
                return UInt64(UInt32(truncatingIfNeeded: new) &- UInt32(truncatingIfNeeded: old))
            }
            return nil
        }
    }
}
