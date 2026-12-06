import Foundation
import Testing
@testable import Hovir

/// The main screen's time of day: which part of the day an hour falls in, its greeting, and where the fireflies go.
struct DayPartTests {
    @Test func hoursFallIntoTheirPartOfTheDay() {
        #expect(DayPart(hour: 5) == .morning)
        #expect(DayPart(hour: 10) == .morning)
        #expect(DayPart(hour: 11) == .day)
        #expect(DayPart(hour: 16) == .day)
        #expect(DayPart(hour: 17) == .evening)
        #expect(DayPart(hour: 21) == .evening)
        #expect(DayPart(hour: 22) == .night)
        #expect(DayPart(hour: 0) == .night)
        #expect(DayPart(hour: 4) == .night)
    }

    @Test func eachPartGreetsItsOwnWay() {
        #expect(DayPart.morning.greeting == "Good morning")
        #expect(DayPart.day.greeting == "Good afternoon")
        #expect(DayPart.evening.greeting == "Good evening")
        #expect(DayPart.night.greeting == "Good night")
    }

    @Test func greetingLineHasTheDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 19))!
        let line = DayPart.greetingLine(at: date, calendar: calendar, locale: Locale(identifier: "en_US"), translate: { $0 })
        #expect(line.hasPrefix("Good evening · "))
        #expect(line.contains("Saturday") && line.contains("December") && line.contains("5"), "\(line)")
    }

    @Test func firefliesRiseFadeAndComeBack() {
        let f = Firefly(seed: 3)
        // born at the button, rising
        let start = f.state(at: 0)
        let later = f.state(at: f.life * 0.5)
        #expect(later.rise > start.rise)
        // invisible at both ends of its life (no pop), visible in the middle
        #expect(start.opacity < 0.05)
        #expect(f.state(at: f.life * 0.999).opacity < 0.05)
        #expect(later.opacity > 0.3)
        // then born again: the same path each cycle
        #expect(f.state(at: f.life + 1).rise == f.state(at: 1).rise)
        // seeds differ
        #expect(Firefly(seed: 1).life != Firefly(seed: 2).life || Firefly(seed: 1).spread != Firefly(seed: 2).spread)
    }
}
