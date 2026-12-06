import CoreGraphics
import Testing
import UIKit
@testable import Hovir

/// The large screens (iPhone Duo's inner screen): a column of readable width, kept off the fold; landscape only
/// where the screen is big enough for it.
struct ReadableLayoutTests {
    /// A phone-sized screen: no margins at all, the layout is as it always was.
    @Test func aPhoneKeepsItsLayout() {
        let m = ReadableLayout.margins(width: 402, divisions: [])
        #expect(m.leading == 0 && m.trailing == 0)
    }

    /// A wide screen: the column is centred at the readable width.
    @Test func aWideScreenCentresTheColumn() {
        let m = ReadableLayout.margins(width: 1000, divisions: [], maxWidth: 600)
        #expect(m.leading == 200 && m.trailing == 200)
    }

    /// A fold down the middle: the column moves to one side of it, never across.
    @Test func aVerticalFoldIsNotCrossed() {
        let fold = CGRect(x: 320, y: 0, width: 30, height: 950)
        let m = ReadableLayout.margins(width: 670, divisions: [fold], maxWidth: 600)
        let column = (m.leading, 670 - m.trailing)
        #expect(column.1 <= fold.minX || column.0 >= fold.maxX, "\(column)")
        #expect(column.1 - column.0 >= 300)
    }

    /// The fold off-centre: the column takes the larger side.
    @Test func theLargerSideOfTheFold() {
        let fold = CGRect(x: 200, y: 0, width: 20, height: 900)
        let m = ReadableLayout.margins(width: 800, divisions: [fold], maxWidth: 600)
        #expect(m.leading >= 220)
        #expect(800 - m.trailing - m.leading <= 580)
    }

    /// A fold across the screen (wider than tall): text scrolls past it, the column is unchanged.
    @Test func aHorizontalFoldLeavesTheColumn() {
        let fold = CGRect(x: 0, y: 470, width: 670, height: 20)
        #expect(ReadableLayout.margins(width: 670, divisions: [fold], maxWidth: 600)
            == ReadableLayout.margins(width: 670, divisions: [], maxWidth: 600))
    }

    /// A fold outside the centred column: nothing moves.
    @Test func aFoldBesideTheColumn() {
        let fold = CGRect(x: 980, y: 0, width: 10, height: 900)
        #expect(ReadableLayout.margins(width: 1000, divisions: [fold], maxWidth: 600).leading == 200)
    }

    /// Phones stay in portrait; the large inner screen turns.
    @Test func whichScreensTurn() {
        #expect(ReadableLayout.orientations(screen: CGSize(width: 402, height: 874)) == .portrait)
        #expect(ReadableLayout.orientations(screen: CGSize(width: 466, height: 678)) == .portrait)
        #expect(ReadableLayout.orientations(screen: CGSize(width: 669, height: 951)) == .allButUpsideDown)
        #expect(ReadableLayout.orientations(screen: CGSize(width: 951, height: 669)) == .allButUpsideDown)
    }
}
