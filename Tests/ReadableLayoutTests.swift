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

    /// An iPad turns every way, upside down too (iPadOS asks it of apps that share the screen)
    @Test func iPadsTurnEveryWay() {
        #expect(ReadableLayout.orientations(screen: CGSize(width: 744, height: 1133), pad: true) == .all)    // iPad mini
        #expect(ReadableLayout.orientations(screen: CGSize(width: 1032, height: 1376), pad: true) == .all)   // iPad Pro 13"
    }

    // MARK: two panes

    /// A phone, the cover screen, the inner screen upright with no fold: one pane, as on the phone.
    @Test func onePaneWhereNothingSplits() {
        #expect(ReadableLayout.split(size: CGSize(width: 402, height: 800), divisions: []) == .single)
        #expect(ReadableLayout.split(size: CGSize(width: 669, height: 900), divisions: []) == .single)
    }

    /// A fold down the screen: the panes meet at it, the fold itself between them.
    @Test func panesBesideAFold() {
        let fold = CGRect(x: 320, y: 0, width: 28, height: 900)
        #expect(ReadableLayout.split(size: CGSize(width: 669, height: 900), divisions: [fold])
            == .sideBySide(lead: 320, gap: 28))
    }

    /// A fold across (half open, like a laptop): the content above it, the controls below.
    @Test func panesAboveAndBelowAFold() {
        let fold = CGRect(x: 0, y: 430, width: 669, height: 24)
        #expect(ReadableLayout.split(size: CGSize(width: 669, height: 900), divisions: [fold])
            == .stacked(top: 430, gap: 24))
        // a screen that only splits side by side (History): one pane then
        #expect(ReadableLayout.split(size: CGSize(width: 669, height: 900), divisions: [fold], stacks: false) == .single)
    }

    /// The large screen on its side, no fold: side by side, the first pane taking its share.
    @Test func aWideScreenSplitsByShare() {
        #expect(ReadableLayout.split(size: CGSize(width: 1000, height: 640), divisions: [], share: 0.4)
            == .sideBySide(lead: 400, gap: 0))
        // a wide phone-height window isn't enough on its own
        #expect(ReadableLayout.split(size: CGSize(width: 860, height: 400), divisions: []) == .single)
    }

    /// A fold too near an edge to leave two usable panes: one pane (the column still keeps off it).
    @Test func aFoldNearTheEdgeDoesntSplit() {
        let fold = CGRect(x: 40, y: 0, width: 20, height: 900)
        #expect(ReadableLayout.split(size: CGSize(width: 669, height: 900), divisions: [fold]) == .single)
    }

    // MARK: the hang, half folded (layout must settle)

    /// The width wobbling in its last digit (459.3333333333333 / 459.33333333333337, as layout reported it half
    /// folded) must give the very same margins and split, or each new value lays out again, forever.
    @Test func aWobbleInTheLastDigitChangesNothing() {
        let fold = CGRect(x: 447.5, y: -82, width: 40, height: 669)
        #expect(ReadableLayout.margins(width: 459.3333333333333, divisions: [fold])
            == ReadableLayout.margins(width: 459.33333333333337, divisions: [fold]))
        let wide = CGRect(x: 306.5000001, y: 0, width: 40, height: 669)
        #expect(ReadableLayout.split(size: CGSize(width: 653.0000001, height: 600), divisions: [wide])
            == ReadableLayout.split(size: CGSize(width: 652.9999999, height: 600), divisions: [CGRect(x: 306.4999999, y: 0, width: 40, height: 669)]))
    }

    /// A pane that only reaches into the fold's margin (not its middle) keeps its column: nothing moves.
    @Test func reachingIntoTheFoldsMarginOnly() {
        let fold = CGRect(x: 447.5, y: 0, width: 40, height: 669)   // its middle at 467.5
        #expect(ReadableLayout.margins(width: 459.33, divisions: [fold]) == .init())
    }

    /// Margins come in whole points.
    @Test func marginsAreWholePoints() {
        let m = ReadableLayout.margins(width: 1000.6, divisions: [], maxWidth: 600)
        #expect(m.leading == m.leading.rounded() && m.trailing == m.trailing.rounded())
    }
}
