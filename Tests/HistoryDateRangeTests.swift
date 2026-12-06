import Foundation
import Testing
@testable import Hovir

/// History's date filter: which entries a range keeps, counted in whole days of the user's calendar.
struct HistoryDateRangeTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        return c
    }()

    private func day(_ d: Int, month: Int = 12, _ h: Int = 12, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: month, day: d, hour: h, minute: m))!
    }

    /// "now": 6 December, 09:41
    private var now: Date { day(6, 9, 41) }

    @Test func todayIsFromMidnightToMidnight() {
        let r = HistoryDateRange.today
        #expect(r.contains(day(6, 0, 0), now: now, calendar: cal))
        #expect(r.contains(day(6, 23, 59), now: now, calendar: cal))
        #expect(!r.contains(day(5, 23, 59), now: now, calendar: cal))
        #expect(!r.contains(day(7, 0, 0), now: now, calendar: cal))
    }

    /// The last 7 days: today and the six before it.
    @Test func lastWeekCountsTodayAsOneOfSeven() {
        let r = HistoryDateRange.week
        #expect(r.contains(day(6), now: now, calendar: cal))
        #expect(r.contains(day(30, month: 11, 0, 0), now: now, calendar: cal))
        #expect(!r.contains(day(29, month: 11, 23, 59), now: now, calendar: cal))
    }

    /// The last 30 days: today and the 29 before it.
    @Test func lastMonthIsThirtyDays() {
        let r = HistoryDateRange.month
        #expect(r.contains(day(7, month: 11, 0, 0), now: now, calendar: cal))
        #expect(!r.contains(day(6, month: 11, 23, 59), now: now, calendar: cal))
    }

    /// A custom range keeps both of its days whole, and works whichever way round it was picked.
    @Test func customRangeIncludesBothDaysWhole() {
        let r = HistoryDateRange.custom(from: day(2, 15, 0), to: day(4, 8, 0))
        #expect(r.contains(day(2, 0, 0), now: now, calendar: cal))
        #expect(r.contains(day(4, 23, 59), now: now, calendar: cal))
        #expect(!r.contains(day(1, 23, 59), now: now, calendar: cal))
        #expect(!r.contains(day(5, 0, 0), now: now, calendar: cal))
        let backwards = HistoryDateRange.custom(from: day(4), to: day(2))
        #expect(backwards.contains(day(3), now: now, calendar: cal))
    }

    /// One day picked as both ends: that day.
    @Test func customSingleDay() {
        let r = HistoryDateRange.custom(from: day(3), to: day(3))
        #expect(r.contains(day(3, 0, 0), now: now, calendar: cal))
        #expect(!r.contains(day(4, 0, 0), now: now, calendar: cal))
    }
}
