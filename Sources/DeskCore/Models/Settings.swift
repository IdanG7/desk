import Foundation

/// Application-wide preferences, stored in `settings.json`.
public struct DeskSettings: Codable, Equatable, Sendable, VersionedDocument {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    /// Desktop panels take keyboard focus without making desk the active application.
    /// Applied at launch. See ADR 0001.
    public var nonactivatingPanels: Bool
    /// Global shortcut for the command palette, as a Carbon key code and modifier mask.
    /// nil means the built-in default.
    public var paletteKeyCode: UInt32?
    public var paletteModifiers: UInt32?
    /// Whether the global palette shortcut is registered at all.
    public var paletteShortcutEnabled: Bool
    /// Look of every widget's frame (border, corners, tint).
    public var theme = WidgetTheme()

    public init(nonactivatingPanels: Bool = false, paletteKeyCode: UInt32? = nil,
                paletteModifiers: UInt32? = nil, paletteShortcutEnabled: Bool = true) {
        self.schemaVersion = Self.currentSchemaVersion
        self.nonactivatingPanels = nonactivatingPanels
        self.paletteKeyCode = paletteKeyCode
        self.paletteModifiers = paletteModifiers
        self.paletteShortcutEnabled = paletteShortcutEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        nonactivatingPanels = try c.decodeIfPresent(Bool.self, forKey: .nonactivatingPanels) ?? false
        paletteKeyCode = try c.decodeIfPresent(UInt32.self, forKey: .paletteKeyCode)
        paletteModifiers = try c.decodeIfPresent(UInt32.self, forKey: .paletteModifiers)
        paletteShortcutEnabled = try c.decodeIfPresent(Bool.self, forKey: .paletteShortcutEnabled) ?? true
        theme = try c.decodeIfPresent(WidgetTheme.self, forKey: .theme) ?? WidgetTheme()
    }
}
