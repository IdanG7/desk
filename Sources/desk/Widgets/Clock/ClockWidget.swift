import AppKit
import DeskCore
import Observation
import SwiftUI

/// Display state shared between the controller and the SwiftUI view.
@MainActor
@Observable
final class ClockModel {
    var config: ClockConfig { didSet { rebuildFormatter() } }
    var now: Date
    private(set) var formatter: ClockFormatter

    init(config: ClockConfig, now: Date = Date()) {
        self.config = config
        self.now = now
        formatter = ClockFormatter(config: config)
    }

    /// Re-reads locale and time zone, which the system may have changed.
    func rebuildFormatter() {
        formatter = ClockFormatter(config: config, locale: .current, timeZone: .current)
    }
}

@MainActor
final class ClockWidgetController: WidgetController {
    static let descriptor = WidgetDescriptor(
        typeID: "clock",
        displayName: "Clock",
        summary: "Local time and date",
        symbolName: "clock",
        defaultSize: CGSize(width: 320, height: 110),
        minimumSize: CGSize(width: 140, height: 60),
        defaultBackgroundOpacity: 0,
        make: { ClockWidgetController(context: $0) })

    private let context: WidgetContext
    private let model: ClockModel
    private var tickTask: Task<Void, Never>?
    private var observer: ClockSystemObserver?
    private var running = false
    let contentView: NSView

    init(context: WidgetContext) {
        self.context = context
        model = ClockModel(config: context.config(or: ClockConfig()))
        contentView = FirstMouseHostingView.fixed(ClockView(model: model))
    }

    func start() {
        guard !running else { return }
        running = true
        observer = ClockSystemObserver { [weak self] in self?.systemChanged() }
        refresh()
        scheduleNextTick()
    }

    func stop() {
        running = false
        tickTask?.cancel()
        tickTask = nil
        observer?.invalidate()
        observer = nil
    }

    func makeSettingsView() -> AnyView? {
        AnyView(ClockSettingsView(config: model.config) { [weak self] in self?.apply($0) })
    }

    // MARK: - Updates

    private func apply(_ config: ClockConfig) {
        guard config != model.config else { return }
        let secondsChanged = config.showSeconds != model.config.showSeconds
        model.config = config
        context.updateConfig(config)
        guard running else { return }
        model.now = Date()
        if secondsChanged { scheduleNextTick() }
    }

    /// System time zone, clock, locale or wake: refresh now and realign the timer.
    private func systemChanged() {
        guard running else { return }
        // `TimeZone.current` is cached; drop the cache so the new zone is picked up.
        NSTimeZone.resetSystemTimeZone()
        model.rebuildFormatter()
        refresh()
        scheduleNextTick()
    }

    private func refresh() { model.now = Date() }

    /// Sleeps until the next display boundary, updates, and repeats. No fixed-rate timer:
    /// without seconds the process wakes once a minute.
    private func scheduleNextTick() {
        tickTask?.cancel()
        guard running else { return }
        let showSeconds = model.config.showSeconds
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                let fire = ClockSchedule.nextFire(after: Date(), showSeconds: showSeconds)
                let delay = max(fire.timeIntervalSinceNow, 0.001)
                let tolerance: Duration = showSeconds ? .milliseconds(50) : .milliseconds(500)
                do { try await Task.sleep(for: .seconds(delay), tolerance: tolerance) } catch { return }
                guard let self, self.running, !Task.isCancelled else { return }
                self.refresh()
            }
        }
    }
}

/// Forwards system time, locale and wake notifications.
/// Notifications may arrive on any thread, so the selector is `nonisolated` and hops to the main actor.
@MainActor
private final class ClockSystemObserver: NSObject {
    /// A `let` of Sendable type, so the `nonisolated` selector below may read it.
    private let handler: @MainActor @Sendable () -> Void

    init(handler: @escaping @MainActor @Sendable () -> Void) {
        self.handler = handler
        super.init()
        let center = NotificationCenter.default
        for name in [NSNotification.Name.NSSystemTimeZoneDidChange,
                     NSNotification.Name.NSSystemClockDidChange,
                     NSLocale.currentLocaleDidChangeNotification] {
            center.addObserver(self, selector: #selector(changed), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(changed), name: NSWorkspace.didWakeNotification, object: nil)
    }

    func invalidate() {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private nonisolated func changed(_ note: Notification) {
        Task { @MainActor [handler] in handler() }
    }
}

// MARK: - View

private extension ClockAlignment {
    var horizontal: HorizontalAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
    var frame: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
    var text: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

private extension ClockFontDesign {
    var design: Font.Design {
        switch self {
        case .default: .default
        case .rounded: .rounded
        case .monospaced: .monospaced
        case .serif: .serif
        }
    }
}

struct ClockView: View {
    let model: ClockModel

    var body: some View {
        let config = model.config
        let now = model.now
        let formatter = model.formatter
        let secondary = max(11, config.timeFontSize * 0.28)
        VStack(alignment: config.alignment.horizontal, spacing: 2) {
            Text(formatter.timeString(now))
                .font(.system(size: config.timeFontSize, weight: .light, design: config.fontDesign.design))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .minimumScaleFactor(0.25)
            if config.showDate || config.showTimeZone {
                Text(secondaryLine(config: config, now: now, formatter: formatter))
                    .font(.system(size: secondary, weight: .regular, design: config.fontDesign.design))
                    .foregroundStyle(.white.opacity(0.70))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .multilineTextAlignment(config.alignment.text)
        .shadow(color: .black.opacity(0.55), radius: 4, x: 0, y: 1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: config.alignment.frame)
        .preferredColorScheme(.dark)
    }

    private func secondaryLine(config: ClockConfig, now: Date, formatter: ClockFormatter) -> String {
        var parts: [String] = []
        if config.showDate { parts.append(formatter.dateString(now)) }
        if config.showTimeZone { parts.append(formatter.zoneString(now)) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Settings

private struct ClockSettingsView: View {
    @State var config: ClockConfig
    let onChange: (ClockConfig) -> Void

    init(config: ClockConfig, onChange: @escaping (ClockConfig) -> Void) {
        _config = State(initialValue: config)
        self.onChange = onChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Hours") {
                Picker("Hours", selection: $config.hourCycle) {
                    Text("System").tag(ClockHourCycle.system)
                    Text("12-hour").tag(ClockHourCycle.twelveHour)
                    Text("24-hour").tag(ClockHourCycle.twentyFourHour)
                }
            }
            Toggle("Show seconds", isOn: $config.showSeconds)
            Toggle("Show date", isOn: $config.showDate)
            Toggle("Show time zone", isOn: $config.showTimeZone)
            row("Align") {
                Picker("Align", selection: $config.alignment) {
                    Image(systemName: "text.alignleft").tag(ClockAlignment.leading)
                    Image(systemName: "text.aligncenter").tag(ClockAlignment.center)
                    Image(systemName: "text.alignright").tag(ClockAlignment.trailing)
                }
                .pickerStyle(.segmented)
            }
            row("Font") {
                Picker("Font", selection: $config.fontDesign) {
                    Text("Default").tag(ClockFontDesign.default)
                    Text("Rounded").tag(ClockFontDesign.rounded)
                    Text("Monospaced").tag(ClockFontDesign.monospaced)
                    Text("Serif").tag(ClockFontDesign.serif)
                }
            }
            Stepper(value: $config.timeFontSize, in: ClockConfig.timeFontSizeRange, step: 2) {
                Text("Time size: \(Int(config.timeFontSize)) pt").font(.system(size: 12))
            }
        }
        .font(.system(size: 12))
        .onChange(of: config) { _, value in onChange(value) }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
            content().labelsHidden().controlSize(.small)
        }
    }
}
