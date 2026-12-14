/// The page counters of `host_statistics64(HOST_VM_INFO64)` that the memory breakdown needs.
/// All values are in pages of the host page size.
public struct VMPageCounts: Sendable, Equatable {
    public var free: UInt64
    public var active: UInt64
    public var inactive: UInt64
    public var speculative: UInt64
    public var wired: UInt64
    /// `compressor_page_count`: pages occupied by the compressor (the compressed data itself).
    public var compressed: UInt64
    /// `purgeable_count`: anonymous pages the owner marked as discardable.
    public var purgeable: UInt64
    /// `external_page_count`: file-backed pages (the file cache).
    public var external: UInt64
    /// `internal_page_count`: anonymous (non file-backed) pages.
    public var `internal`: UInt64

    public init(free: UInt64 = 0, active: UInt64 = 0, inactive: UInt64 = 0, speculative: UInt64 = 0,
                wired: UInt64 = 0, compressed: UInt64 = 0, purgeable: UInt64 = 0,
                external: UInt64 = 0, internal: UInt64 = 0) {
        self.free = free
        self.active = active
        self.inactive = inactive
        self.speculative = speculative
        self.wired = wired
        self.compressed = compressed
        self.purgeable = purgeable
        self.external = external
        self.internal = `internal`
    }
}

/// Memory use in bytes.
///
/// Semantics (shown to the user as the memory row's tooltip):
/// - `app`        = (internal − purgeable) pages — anonymous memory of processes
/// - `wired`      = wired pages — kernel and locked memory
/// - `compressed` = compressor pages — RAM holding compressed data
/// - `used`       = app + wired + compressed. This is the formula Activity Monitor uses for
///   "Memory Used"; built from the same public counters it should agree within rounding,
///   but Activity Monitor samples at a different moment and may apply adjustments that are
///   not public, so small differences are expected.
/// - `cached`     = external (file-backed) + purgeable pages. Reclaimable on demand, so it is
///   deliberately NOT counted as used.
public struct MemoryBreakdown: Sendable, Equatable {
    public var total: UInt64
    public var app: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var cached: UInt64

    public var used: UInt64 { app &+ wired &+ compressed }

    /// used / total in 0...1, or nil when the total is unknown.
    public var usedFraction: Double? {
        guard total > 0 else { return nil }
        return min(Double(used) / Double(total), 1)
    }

    public init(pages: VMPageCounts, pageSize: UInt64, physicalMemory: UInt64) {
        let appPages = pages.internal > pages.purgeable ? pages.internal - pages.purgeable : 0
        total = physicalMemory
        app = appPages.multipliedReportingOverflow(by: pageSize).partialValue
        wired = pages.wired.multipliedReportingOverflow(by: pageSize).partialValue
        compressed = pages.compressed.multipliedReportingOverflow(by: pageSize).partialValue
        cached = (pages.external &+ pages.purgeable).multipliedReportingOverflow(by: pageSize).partialValue
    }

    public static let definition = """
        Used = app memory (anonymous − purgeable) + wired + compressed, \
        as Activity Monitor's "Memory Used". File cache and purgeable memory \
        are reclaimable and not counted. May differ slightly from Activity Monitor.
        """
}
