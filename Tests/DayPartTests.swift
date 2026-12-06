import Foundation
import Testing
@testable import Hovir

/// The main screen's time of day: which part of the day an hour falls in, and its greeting.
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
}
