import AppKit
import DeskCore
import SwiftUI

/// The live half of a widget: owns its content view and any runtime work.
/// One controller exists per widget instance for as long as that instance is on the desktop.
@MainActor
protocol WidgetController: AnyObject {
    /// The widget's content. Created once; it is re-parented, never recreated, when
    /// the widget moves, resizes or enters edit mode.
    var contentView: NSView { get }
    /// The view that should receive keyboard input when the widget is focused.
    var preferredFirstResponder: NSView? { get }
    /// Begin timers, sessions and other runtime work.
    func start()
    /// Stop all runtime work. Called exactly once, when the widget is removed or desk quits.
    func stop()
    /// A sentence describing what would be lost if the widget were removed now
    /// (e.g. running processes), or nil when removal needs no confirmation.
    func removalWarning() -> String?
    /// Widget-specific settings, shown beneath the common ones.
    func makeSettingsView() -> AnyView?
    /// True when the content shows a context menu of its own on right-click (web pages,
    /// text). desk's widget menu then needs Option-right-click.
    var hasOwnContextMenu: Bool { get }
}

extension WidgetController {
    var preferredFirstResponder: NSView? { nil }
    func start() {}
    func stop() {}
    func removalWarning() -> String? { nil }
    func makeSettingsView() -> AnyView? { nil }
    var hasOwnContextMenu: Bool { false }
}

/// Static description of a widget type.
struct WidgetDescriptor {
    let typeID: String
    let displayName: String
    let summary: String
    let symbolName: String
    let defaultSize: CGSize
    let minimumSize: CGSize
    var maximumSize: CGSize? = nil
    /// Background opacity for new instances (0 = no panel background).
    var defaultBackgroundOpacity: Double = 1
    let make: @MainActor (WidgetContext) -> WidgetController
}

/// What a controller is given: its identity, its persisted configuration and shared services.
@MainActor
final class WidgetContext {
    let instanceID: UUID
    let services: AppServices
    private unowned let manager: WidgetManager

    init(instanceID: UUID, services: AppServices, manager: WidgetManager) {
        self.instanceID = instanceID
        self.services = services
        self.manager = manager
    }

    /// The instance's stored configuration decoded as `T`, or `fallback` if absent or incompatible.
    func config<T: Codable>(_ type: T.Type = T.self, or fallback: @autoclosure () -> T) -> T {
        manager.instance(instanceID)?.config.decode(type, or: fallback()) ?? fallback()
    }

    /// Stores new configuration; it is persisted with the layout.
    func updateConfig<T: Encodable>(_ value: T) {
        manager.updateConfig(of: instanceID, to: value)
    }
}

@MainActor
final class WidgetRegistry {
    private(set) var descriptors: [WidgetDescriptor] = []

    func register(_ descriptor: WidgetDescriptor) {
        precondition(!descriptors.contains { $0.typeID == descriptor.typeID },
                     "duplicate widget type \(descriptor.typeID)")
        descriptors.append(descriptor)
    }

    func descriptor(for typeID: String) -> WidgetDescriptor? {
        descriptors.first { $0.typeID == typeID }
    }
}
