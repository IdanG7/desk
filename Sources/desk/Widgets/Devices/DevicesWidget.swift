import AppKit
import DeskCore
import SwiftUI

/// Lists the user's devices with SSH reachability and one-click SSH.
@MainActor
final class DevicesWidgetController: WidgetController {
    static let descriptor = WidgetDescriptor(
        typeID: "devices",
        displayName: "Devices",
        summary: "Your machines: SSH reachability and one-click SSH",
        symbolName: "server.rack",
        defaultSize: CGSize(width: 280, height: 176),
        minimumSize: CGSize(width: 220, height: 120),
        make: { DevicesWidgetController(context: $0) })

    private let context: WidgetContext
    private let service: DeviceService
    private var isStarted = false
    let contentView: NSView

    init(context: WidgetContext) {
        self.context = context
        // The actions need only app-lifetime services, not the controller.
        let services = context.services
        let service = services.devices
        self.service = service
        contentView = FirstMouseHostingView.fixed(DevicesWidgetView(service: service, actions: DevicesWidgetActions(
            connect: { service.connect($0, services: services) },
            configure: { DeviceEditor.show(device: service.device($0), service: service) },
            add: { DeviceEditor.show(device: nil, service: service) },
            refresh: { service.refresh() })))
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        service.acquire(services: context.services)
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        service.release()
    }
}

struct DevicesWidgetActions {
    var connect: (UUID) -> Void = { _ in }
    var configure: (UUID) -> Void = { _ in }
    var add: () -> Void = {}
    var refresh: () -> Void = {}
}

struct DevicesWidgetView: View {
    let service: DeviceService
    let actions: DevicesWidgetActions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if service.devices.isEmpty {
                emptyState
            } else {
                // Relative times are redrawn every 30 s, not every second.
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 1) {
                            ForEach(service.devices) { device in
                                DeviceRow(device: device,
                                          status: service.presentation(for: device.id),
                                          lastChecked: service.lastChecked(device.id),
                                          sshBlockedReason: service.sshBlockedReason(for: device),
                                          now: timeline.date,
                                          connect: { actions.connect(device.id) },
                                          configure: { actions.configure(device.id) })
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }
            }
            if let notice = service.notice {
                Text(notice)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
        }
        .padding(.bottom, 4)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 2) {
            Text("Devices")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            IconButton(symbol: "plus", help: "Add device", action: actions.add)
            IconButton(symbol: "arrow.clockwise", help: "Check now", action: actions.refresh)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 26)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Text("No devices").font(.system(size: 12)).foregroundStyle(.secondary)
            Button("Add Device", action: actions.add).controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DeviceRow: View {
    let device: Device
    let status: DeviceStatusPresentation
    let lastChecked: Date?
    let sshBlockedReason: String?
    let now: Date
    let connect: () -> Void
    let configure: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: Self.symbol(for: device.category))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                statusLine
            }
            Spacer(minLength: 4)
            if device.isConfigured {
                // Disabled controls show no tooltip, so the reason lives on a wrapper.
                ZStack {
                    IconButton(symbol: "terminal", help: "Open SSH session", action: connect)
                        .disabled(sshBlockedReason != nil)
                }
                .contentShape(Rectangle())
                .help(sshBlockedReason ?? "Open SSH session")
            } else {
                Button("Set up", action: configure)
                    .controlSize(.mini)
                    .help("Add a host or SSH alias for this device")
            }
            IconButton(symbol: "gearshape", help: "Configure", action: configure)
        }
        .padding(.horizontal, 6)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(hovering ? 0.05 : 0)))
        .onHover { hovering = $0 }
    }

    private var statusLine: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Self.color(for: status.tone))
                .frame(width: 6, height: 6)
                .opacity(status.isChecking ? 0.4 : 1)
            Text(status.label)
            if let lastChecked, device.isEnabled {
                Text("·")
                Text(RelativeTime.short(since: lastChecked, now: now))
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .help(status.detail ?? status.label)
    }

    static func symbol(for category: DeviceCategory) -> String {
        switch category {
        case .desktop: "desktopcomputer"
        case .laptop: "laptopcomputer"
        case .singleBoardComputer: "cpu"
        case .server: "server.rack"
        case .other: "network"
        }
    }

    static func color(for tone: DeviceStatusPresentation.Tone) -> Color {
        switch tone {
        case .positive: Color(red: 0.30, green: 0.78, blue: 0.45)
        case .neutral: Color(white: 0.55)
        case .caution: Color(red: 0.95, green: 0.68, blue: 0.25)
        case .critical: Color(red: 0.92, green: 0.36, blue: 0.33)
        }
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
    }
}
