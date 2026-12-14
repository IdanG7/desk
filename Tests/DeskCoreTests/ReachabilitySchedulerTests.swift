import Foundation
import Testing
@testable import DeskCore

/// A "random" generator that always returns the same value, so delays are exact.
struct FixedRNG: RandomNumberGenerator {
    var value: UInt64 = 0
    mutating func next() -> UInt64 { value }
}

@Suite struct ReachabilitySchedulerTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    let a = UUID()
    let b = UUID()
    var rng = FixedRNG() // 0 → no jitter, no start spread

    func probe(_ host: String = "h", interval: TimeInterval = 60) -> ReachabilityTarget {
        .probe(.host(host, port: 22), interval: interval)
    }

    mutating func activeScheduler(_ targets: [(id: UUID, target: ReachabilityTarget)],
                                  policy: ReachabilityPolicy = ReachabilityPolicy()) -> ReachabilityScheduler {
        var s = ReachabilityScheduler(policy: policy)
        s.update(targets: targets, now: t0, rng: &rng)
        s.activate(now: t0, rng: &rng)
        return s
    }

    @Test mutating func inactiveSchedulerNeverSchedules() {
        var s = ReachabilityScheduler()
        s.update(targets: [(a, probe())], now: t0, rng: &rng)
        #expect(s.takeDueChecks(now: t0 + 10_000).isEmpty)
        #expect(s.nextWake() == nil)
        #expect(s.requestRefresh(now: t0).isEmpty)
        #expect(s.entries[a]?.state == .pending)
    }

    @Test mutating func unconfiguredDisabledAndInvalidAreNeverScheduled() {
        let c = UUID()
        var s = activeScheduler([(a, .notConfigured), (b, .disabled), (c, .invalid("bad"))])
        #expect(s.nextWake() == nil)
        #expect(s.takeDueChecks(now: t0 + 100_000).isEmpty)
        #expect(s.requestRefresh(now: t0).isEmpty)
        #expect(s.entries[a]?.state == .notConfigured)
        #expect(s.entries[b]?.state == .disabled)
        #expect(s.entries[c]?.state == .invalid("bad"))
    }

    @Test mutating func firstCheckIsImmediateThenEveryInterval() throws {
        var s = activeScheduler([(a, probe(interval: 60))])
        #expect(s.nextWake() == t0)
        let tickets = s.takeDueChecks(now: t0)
        #expect(tickets.map(\.deviceID) == [a])
        #expect(s.entries[a]?.isChecking == true)
        #expect(s.takeDueChecks(now: t0).isEmpty) // not twice
        #expect(s.complete(tickets[0], outcome: .reachable, now: t0 + 1, rng: &rng))
        #expect(s.entries[a]?.state == .reachable)
        #expect(s.entries[a]?.lastChecked == t0 + 1)
        #expect(s.nextWake() == t0 + 61)
        #expect(s.takeDueChecks(now: t0 + 60).isEmpty)
        #expect(s.takeDueChecks(now: t0 + 61).count == 1)
    }

    @Test mutating func backoffGrowsAndIsCapped() {
        var s = activeScheduler([(a, probe(interval: 60))])
        var now = t0
        var delays: [TimeInterval] = []
        for _ in 0..<8 {
            let ticket = s.takeDueChecks(now: now)[0]
            s.complete(ticket, outcome: .unreachable(.timedOut), now: now, rng: &rng)
            let next = s.nextWake()!
            delays.append(next.timeIntervalSince(now))
            now = next
        }
        #expect(delays == [120, 240, 480, 600, 600, 600, 600, 600])
        #expect(s.entries[a]?.consecutiveFailures == 8)
        #expect(s.entries[a]?.state == .unreachable(.timedOut))
    }

    @Test func backoffFormula() {
        let p = ReachabilityPolicy()
        #expect(ReachabilityScheduler.backoff(interval: 60, failures: 0, policy: p) == 60)
        #expect(ReachabilityScheduler.backoff(interval: 60, failures: 1, policy: p) == 120)
        #expect(ReachabilityScheduler.backoff(interval: 15, failures: 3, policy: p) == 120)
        #expect(ReachabilityScheduler.backoff(interval: 15, failures: 1000, policy: p) == 600)
        // An interval longer than the cap is never shortened.
        #expect(ReachabilityScheduler.backoff(interval: 3600, failures: 5, policy: p) == 3600)
    }

    @Test mutating func successResetsBackoff() {
        var s = activeScheduler([(a, probe(interval: 60))])
        var ticket = s.takeDueChecks(now: t0)[0]
        s.complete(ticket, outcome: .failed("denied"), now: t0, rng: &rng)
        ticket = s.takeDueChecks(now: t0 + 120)[0]
        s.complete(ticket, outcome: .unreachable(.refused), now: t0 + 120, rng: &rng)
        #expect(s.entries[a]?.consecutiveFailures == 2)
        ticket = s.takeDueChecks(now: t0 + 360)[0]
        s.complete(ticket, outcome: .reachable, now: t0 + 360, rng: &rng)
        #expect(s.entries[a]?.consecutiveFailures == 0)
        #expect(s.nextWake() == t0 + 420)
    }

    @Test mutating func jitterOnlyLengthensDelays() {
        var s = activeScheduler([(a, probe(interval: 100))])
        var maxRNG = FixedRNG(value: .max)
        let ticket = s.takeDueChecks(now: t0)[0]
        s.complete(ticket, outcome: .reachable, now: t0, rng: &maxRNG)
        let delay = s.nextWake()!.timeIntervalSince(t0)
        #expect(delay >= 100 && delay <= 110)
    }

    @Test mutating func indeterminateIsRecheckedRarelyWithoutBackoff() {
        var s = activeScheduler([(a, .probe(.alias("x"), interval: 60))])
        let ticket = s.takeDueChecks(now: t0)[0]
        #expect(ticket.endpoint == .alias("x"))
        s.complete(ticket, outcome: .indeterminate("proxy"), now: t0, rng: &rng)
        #expect(s.entries[a]?.consecutiveFailures == 0)
        #expect(s.nextWake() == t0 + 600)
    }

    @Test mutating func manualRefreshIsImmediateButRateLimited() {
        var s = activeScheduler([(a, probe()), (b, probe("g"))])
        let first = s.takeDueChecks(now: t0)
        #expect(first.count == 2)
        // In flight: refresh ignored.
        #expect(s.requestRefresh(a, now: t0 + 1).isEmpty)
        for ticket in first { s.complete(ticket, outcome: .reachable, now: t0 + 1, rng: &rng) }
        // Within the cooldown after the last start: ignored.
        #expect(s.requestRefresh(a, now: t0 + 3).isEmpty)
        #expect(s.nextWake() == t0 + 61)
        // After the cooldown: accepted and due now, for that device only.
        #expect(s.requestRefresh(a, now: t0 + 6) == [a])
        #expect(s.takeDueChecks(now: t0 + 6).map(\.deviceID) == [a])
        // Button mashing: repeated requests while checking/within cooldown start nothing new.
        for i in 0..<20 { s.requestRefresh(now: t0 + 6 + Double(i) * 0.1) }
        let due = s.takeDueChecks(now: t0 + 8)
        #expect(due.map(\.deviceID) == [b])
    }

    @Test mutating func concurrencyIsBounded() {
        var policy = ReachabilityPolicy()
        policy.maximumConcurrentChecks = 2
        let ids = (0..<5).map { _ in UUID() }
        var s = activeScheduler(ids.map { ($0, probe()) }, policy: policy)
        let first = s.takeDueChecks(now: t0)
        #expect(first.count == 2)
        #expect(s.takeDueChecks(now: t0).isEmpty)
        s.complete(first[0], outcome: .reachable, now: t0 + 1, rng: &rng)
        #expect(s.takeDueChecks(now: t0 + 1).count == 1)
        #expect(s.entries.values.count(where: \.isChecking) == 2)
    }

    @Test mutating func configChangeResetsStateAndInvalidatesInFlightCheck() {
        var s = activeScheduler([(a, probe("old"))])
        let ticket = s.takeDueChecks(now: t0)[0]
        s.update(targets: [(a, probe("new"))], now: t0 + 1, rng: &rng)
        #expect(!s.isCurrent(ticket))
        #expect(s.entries[a]?.state == .pending)
        #expect(s.entries[a]?.isChecking == false)
        #expect(!s.complete(ticket, outcome: .reachable, now: t0 + 2, rng: &rng))
        #expect(s.entries[a]?.state == .pending)
        let next = s.takeDueChecks(now: t0 + 1)
        #expect(next.first?.endpoint == .host("new", port: 22))
    }

    @Test mutating func unchangedConfigKeepsHistory() {
        var s = activeScheduler([(a, probe())])
        let ticket = s.takeDueChecks(now: t0)[0]
        s.complete(ticket, outcome: .unreachable(.refused), now: t0, rng: &rng)
        s.update(targets: [(a, probe()), (b, probe("g"))], now: t0 + 1, rng: &rng)
        #expect(s.entries[a]?.consecutiveFailures == 1)
        #expect(s.entries[a]?.state == .unreachable(.refused))
        #expect(s.entries[b]?.state == .pending)
    }

    @Test mutating func disablingAndRemovingDevices() {
        var s = activeScheduler([(a, probe()), (b, probe("g"))])
        let tickets = s.takeDueChecks(now: t0)
        s.update(targets: [(a, .disabled)], now: t0 + 1, rng: &rng)
        #expect(s.entries[b] == nil)
        #expect(s.entries[a]?.state == .disabled)
        #expect(tickets.allSatisfy { !s.isCurrent($0) })
        #expect(s.nextWake() == nil)
    }

    @Test mutating func sleepStopsEverythingAndWakeRechecksSoon() {
        var s = activeScheduler([(a, probe()), (b, probe("g"))])
        let tickets = s.takeDueChecks(now: t0)
        let ta = tickets.first { $0.deviceID == a }!
        let tb = tickets.first { $0.deviceID == b }!
        s.complete(ta, outcome: .unreachable(.timedOut), now: t0 + 1, rng: &rng)
        s.deactivate() // will sleep
        #expect(!s.isActive)
        #expect(!s.isCurrent(tb))
        #expect(!s.complete(tb, outcome: .reachable, now: t0 + 2, rng: &rng))
        #expect(s.entries.values.allSatisfy { !$0.isChecking && $0.nextCheck == nil })
        #expect(s.takeDueChecks(now: t0 + 10_000).isEmpty)
        #expect(s.nextWake() == nil)

        s.activate(now: t0 + 5000, delay: 5, rng: &rng) // did wake
        #expect(s.nextWake() == t0 + 5005)
        #expect(s.takeDueChecks(now: t0 + 5005).count == 2)
        // The last known result and failure count survive the sleep.
        #expect(s.entries[a]?.state == .unreachable(.timedOut))
        #expect(s.entries[a]?.consecutiveFailures == 1)
    }

    @Test mutating func clockJumpingBackwardsDoesNotStallChecks() {
        var s = activeScheduler([(a, probe(interval: 60))])
        let ticket = s.takeDueChecks(now: t0)[0]
        s.complete(ticket, outcome: .reachable, now: t0, rng: &rng)
        // The wall clock moves back a day: the stored next check is now far in the future.
        #expect(s.takeDueChecks(now: t0 - 86_400).count == 1)
    }

    @Test mutating func startSpreadSpacesInitialChecks() {
        var s = ReachabilityScheduler()
        var maxRNG = FixedRNG(value: .max)
        s.update(targets: [(a, probe())], now: t0, rng: &maxRNG)
        s.activate(now: t0, delay: 1, rng: &maxRNG)
        let wake = s.nextWake()!.timeIntervalSince(t0)
        #expect(wake > 1 && wake <= 3)
    }

    @Test func presentation() {
        typealias P = DeviceStatusPresentation
        #expect(P(state: .notConfigured, isChecking: false, hasOpenSession: false).label == "Not configured")
        #expect(P(state: .notConfigured, isChecking: false, hasOpenSession: false).tone == .neutral)
        #expect(P(state: .reachable, isChecking: false, hasOpenSession: false).tone == .positive)
        let unreachable = P(state: .unreachable(.refused), isChecking: false, hasOpenSession: false)
        #expect(unreachable.label == "SSH unreachable")
        #expect(unreachable.tone == .caution)
        #expect(unreachable.detail == "connection refused")
        #expect(P(state: .invalid("x"), isChecking: false, hasOpenSession: false).tone == .critical)
        #expect(P(state: .unreachable(.timedOut), isChecking: false, hasOpenSession: true).label == "Session open")
        #expect(P(state: .pending, isChecking: true, hasOpenSession: false).label == "Checking…")
        // While re-checking, the previous result stays visible.
        #expect(P(state: .reachable, isChecking: true, hasOpenSession: false).label == "SSH reachable")
        for state in [ReachabilityState.unreachable(.timedOut), .failed("x"), .indeterminate("y")] {
            let label = P(state: state, isChecking: false, hasOpenSession: false).label.lowercased()
            #expect(!label.contains("offline") && !label.contains("powered"))
        }
    }

    @Test func relativeTime() {
        let now = Date(timeIntervalSinceReferenceDate: 100_000)
        #expect(RelativeTime.short(since: now, now: now) == "just now")
        #expect(RelativeTime.short(since: now + 30, now: now) == "just now")
        #expect(RelativeTime.short(since: now - 50, now: now) == "1m ago")
        #expect(RelativeTime.short(since: now - 3599, now: now) == "59m ago")
        #expect(RelativeTime.short(since: now - 3600, now: now) == "1h ago")
        #expect(RelativeTime.short(since: now - 86_400 * 3, now: now) == "3d ago")
    }
}
