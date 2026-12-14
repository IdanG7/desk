import Foundation

/// An sRGB colour stored as "#RRGGBB".
public struct HexColor: Codable, Equatable, Sendable {
    public var red: Double, green: Double, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        func clamp(_ v: Double) -> Double { min(max(v.isFinite ? v : 0, 0), 1) }
        self.red = clamp(red); self.green = clamp(green); self.blue = clamp(blue)
    }

    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy(\.isHexDigit), let value = UInt32(text, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    public var hex: String {
        func byte(_ v: Double) -> Int { Int((v * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = HexColor(hex: text) ?? .white
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }

    public static let white = HexColor(red: 1, green: 1, blue: 1)
}

/// How every widget's frame looks. Applies to all widgets; each widget's own background
/// opacity (edit mode › gear) still scales the surface and tint.
public struct WidgetTheme: Codable, Equatable, Sendable {
    public static let borderWidthRange: ClosedRange<Double> = 0...6
    public static let cornerRadiusRange: ClosedRange<Double> = 0...24
    public static let tintOpacityRange: ClosedRange<Double> = 0...0.8

    public var borderWidth: Double = 0
    public var borderColor: HexColor = .white
    public var borderOpacity: Double = 0.35
    public var cornerRadius: Double = 10
    public var tintColor: HexColor = HexColor(red: 0, green: 0, blue: 0)
    public var tintOpacity: Double = 0

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func clamped(_ key: CodingKeys, _ fallback: Double, _ range: ClosedRange<Double>) throws -> Double {
            let value = try c.decodeIfPresent(Double.self, forKey: key) ?? fallback
            return value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
        }
        borderWidth = try clamped(.borderWidth, 0, Self.borderWidthRange)
        borderColor = try c.decodeIfPresent(HexColor.self, forKey: .borderColor) ?? .white
        borderOpacity = try clamped(.borderOpacity, 0.35, 0...1)
        cornerRadius = try clamped(.cornerRadius, 10, Self.cornerRadiusRange)
        tintColor = try c.decodeIfPresent(HexColor.self, forKey: .tintColor) ?? HexColor(red: 0, green: 0, blue: 0)
        tintOpacity = try clamped(.tintOpacity, 0, Self.tintOpacityRange)
    }

    public struct Preset: Identifiable, Sendable {
        public let name: String
        public let theme: WidgetTheme
        public var id: String { name }
    }

    private static func make(border: Double, _ borderHex: String, _ borderOpacity: Double, radius: Double,
                             tint: String, _ tintOpacity: Double) -> WidgetTheme {
        var theme = WidgetTheme()
        theme.borderWidth = border
        theme.borderColor = HexColor(hex: borderHex) ?? .white
        theme.borderOpacity = borderOpacity
        theme.cornerRadius = radius
        theme.tintColor = HexColor(hex: tint) ?? .white
        theme.tintOpacity = tintOpacity
        return theme
    }

    public static let presets: [Preset] = [
        Preset(name: "Glass", theme: WidgetTheme()),
        Preset(name: "Outline", theme: make(border: 1, "#FFFFFF", 0.35, radius: 10, tint: "#000000", 0)),
        Preset(name: "Neon", theme: make(border: 2, "#FF2D95", 1, radius: 14, tint: "#1A0033", 0.45)),
        Preset(name: "Sunset", theme: make(border: 1.5, "#FF9F45", 0.9, radius: 18, tint: "#5A1E3C", 0.35)),
        Preset(name: "Ocean", theme: make(border: 1.5, "#3DD6F5", 0.9, radius: 12, tint: "#04253A", 0.45)),
        Preset(name: "Terminal", theme: make(border: 1, "#39FF88", 0.9, radius: 2, tint: "#000000", 0.6)),
        Preset(name: "Ink", theme: make(border: 0, "#FFFFFF", 0, radius: 6, tint: "#000000", 0.7)),
    ]
}
