import Foundation
import Testing
@testable import Hovir

/// The main screen's lines type themselves in once an opening: timed from the opening, so a screen shown again
/// (a tab switch, a dictation ending) shows them whole, or carries on where the typing is.
struct TypedLineTests {
    @Test func nothingBeforeItsDelay() {
        #expect(TypedLine.letters(elapsed: 0, delay: 350, pace: 30, count: 10) == 0)
        #expect(TypedLine.letters(elapsed: 349, delay: 350, pace: 30, count: 10) == 0)
    }

    @Test func aLetterEachPace() {
        #expect(TypedLine.letters(elapsed: 350 + 30, delay: 350, pace: 30, count: 10) == 1)
        #expect(TypedLine.letters(elapsed: 350 + 95, delay: 350, pace: 30, count: 10) == 3)
    }

    @Test func wholeOnceTyped() {
        #expect(TypedLine.letters(elapsed: 350 + 300, delay: 350, pace: 30, count: 10) == 10)
        // back on the tab minutes later: whole, not typed again
        #expect(TypedLine.letters(elapsed: 120_000, delay: 350, pace: 30, count: 10) == 10)
    }
}
