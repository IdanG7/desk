import Foundation

public enum ClockHourCycle: String, Codable, CaseIterable, Sendable {
    /// Follow the user's locale.
    case system
    case twelveHour = "12h"
    case twentyFourHour = "24h"
}

public enum ClockAlignment: String, Codable, CaseIterable, Sendable {
    case leading, center, trailing
}

public enum ClockFontDesign: String, Codable, CaseIterable, Sendable {
    case `default`, rounded, monospaced, serif
}

/// Persisted configuration of a clock widget. Every field tolerates absence so older or
/// hand-edited layouts keep loading.
public struct ClockConfig: Codable, Equatable, Sendable {
    public static let timeFontSizeRange: ClosedRange<Double> = 20...160
    public static let defaultTimeFontSize: Double = 52

    public var hourCycle: ClockHourCycle = .system
    public var showSeconds = false
    public var showDate = true
    public var showTimeZone = false
    public var alignment: ClockAlignment = .leading
    public var timeFontSize: Double = ClockConfig.defaultTimeFontSize
    public var fontDesign: ClockFontDesign = .default

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hourCycle = try c.decodeIfPresent(ClockHourCycle.self, forKey: .hourCycle) ?? .system
        showSeconds = try c.decodeIfPresent(Bool.self, forKey: .showSeconds) ?? false
        showDate = try c.decodeIfPresent(Bool.self, forKey: .showDate) ?? true
        showTimeZone = try c.decodeIfPresent(Bool.self, forKey: .showTimeZone) ?? false
        alignment = try c.decodeIfPresent(ClockAlignment.self, forKey: .alignment) ?? .leading
        let size = try c.decodeIfPresent(Double.self, forKey: .timeFontSize) ?? Self.defaultTimeFontSize
        timeFontSize = min(max(size, Self.timeFontSizeRange.lowerBound), Self.timeFontSizeRange.upperBound)
        fontDesign = try c.decodeIfPresent(ClockFontDesign.self, forKey: .fontDesign) ?? .default
    }
}
