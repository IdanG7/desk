import AppKit
import DeskCore
import SwiftUI

struct SystemMonitorConfig: Codable, Equatable {
    var showCPU = true
    var showMemory = true
    var showStorage = true
    var showBattery = true
    var showNetwork = true
    var showUptime = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showCPU = try c.decodeIfPresent(Bool.self, forKey: .showCPU) ?? true
        showMemory = try c.decodeIfPresent(Bool.self, forKey: .showMemory) ?? true
        showStorage = try c.decodeIfPresent(Bool.self, forKey: .showStorage) ?? true
        showBattery = try c.decodeIfPresent(Bool.self, forKey: .showBattery) ?? true
        showNetwork = try c.decodeIfPresent(Bool.self, forKey: .showNetwork) ?? true
        showUptime = try c.decodeIfPresent(Bool.self, forKey: .showUptime) ?? true
    }
}

@MainActor
final class SystemMonitorWidgetController: WidgetController {
    static let descriptor = WidgetDescriptor(
        typeID: "system-monitor",
        displayName: "System Monitor",
        summary: "CPU, memory, storage, battery, network and uptime of this Mac",
        symbolName: "gauge.with.dots.needle.33percent",
        defaultSize: CGSize(width: 280, height: 250),
        minimumSize: CGSize(width: 200, height: 150),
        make: { SystemMonitorWidgetController(context: $0) })

    private let context: WidgetContext
    private let sampler = SystemMetricsSampler.shared
    private let host: FirstMouseHostingView<SystemMonitorView>
    private var config: SystemMonitorConfig {
        didSet { host.rootView = SystemMonitorView(sampler: sampler, config: config) }
    }
    private var running = false

    var contentView: NSView { host }

    init(context: WidgetContext) {
        self.context = context
        let config = context.config(or: SystemMonitorConfig())
        self.config = config
        host = FirstMouseHostingView.fixed(SystemMonitorView(sampler: SystemMetricsSampler.shared, config: config))
    }

    func start() {
        guard !running else { return }
        running = true
        sampler.retain()
    }

    func stop() {
        guard running else { return }
        running = false
        sampler.release()
    }

    func makeSettingsView() -> AnyView? {
        AnyView(SystemMonitorSettingsView(config: config) { [weak self] in
            guard let self, self.config != $0 else { return }
            self.config = $0
            self.context.updateConfig($0)
        })
    }
}

// MARK: - Content

struct SystemMonitorView: View {
    let sampler: SystemMetricsSampler
    let config: SystemMonitorConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if config.showCPU {
                MetricRow(label: "CPU", value: sampler.cpu.map(MetricFormat.percent), fraction: sampler.cpu,
                          help: "Share of time all cores were busy (user + system + nice) over the last 2 s.")
            }
            if config.showMemory { memoryRow }
            if config.showStorage { storageRow }
            if config.showBattery { batteryRow }
            if config.showNetwork { networkRow }
            if config.showUptime { uptimeRow }
            if !anyRowShown {
                Text("No rows selected").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .preferredColorScheme(.dark)
    }

    private var anyRowShown: Bool {
        config.showCPU || config.showMemory || config.showStorage || config.showBattery
            || config.showNetwork || config.showUptime
    }

    private var memoryRow: some View {
        let memory = sampler.memory
        return MetricRow(label: "Memory",
                         value: memory.map { MetricFormat.usedOfTotal($0.used, $0.total, base: .binary) },
                         fraction: memory?.usedFraction,
                         help: memory.map { m in
                             MemoryBreakdown.definition + "\n\nApp \(MetricFormat.bytes(m.app, base: .binary)) · "
                                 + "Wired \(MetricFormat.bytes(m.wired, base: .binary)) · "
                                 + "Compressed \(MetricFormat.bytes(m.compressed, base: .binary)) · "
                                 + "Cached \(MetricFormat.bytes(m.cached, base: .binary))"
                         } ?? MemoryBreakdown.definition)
    }

    private var storageRow: some View {
        let storage = sampler.storage
        return MetricRow(label: "Storage",
                         value: storage.map { MetricFormat.usedOfTotal($0.used, $0.total, base: .decimal) },
                         fraction: storage?.usedFraction,
                         help: storage.map {
                             "Home volume. \(MetricFormat.bytes($0.available, base: .decimal)) available "
                                 + "(including purgeable space, as Finder reports it)."
                         } ?? "Home volume")
    }

    @ViewBuilder private var batteryRow: some View {
        switch sampler.battery {
        case .noBattery:
            MetricRow(label: "Battery", value: "No battery", fraction: nil, help: nil, showsBar: false)
        case .battery(let status):
            MetricRow(label: "Battery", value: "\(status.percent)% · \(Self.describe(status.state))",
                      fraction: status.fraction, help: nil)
        case nil:
            MetricRow(label: "Battery", value: nil, fraction: nil, help: nil)
        }
    }

    private var networkRow: some View {
        let value = sampler.network.map {
            "↓ \(MetricFormat.rate($0.received))   ↑ \(MetricFormat.rate($0.sent))"
        }
        return MetricRow(label: "Network", value: value, fraction: nil,
                         help: "Bytes per second over all active non-loopback interfaces.", showsBar: false)
    }

    private var uptimeRow: some View {
        let value = sampler.bootTime.map {
            MetricFormat.uptime(Uptime.seconds(bootTime: $0, now: Date().timeIntervalSince1970))
        }
        return MetricRow(label: "Uptime", value: value, fraction: nil,
                         help: "Time since boot, including time asleep.", showsBar: false)
    }

    private static func describe(_ state: PowerState) -> String {
        switch state {
        case .charging: "Charging"
        case .charged: "Charged"
        case .pluggedIn: "Plugged in"
        case .onBattery: "On battery"
        }
    }
}

/// Label and value on one line, with an optional thin capacity bar beneath.
private struct MetricRow: View {
    let label: String
    /// nil = unavailable, shown as an em dash.
    let value: String?
    /// nil = no bar for this row (or no value yet).
    let fraction: Double?
    let help: String?
    /// Rows with a capacity bar keep the bar's space (empty) while the value is unavailable.
    var showsBar = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(value ?? "—")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(value == nil ? .tertiary : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if showsBar { CapacityBar(fraction: fraction ?? 0) }
        }
        .help(help ?? "")
    }
}

private struct CapacityBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.10))
                Capsule().fill(.white.opacity(0.55))
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

// MARK: - Settings

private struct SystemMonitorSettingsView: View {
    @State var config: SystemMonitorConfig
    let onChange: (SystemMonitorConfig) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Show").font(.system(size: 11)).foregroundStyle(.secondary)
            Toggle("CPU", isOn: $config.showCPU)
            Toggle("Memory", isOn: $config.showMemory)
            Toggle("Storage", isOn: $config.showStorage)
            Toggle("Battery", isOn: $config.showBattery)
            Toggle("Network", isOn: $config.showNetwork)
            Toggle("Uptime", isOn: $config.showUptime)
        }
        .toggleStyle(.checkbox)
        .font(.system(size: 12))
        .onChange(of: config) { _, value in onChange(value) }
    }
}
