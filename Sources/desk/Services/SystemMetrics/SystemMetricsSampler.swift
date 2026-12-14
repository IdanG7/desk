import AppKit
import DeskCore
import Observation

/// The one shared sampler behind every system-monitor widget.
///
/// Reference counted: it samples only while at least one widget holds it (`retain()` from a
/// controller's `start()`, `release()` from `stop()`). The kernel calls run on the concurrent
/// executor (`@concurrent`), never on the main thread; results are published here on the
/// main actor. A nil property means "unavailable" (not sampled yet, no delta yet, or the
/// call failed) and is shown as "—".
@MainActor
@Observable
final class SystemMetricsSampler {
    static let shared = SystemMetricsSampler()

    /// CPU busy fraction 0...1 over the last interval.
    private(set) var cpu: Double?
    private(set) var memory: MemoryBreakdown?
    private(set) var storage: StorageUsage?
    private(set) var battery: BatteryReading?
    private(set) var network: NetworkRate?
    /// Boot time (seconds since 1970); uptime is derived from it at display time.
    private(set) var bootTime: Double?

    static let fastInterval: Duration = .seconds(2)     // CPU, network
    static let mediumInterval: Duration = .seconds(5)   // memory
    static let slowInterval: Duration = .seconds(45)    // storage, battery, boot time

    @ObservationIgnored private var holders = 0
    @ObservationIgnored private var loops: [Task<Void, Never>] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Delta baselines. Cleared on start and on wake so no rate spans a sleep.
    @ObservationIgnored private var cpuBaseline: CPUTicks?
    @ObservationIgnored private var networkBaseline: (counters: NetworkCounters, time: ContinuousClock.Instant)?
    /// Bumped whenever baselines are discarded; a sample that was in flight across the
    /// bump is dropped instead of being used as a baseline.
    @ObservationIgnored private var generation = 0

    private init() {}

    func retain() {
        holders += 1
        if holders == 1 { begin() }
    }

    func release() {
        guard holders > 0 else { return }
        holders -= 1
        if holders == 0 { end() }
    }

    // MARK: - Lifecycle

    private func begin() {
        Log.widgets.debug("system metrics sampling started")
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SystemMetricsSampler.shared.pauseForSleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SystemMetricsSampler.shared.resumeAfterWake() }
            },
        ]
        startLoops()
    }

    private func end() {
        Log.widgets.debug("system metrics sampling stopped")
        stopLoops()
        let center = NSWorkspace.shared.notificationCenter
        observers.forEach(center.removeObserver)
        observers = []
        cpu = nil
        memory = nil
        storage = nil
        battery = nil
        network = nil
        bootTime = nil
    }

    private func pauseForSleep() {
        guard holders > 0 else { return }
        Log.widgets.debug("system metrics paused for sleep")
        stopLoops()
    }

    private func resumeAfterWake() {
        guard holders > 0 else { return }
        Log.widgets.debug("system metrics resumed after wake")
        stopLoops()
        // The rates computed across a sleep are meaningless: show "—" until a fresh delta.
        cpu = nil
        network = nil
        startLoops()
    }

    private func startLoops() {
        discardBaselines()
        loops = [
            loop(every: Self.fastInterval, tolerance: .milliseconds(500)) { await $0.sampleFast() },
            loop(every: Self.mediumInterval, tolerance: .seconds(1)) { await $0.sampleMemory() },
            loop(every: Self.slowInterval, tolerance: .seconds(10)) { await $0.sampleSlow() },
        ]
    }

    private func stopLoops() {
        loops.forEach { $0.cancel() }
        loops = []
        discardBaselines()
    }

    private func discardBaselines() {
        generation += 1
        cpuBaseline = nil
        networkBaseline = nil
    }

    private func loop(every interval: Duration, tolerance: Duration,
                      _ body: @escaping @MainActor (SystemMetricsSampler) async -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await body(self)
                try? await Task.sleep(for: interval, tolerance: tolerance)
            }
        }
    }

    // MARK: - Sampling

    private func sampleFast() async {
        let started = generation
        let (ticks, counters, now) = await Self.collectFast()
        guard started == generation, !Task.isCancelled else { return }

        if let ticks {
            if let baseline = cpuBaseline { cpu = CPUUsage.busyFraction(from: baseline, to: ticks) ?? cpu }
            cpuBaseline = ticks
        } else {
            cpu = nil
            cpuBaseline = nil
        }

        if let counters {
            if let baseline = networkBaseline {
                let seconds = (now - baseline.time) / .seconds(1)
                network = NetworkThroughput.rate(from: baseline.counters, to: counters, interval: seconds)
            }
            networkBaseline = (counters, now)
        } else {
            network = nil
            networkBaseline = nil
        }
    }

    private func sampleMemory() async {
        let value = await Self.collectMemory()
        guard !Task.isCancelled else { return }
        memory = value
    }

    private func sampleSlow() async {
        let (storage, battery, boot) = await Self.collectSlow()
        guard !Task.isCancelled else { return }
        self.storage = storage
        self.battery = battery
        bootTime = boot
    }

    @concurrent
    private nonisolated static func collectFast() async -> (CPUTicks?, NetworkCounters?, ContinuousClock.Instant) {
        (SystemMetricsCollectors.cpuTicks(), SystemMetricsCollectors.networkCounters(), .now)
    }

    @concurrent
    private nonisolated static func collectMemory() async -> MemoryBreakdown? {
        SystemMetricsCollectors.memory()
    }

    @concurrent
    private nonisolated static func collectSlow() async -> (StorageUsage?, BatteryReading?, Double?) {
        (SystemMetricsCollectors.storage(), SystemMetricsCollectors.battery(), SystemMetricsCollectors.bootTime())
    }
}
