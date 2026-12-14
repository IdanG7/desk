import Foundation

/// Locale-independent, compact formatting for the system monitor.
public enum MetricFormat {
    public enum ByteBase: Sendable {
        /// Powers of 1000 — what Finder and `df -H` use for disk capacity.
        case decimal
        /// Powers of 1024 — how Activity Monitor reports memory. Labelled "KB/MB/GB"
        /// as macOS does in Activity Monitor, not "KiB/MiB/GiB".
        case binary

        var factor: Double { self == .decimal ? 1000 : 1024 }
    }

    private static let units = ["B", "KB", "MB", "GB", "TB", "PB"]

    /// Splits a byte count into a scaled value and its unit, e.g. 1_500_000 → (1.5, "MB").
    public static func scale(_ bytes: Double, base: ByteBase) -> (value: Double, unit: String) {
        var value = max(bytes, 0)
        var index = 0
        while value >= base.factor, index < units.count - 1 {
            value /= base.factor
            index += 1
        }
        return (value, units[index])
    }

    /// "512 B", "1.5 MB", "12.3 GB", "494 GB": one decimal below 100, none above.
    public static func bytes(_ bytes: UInt64, base: ByteBase) -> String {
        let (value, unit) = scale(Double(bytes), base: base)
        return "\(number(value, wholeUnit: unit == "B")) \(unit)"
    }

    /// "9.8 / 16 GB" — both values in the unit of the total.
    public static func usedOfTotal(_ used: UInt64, _ total: UInt64, base: ByteBase) -> String {
        let (totalValue, unit) = scale(Double(total), base: base)
        let divisor = totalValue > 0 ? Double(total) / totalValue : 1
        let usedValue = Double(used) / divisor
        return "\(number(usedValue, wholeUnit: unit == "B")) / \(number(totalValue, wholeUnit: unit == "B")) \(unit)"
    }

    /// Network rate in decimal units: "0 B/s", "34 KB/s", "1.2 MB/s".
    public static func rate(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite else { return "—" }
        let (value, unit) = scale(bytesPerSecond, base: .decimal)
        if unit == "B" || unit == "KB" { return "\(Int(value.rounded())) \(unit)/s" }
        return "\(number(value, wholeUnit: false)) \(unit)/s"
    }

    /// "23%" from a 0...1 fraction.
    public static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }

    /// Compact uptime: "3d 4h", "4h 12m", "12m", "<1m". Negative input is treated as zero.
    public static func uptime(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m" }
        return "<1m"
    }

    private static func number(_ value: Double, wholeUnit: Bool) -> String {
        if wholeUnit || value >= 100 { return String(Int(value.rounded())) }
        let rounded = (value * 10).rounded() / 10
        if rounded >= 100 { return String(Int(rounded)) }
        if rounded == rounded.rounded(), rounded >= 10 { return String(Int(rounded)) }
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rounded)
    }
}

public enum Uptime {
    /// Wall-clock seconds since boot (includes time asleep), clamped at zero.
    public static func seconds(bootTime: Double, now: Double) -> Double { max(now - bootTime, 0) }
}
