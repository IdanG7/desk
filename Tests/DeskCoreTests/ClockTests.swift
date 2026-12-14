import Foundation
import Testing
@testable import DeskCore

@Suite struct ClockTests {
    private func calendar(_ zone: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return c
    }

    private func date(_ c: Calendar, _ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Double = 0) -> Date {
        let base = c.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: 0))!
        return base.addingTimeInterval(s)
    }

    @Test func minuteModeFiresAtNextMinute() {
        let c = calendar("UTC")
        let next = ClockSchedule.nextFire(after: date(c, 2026, 6, 1, 10, 59, 30.4), showSeconds: false, calendar: c)
        #expect(next == date(c, 2026, 6, 1, 11, 0))
    }

    @Test func exactBoundaryAdvancesAFullMinute() {
        let c = calendar("UTC")
        let t = date(c, 2026, 6, 1, 10, 0)
        #expect(ClockSchedule.nextFire(after: t, showSeconds: false, calendar: c) == t.addingTimeInterval(60))
    }

    @Test func minuteRolloverAcrossMidnightAndYear() {
        let c = calendar("UTC")
        let next = ClockSchedule.nextFire(after: date(c, 2026, 12, 31, 23, 59, 59.5), showSeconds: false, calendar: c)
        #expect(next == date(c, 2027, 1, 1, 0, 0))
    }

    @Test func secondModeFiresOnNextWholeSecond() {
        let t = Date(timeIntervalSinceReferenceDate: 1000.25)
        #expect(ClockSchedule.nextFire(after: t, showSeconds: true) == Date(timeIntervalSinceReferenceDate: 1001))
        let on = Date(timeIntervalSinceReferenceDate: 1000)
        #expect(ClockSchedule.nextFire(after: on, showSeconds: true) == Date(timeIntervalSinceReferenceDate: 1001))
    }

    @Test func dstSpringForwardStillLandsOnMinuteBoundary() {
        let c = calendar("America/New_York")
        let before = date(c, 2026, 3, 8, 1, 59, 30)
        let next = ClockSchedule.nextFire(after: before, showSeconds: false, calendar: c)
        #expect(next.timeIntervalSince(before) == 30)
        #expect(c.component(.hour, from: next) == 3)
    }

    @Test func halfHourOffsetZoneStaysOnMinuteBoundary() {
        let c = calendar("Asia/Kolkata")
        let next = ClockSchedule.nextFire(after: date(c, 2026, 6, 1, 12, 29, 10), showSeconds: false, calendar: c)
        #expect(next == date(c, 2026, 6, 1, 12, 30))
    }

    @Test func nextFireIsAlwaysInTheFutureWithinOneMinute() {
        let c = calendar("Europe/London")
        var t = date(c, 2026, 10, 25, 0, 0)
        for _ in 0..<500 {
            let n = ClockSchedule.nextFire(after: t, showSeconds: false, calendar: c)
            #expect(n > t && n.timeIntervalSince(t) <= 60)
            t = t.addingTimeInterval(13.7)
        }
    }

    @Test func configDecodesWithDefaultsFromEmptyObject() throws {
        let c = try JSONDecoder().decode(ClockConfig.self, from: Data("{}".utf8))
        #expect(c == ClockConfig())
        #expect(c.showDate && !c.showSeconds && !c.showTimeZone && c.hourCycle == .system)
    }

    @Test func configRoundTripAndClamping() throws {
        var c = ClockConfig()
        c.hourCycle = .twentyFourHour; c.showSeconds = true; c.alignment = .trailing; c.fontDesign = .serif
        let back = try JSONDecoder().decode(ClockConfig.self, from: JSONEncoder().encode(c))
        #expect(back == c)
        let wild = try JSONDecoder().decode(ClockConfig.self, from: Data(#"{"timeFontSize":9999}"#.utf8))
        #expect(wild.timeFontSize == ClockConfig.timeFontSizeRange.upperBound)
    }

    @Test func hourCycleFollowsLocaleOrOverride() {
        let utc = TimeZone(identifier: "UTC")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        let t = cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 15, minute: 5))!
        var cfg = ClockConfig()
        let en = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")
        #expect(ClockFormatter(config: cfg, locale: en, timeZone: utc).timeString(t).contains("3:05"))
        #expect(ClockFormatter(config: cfg, locale: de, timeZone: utc).timeString(t).contains("15:05"))
        cfg.hourCycle = .twentyFourHour
        #expect(ClockFormatter(config: cfg, locale: en, timeZone: utc).timeString(t).contains("15:05"))
        cfg.hourCycle = .twelveHour
        #expect(ClockFormatter(config: cfg, locale: de, timeZone: utc).timeString(t).contains("3:05"))
        cfg.showSeconds = true
        #expect(ClockFormatter(config: cfg, locale: en, timeZone: utc).timeString(t).contains("3:05:00"))
    }
}
