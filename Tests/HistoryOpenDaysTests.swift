import Foundation
import Testing
@testable import Hovir

/// History remembers which days' stacks were opened (Show More) and closed (Show Less), across launches.
struct HistoryOpenDaysTests {
    let cal = Calendar.current
    func day(_ offset: Int) -> Date { cal.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000 + Double(offset) * 86400)) }

    @Test func savedAndReadBack() {
        let days: Set<Date> = [day(0), day(-3)]
        let d = UserDefaults(suiteName: "HistoryOpenDaysTests.\(UUID())")!
        HistoryOpenDays.save(days, to: d)
        #expect(HistoryOpenDays.load(from: d) == days)
    }

    @Test func nothingSavedIsNothingOpen() {
        let d = UserDefaults(suiteName: "HistoryOpenDaysTests.\(UUID())")!
        #expect(HistoryOpenDays.load(from: d).isEmpty)
    }

    @Test func closingOneForgetsIt() {
        let d = UserDefaults(suiteName: "HistoryOpenDaysTests.\(UUID())")!
        HistoryOpenDays.save([day(0), day(-1)], to: d)
        HistoryOpenDays.save([day(0)], to: d)
        #expect(HistoryOpenDays.load(from: d) == [day(0)])
    }

    /// days gone from History (every entry deleted) aren't kept forever
    @Test func daysNoLongerInHistoryAreDropped() {
        #expect(HistoryOpenDays.kept([day(0), day(-5)], in: [day(0), day(-1)]) == [day(0)])
    }
}
