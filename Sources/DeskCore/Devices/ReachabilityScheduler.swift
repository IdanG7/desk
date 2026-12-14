import Foundation

/// Tunables for reachability checking.
public struct ReachabilityPolicy: Equatable, Sendable {
    /// Upper bound of the exponential backoff (unless the device's own interval is longer).
    public var maximumBackoff: TimeInterval = 600
    /// Each delay is stretched by a random 0…jitterFraction, never shortened: no device
    /// is ever checked more often than its configured interval.
    public var jitterFraction: Double = 0.1
    /// A "check now" for a device whose last check started less than this ago is ignored.
    public var manualRefreshCooldown: TimeInterval = 5
    /// How long after wake from sleep to re-check (the network needs a moment).
    public var wakeDelay: TimeInterval = 5
    /// Initial checks are spread over this window so they do not all start at once.
    public var startSpread: TimeInterval = 2
    /// Re-check interval for devices whose reachability cannot be determined directly.
    public var indeterminateRecheck: TimeInterval = 600
    public var maximumConcurrentChecks: Int = 4

    public init() {}
}

/// Deterministic scheduling and state transitions for reachability checks.
///
/// Pure value type: time and randomness are passed in, nothing here touches the network
/// or a clock. The app drives it from a timer and feeds probe results back.
///
/// Lifecycle: `update(targets:)` whenever the device list changes; `activate` when the
/// first devices widget starts or the Mac wakes; `deactivate` when the last widget stops
/// or the Mac sleeps. While inactive nothing is ever due.
public struct ReachabilityScheduler: Sendable {
    public struct Ticket: Hashable, Sendable {
        public let deviceID: UUID
        public let endpoint: ProbeEndpoint
        public let generation: Int
    }

    public struct Entry: Equatable, Sendable {
        public internal(set) var target: ReachabilityTarget
        public internal(set) var state: ReachabilityState
        public internal(set) var isChecking = false
        public internal(set) var lastChecked: Date?
        public internal(set) var consecutiveFailures = 0
        public internal(set) var nextCheck: Date?
        var lastStarted: Date?
        var generation: Int
    }

    public let policy: ReachabilityPolicy
    public private(set) var entries: [UUID: Entry] = [:]
    public private(set) var isActive = false
    private var order: [UUID] = []
    private var generationCounter = 0

    public init(policy: ReachabilityPolicy = ReachabilityPolicy()) {
        self.policy = policy
    }

    // MARK: - Configuration

    /// Applies the current device list. A device whose target changed (address, port,
    /// alias, interval, enabled, validity) starts over: state, failures and history are
    /// reset and any in-flight check for it becomes stale. Removed devices are dropped.
    public mutating func update<R: RandomNumberGenerator>(targets: [(id: UUID, target: ReachabilityTarget)],
                                                          now: Date, rng: inout R) {
        var next: [UUID: Entry] = [:]
        for (id, target) in targets {
            if let existing = entries[id], existing.target == target {
                next[id] = existing
            } else {
                var entry = Entry(target: target, state: Self.initialState(for: target), generation: newGeneration())
                if isActive, case .probe = target {
                    entry.nextCheck = now + Self.unit(&rng) * policy.startSpread
                }
                next[id] = entry
            }
        }
        entries = next
        order = targets.map(\.id)
    }

    // MARK: - Activity

    /// Starts (or resumes) checking: every probe-able device is checked after `delay`
    /// plus a random spread. Failure counts are kept so backoff survives a wake.
    public mutating func activate<R: RandomNumberGenerator>(now: Date, delay: TimeInterval = 0, rng: inout R) {
        isActive = true
        for id in order {
            guard var entry = entries[id], case .probe = entry.target, !entry.isChecking else { continue }
            entry.nextCheck = now + delay + Self.unit(&rng) * policy.startSpread
            entries[id] = entry
        }
    }

    /// Stops checking. In-flight checks become stale (their results will be ignored) and
    /// the caller must cancel them.
    public mutating func deactivate() {
        isActive = false
        for id in order {
            guard var entry = entries[id] else { continue }
            if entry.isChecking {
                entry.isChecking = false
                entry.generation = newGeneration()
            }
            entry.nextCheck = nil
            entries[id] = entry
        }
    }

    // MARK: - Checks

    /// Checks to start now, oldest-due first, never exceeding the concurrency limit.
    /// Each returned device is marked as checking.
    public mutating func takeDueChecks(now: Date) -> [Ticket] {
        guard isActive else { return [] }
        var available = policy.maximumConcurrentChecks - entries.values.count(where: \.isChecking)
        guard available > 0 else { return [] }
        let due = order.enumerated().compactMap { index, id -> (id: UUID, next: Date, index: Int)? in
            guard let entry = entries[id], case .probe = entry.target, !entry.isChecking,
                  let next = entry.nextCheck else { return nil }
            // A wall-clock jump backwards must not postpone checks indefinitely.
            let isDue = next <= now || next.timeIntervalSince(now) > maximumDelay(for: entry.target)
            return isDue ? (id, next, index) : nil
        }.sorted { ($0.next, $0.index) < ($1.next, $1.index) }

        var tickets: [Ticket] = []
        for (id, _, _) in due where available > 0 {
            guard var entry = entries[id], case .probe(let endpoint, _) = entry.target else { continue }
            entry.isChecking = true
            entry.lastStarted = now
            entry.nextCheck = nil
            entries[id] = entry
            tickets.append(Ticket(deviceID: id, endpoint: endpoint, generation: entry.generation))
            available -= 1
        }
        return tickets
    }

    /// Records a finished check. Returns false (and changes nothing) for a stale ticket:
    /// the device was removed, reconfigured, or checking was deactivated meanwhile.
    @discardableResult
    public mutating func complete<R: RandomNumberGenerator>(_ ticket: Ticket, outcome: ProbeOutcome,
                                                            now: Date, rng: inout R) -> Bool {
        guard var entry = entries[ticket.deviceID], entry.generation == ticket.generation, entry.isChecking,
              case .probe(_, let interval) = entry.target else { return false }
        entry.isChecking = false
        entry.lastChecked = now
        let base: TimeInterval
        switch outcome {
        case .reachable:
            entry.state = .reachable
            entry.consecutiveFailures = 0
            base = interval
        case .unreachable(let reason):
            entry.state = .unreachable(reason)
            entry.consecutiveFailures += 1
            base = Self.backoff(interval: interval, failures: entry.consecutiveFailures, policy: policy)
        case .failed(let message):
            entry.state = .failed(message)
            entry.consecutiveFailures += 1
            base = Self.backoff(interval: interval, failures: entry.consecutiveFailures, policy: policy)
        case .indeterminate(let message):
            entry.state = .indeterminate(message)
            entry.consecutiveFailures = 0
            base = max(interval, policy.indeterminateRecheck)
        }
        let jitter = Self.unit(&rng) * policy.jitterFraction
        entry.nextCheck = isActive ? now + base * (1 + jitter) : nil
        entries[ticket.deviceID] = entry
        return true
    }

    /// "Check now". `deviceID` nil means every device. Returns the devices that will be
    /// checked; devices already checking or checked within the cooldown are skipped.
    @discardableResult
    public mutating func requestRefresh(_ deviceID: UUID? = nil, now: Date) -> [UUID] {
        guard isActive else { return [] }
        var accepted: [UUID] = []
        for id in order where deviceID == nil || id == deviceID {
            guard var entry = entries[id], case .probe = entry.target, !entry.isChecking else { continue }
            if let started = entry.lastStarted, now.timeIntervalSince(started) < policy.manualRefreshCooldown,
               now >= started { continue }
            entry.nextCheck = now
            entries[id] = entry
            accepted.append(id)
        }
        return accepted
    }

    /// Whether a ticket still refers to the current check of its device.
    public func isCurrent(_ ticket: Ticket) -> Bool {
        guard let entry = entries[ticket.deviceID] else { return false }
        return entry.isChecking && entry.generation == ticket.generation
    }

    /// When the next check is due, or nil if nothing is scheduled.
    public func nextWake() -> Date? {
        guard isActive else { return nil }
        return entries.values.filter { !$0.isChecking }.compactMap(\.nextCheck).min()
    }

    // MARK: - Policy

    /// Delay before the next check after `failures` consecutive failures:
    /// interval × 2^failures, capped at max(interval, maximumBackoff). Jitter is added on top.
    public static func backoff(interval: TimeInterval, failures: Int, policy: ReachabilityPolicy) -> TimeInterval {
        let cap = max(interval, policy.maximumBackoff)
        let factor = pow(2, Double(min(max(failures, 0), 20)))
        return min(interval * factor, cap)
    }

    private func maximumDelay(for target: ReachabilityTarget) -> TimeInterval {
        guard case .probe(_, let interval) = target else { return .infinity }
        let longest = max(interval, policy.maximumBackoff, policy.indeterminateRecheck)
        return longest * (1 + policy.jitterFraction) + policy.wakeDelay + policy.startSpread + 1
    }

    private static func initialState(for target: ReachabilityTarget) -> ReachabilityState {
        switch target {
        case .notConfigured: .notConfigured
        case .invalid(let message): .invalid(message)
        case .disabled: .disabled
        case .probe: .pending
        }
    }

    /// A value in [0, 1) from one raw draw. Unlike `Double.random(in:using:)` this never
    /// loops (rejection sampling), so a constant test generator is fine.
    static func unit<R: RandomNumberGenerator>(_ rng: inout R) -> Double {
        Double(rng.next() >> 11) * 0x1p-53
    }

    private mutating func newGeneration() -> Int {
        generationCounter += 1
        return generationCounter
    }
}
