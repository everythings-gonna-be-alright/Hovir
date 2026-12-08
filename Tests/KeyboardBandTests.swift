import CoreGraphics
import Testing
@testable import Hovir

/// When the full keyboard shrinks by iOS's band above it: only after a system keyboard (heights measured on an
/// iPhone 17 Pro: Apple's 294 / 277, Hovir's 257, or 240 shrunk, a fresh field 216).
struct KeyboardBandTests {
    private func band(after interim: CGFloat, lastSettled: CGFloat = 257, full: Bool = true, landscape: Bool = false) -> Bool {
        KeyboardBand.expected(interim: interim, fullHeight: 257, lastSettled: lastSettled, full: full, landscape: landscape)
    }

    /// Apple's keyboard (with and without its predictions) leaves its band: shrink.
    @Test func afterApplesKeyboard() {
        #expect(band(after: 294))
        #expect(band(after: 277))
    }

    /// Hovir English after Hovir Українська (or back) in one field: no band. Shrinking cut the strip's top.
    @Test func afterAnotherHovirKeyboard() {
        #expect(!band(after: 257))
        #expect(!band(after: 240))     // the other one shrunk (after Apple's)
        #expect(!band(after: 240.3))
    }

    /// The field's first keyboard: iOS's default height on the way, no band.
    @Test func aFreshField() {
        #expect(!band(after: 216))
    }

    /// Our own last height (closed on the emoji page, its search open): no band.
    @Test func ourOwnLastHeight() {
        #expect(!band(after: 301, lastSettled: 301))
    }

    /// The voice layout and landscape: never.
    @Test func voiceLayoutAndLandscape() {
        #expect(!band(after: 294, full: false))
        #expect(!band(after: 294, landscape: true))
    }
}
