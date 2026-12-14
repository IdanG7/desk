import Foundation

/// When the clock display next needs to change.
public enum ClockSchedule {
    /// The first display boundary strictly after `date`: the next whole second when seconds
    /// are shown, otherwise the start of the next minute in `calendar`.
    /// Minute boundaries come from the calendar, so zones with 30/45-minute offsets and
    /// DST transitions need no special handling.
    public static func nextFire(after date: Date, showSeconds: Bool, calendar: Calendar = .current) -> Date {
        if showSeconds {
            let next = date.timeIntervalSinceReferenceDate.rounded(.down) + 1
            return Date(timeIntervalSinceReferenceDate: next)
        }
        if let end = calendar.dateInterval(of: .minute, for: date)?.end, end > date {
            return end
        }
        return date.addingTimeInterval(60)
    }
}

/// Locale-aware text for the clock. Build a new one when the config, locale or time zone changes.
/// Not Sendable (wraps `DateFormatter`); keep it on one actor.
public struct ClockFormatter {
    private let time: DateFormatter
    private let day: DateFormatter
    private let zone: DateFormatter

    public init(config: ClockConfig, locale: Locale = .current, timeZone: TimeZone = .current) {
        time = Self.make(Self.timeTemplate(hourCycle: config.hourCycle, showSeconds: config.showSeconds),
                         locale: locale, timeZone: timeZone)
        day = Self.make("EEEEMMMMd", locale: locale, timeZone: timeZone)
        zone = Self.make("zzz", locale: locale, timeZone: timeZone)
    }

    /// `j` follows the locale's preferred cycle; `H` forces 24-hour; `h` + `a` forces 12-hour.
    public static func timeTemplate(hourCycle: ClockHourCycle, showSeconds: Bool) -> String {
        let seconds = showSeconds ? "s" : ""
        switch hourCycle {
        case .system: return "jm" + seconds
        case .twentyFourHour: return "Hm" + seconds
        case .twelveHour: return "hm" + seconds + "a"
        }
    }

    public func timeString(_ date: Date) -> String { time.string(from: date) }
    public func dateString(_ date: Date) -> String { day.string(from: date) }
    public func zoneString(_ date: Date) -> String { zone.string(from: date) }

    private static func make(_ template: String, locale: Locale, timeZone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }
}
