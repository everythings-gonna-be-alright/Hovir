import Foundation
import Testing
@testable import Hovir

/// History's swipe on a card: where it settles when the finger lifts (closed, open on its buttons, or all the way:
/// the first button's action, as the system's full swipe).
struct CardSwipeTests {
    // a 360 pt card; Delete alone on the right (84 pt open), three on the left (252 pt open)
    let width: CGFloat = 360, right: CGFloat = 84, left: CGFloat = 252

    func settle(_ offset: CGFloat, _ velocity: CGFloat = 0, full: Bool = true) -> CardSwipe.Outcome {
        CardSwipe.settle(offset: offset, velocity: velocity, width: width, leadingOpen: left, trailingOpen: right,
                         fullLeading: full, fullTrailing: full)
    }

    @Test func aNudgeClosesAgain() {
        #expect(settle(-20) == .closed)
        #expect(settle(30) == .closed)
    }

    @Test func pastHalfItsButtonsItStaysOpen() {
        #expect(settle(-50) == .open(-right))
        #expect(settle(140) == .open(left))
    }

    @Test func aFlickOpensEvenIfShort() {
        #expect(settle(-25, -600) == .open(-right))
        #expect(settle(25, 600) == .open(left))
    }

    @Test func aFlickBackCloses() {
        #expect(settle(-70, 600) == .closed)
    }

    @Test func pastHalfTheCardIsTheFullSwipe() {
        #expect(settle(-200) == .full(.trailing))
        #expect(settle(200) == .full(.leading))
    }

    @Test func noFullSwipeWhereNotAllowed() {
        #expect(settle(-200, full: false) == .open(-right))
    }

    @Test func aSideWithNoButtonsNeverOpens() {
        let o = CardSwipe.settle(offset: 80, velocity: 0, width: width, leadingOpen: 0, trailingOpen: right,
                                 fullLeading: false, fullTrailing: true)
        #expect(o == .closed)
    }

    /// dragging past the open buttons (no full swipe there) gives way, more and more slowly
    @Test func resistancePastTheEnd() {
        #expect(CardSwipe.resisted(-50, limit: -right) == -50)
        let past = CardSwipe.resisted(-200, limit: -right)
        #expect(past < -right && past > -200)
    }
}
