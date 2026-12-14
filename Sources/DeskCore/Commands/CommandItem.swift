import Foundation

/// What a command is about. Also drives the default ordering of the palette.
public enum CommandCategory: String, Codable, Sendable, CaseIterable {
    case application, device, terminal, widget, layout, settings, system

    public var displayName: String {
        switch self {
        case .application: "Application"
        case .device: "Device"
        case .terminal: "Terminal"
        case .widget: "Widget"
        case .layout: "Layout"
        case .settings: "Settings"
        case .system: "desk"
        }
    }

    /// Position when no query is typed: desk's own commands first, applications last.
    public var defaultRank: Int {
        switch self {
        case .terminal: 0
        case .device: 1
        case .widget: 2
        case .layout: 3
        case .settings: 4
        case .system: 5
        case .application: 6
        }
    }
}

/// How dangerous performing a command is.
///
/// Every command that runs a shell command line (as opposed to launching an app,
/// opening a window or toggling desk state) must be `.shellCommand`, so the app layer
/// can require explicit confirmation and show exactly what will run.
public enum CommandKind: Codable, Sendable, Hashable {
    /// Navigation, launching an application, toggling desk state.
    case action
    /// Executes `commandLine` in a shell. Never performed without confirmation.
    case shellCommand(commandLine: String)

    public var requiresConfirmation: Bool {
        if case .shellCommand = self { return true }
        return false
    }
}

/// A command the palette can list. Pure data: execution is resolved by `id` in the app.
public struct CommandItem: Identifiable, Codable, Sendable, Hashable {
    /// Stable across launches (recents are stored by id), e.g. "app:com.apple.Safari".
    public var id: String
    public var title: String
    public var subtitle: String?
    /// Extra words the query may match, e.g. "new", "add", a bundle identifier fragment.
    public var keywords: [String]
    public var category: CommandCategory
    /// SF Symbol shown when no file icon is available.
    public var symbolName: String?
    public var kind: CommandKind

    public init(id: String, title: String, subtitle: String? = nil, keywords: [String] = [],
                category: CommandCategory, symbolName: String? = nil, kind: CommandKind = .action) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.keywords = keywords
        self.category = category
        self.symbolName = symbolName
        self.kind = kind
    }
}
