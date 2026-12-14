import Foundation

/// A global keyboard shortcut in Carbon terms: a virtual key code (`kVK_*`, a physical
/// key position) and Carbon modifier flags (`cmdKey`, `optionKey`, …). DeskCore does not
/// import Carbon; the constants are mirrored here and checked against Carbon in tests.
public struct HotKeyCombination: Codable, Sendable, Hashable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    // Carbon modifier flags (HIToolbox/Events.h).
    public static let command: UInt32 = 1 << 8
    public static let shift: UInt32 = 1 << 9
    public static let option: UInt32 = 1 << 11
    public static let control: UInt32 = 1 << 12
    public static let allModifiers = command | shift | option | control

    public static let spaceKeyCode: UInt32 = 0x31

    /// Control-Option-Space. Avoids ⌘Space (Spotlight), ⌃Space (input sources) and
    /// ⌥Space (commonly Raycast / Alfred).
    public static let defaultPalette = HotKeyCombination(keyCode: spaceKeyCode, modifiers: control | option)

    /// A global shortcut needs ⌘, ⌥ or ⌃ (Shift alone would steal ordinary typing),
    /// except on function keys.
    public var isValid: Bool {
        guard modifiers & ~Self.allModifiers == 0 else { return false }
        if Self.functionKeyCodes.contains(keyCode) { return true }
        return modifiers & (Self.command | Self.option | Self.control) != 0
    }

    /// Human-readable form in Apple's modifier order, e.g. "⌃⌥Space", "⇧⌘K".
    /// Letter keys are named by their US-layout position.
    public var displayString: String {
        var text = ""
        if modifiers & Self.control != 0 { text += "⌃" }
        if modifiers & Self.option != 0 { text += "⌥" }
        if modifiers & Self.shift != 0 { text += "⇧" }
        if modifiers & Self.command != 0 { text += "⌘" }
        return text + Self.keyName(for: keyCode)
    }

    public static func keyName(for keyCode: UInt32) -> String {
        keyNames[keyCode] ?? "Key \(keyCode)"
    }

    private static let functionKeyCodes: Set<UInt32> = [
        0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F,
    ]

    // kVK_* values from HIToolbox/Events.h (ANSI positions).
    private static let keyNames: [UInt32: String] = [
        0x00: "A", 0x01: "S", 0x02: "D", 0x03: "F", 0x04: "H", 0x05: "G", 0x06: "Z", 0x07: "X",
        0x08: "C", 0x09: "V", 0x0B: "B", 0x0C: "Q", 0x0D: "W", 0x0E: "E", 0x0F: "R", 0x10: "Y",
        0x11: "T", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x16: "6", 0x17: "5", 0x18: "=",
        0x19: "9", 0x1A: "7", 0x1B: "-", 0x1C: "8", 0x1D: "0", 0x1E: "]", 0x1F: "O", 0x20: "U",
        0x21: "[", 0x22: "I", 0x23: "P", 0x24: "↩", 0x25: "L", 0x26: "J", 0x27: "'", 0x28: "K",
        0x29: ";", 0x2A: "\\", 0x2B: ",", 0x2C: "/", 0x2D: "N", 0x2E: "M", 0x2F: ".", 0x30: "⇥",
        0x31: "Space", 0x32: "`", 0x33: "⌫", 0x35: "⎋",
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6", 0x62: "F7",
        0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
        0x7B: "←", 0x7C: "→", 0x7D: "↓", 0x7E: "↑",
    ]
}
