import CoreGraphics
import Foundation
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

    // A switch within one field, from what the Hovir keyboard that left last wrote down (KeyboardBand.Departure).
    // Measured on an iPhone 16 Pro: from Hovir English to Hovir Українська 0.10 to 0.17 s pass between one going and
    // the other appearing; through Apple's keyboard, as long as it was up.
    private let field = UUID(), otherField = UUID()
    private func band(_ keyboard: String = "en", in document: UUID?, at now: Double, started: Double = 0,
                      left: KeyboardBand.Departure?) -> Bool? {
        KeyboardBand.afterSwitch(keyboard: keyboard, document: document, now: now, processStart: started, last: left)
    }

    /// Apple's keyboard, then back to the same Hovir keyboard in the field (the second time, iOS starts us at our own
    /// height, so the interim says nothing): its band is there.
    @Test func backFromApplesKeyboard() {
        #expect(band(in: field, at: 104, left: .init(keyboard: "en", document: field, time: 100)) == true)
        #expect(band(in: field, at: 100.8, left: .init(keyboard: "en", document: field, time: 100)) == true)
    }

    /// Once Apple's keyboard was up in a field, its band stays there for every keyboard after it, the other Hovir
    /// one too (the simulator, iOS 27.2: English with the band, then Українська 17 pt too tall without it).
    @Test func theBandStaysInTheField() {
        #expect(band("uk", in: field, at: 100.15, left: .init(keyboard: "en", document: field, time: 100, band: true)) == true)
        #expect(band(in: field, at: 100.1, left: .init(keyboard: "en", document: field, time: 100, band: true)) == true)
        // another field starts without it
        #expect(band(in: field, at: 104, left: .init(keyboard: "en", document: otherField, time: 100, band: true)) == nil)
    }

    /// The departure as kept between the two keyboards, read back
    @Test func departureText() {
        let d = KeyboardBand.Departure(keyboard: "keyboardUK", document: field, time: 1796738632.5, band: true)
        #expect(KeyboardBand.Departure(text: d.text) == d)
        #expect(KeyboardBand.Departure(text: "garbage") == nil)
    }

    /// The other Hovir keyboard just left this field: a switch between the two, no band.
    @Test func fromTheOtherHovirKeyboard() {
        #expect(band("uk", in: field, at: 100.15, left: .init(keyboard: "en", document: field, time: 100)) == false)
        #expect(band("uk", in: field, at: 100.9, left: .init(keyboard: "en", document: field, time: 100)) == false)
    }

    /// The other Hovir keyboard left a while ago, and something was up in between (Apple's keyboard, in a list of
    /// three): its band.
    @Test func throughApplesKeyboardToTheOther() {
        #expect(band("uk", in: field, at: 103, left: .init(keyboard: "en", document: field, time: 100)) == true)
    }

    /// The other Hovir keyboard's process started for this switch (its first in a while): it appears over a second
    /// later, but it was launched at once. Counted from its start: no band.
    @Test func otherHovirKeyboardStartingUp() {
        #expect(band("uk", in: field, at: 101.05, started: 100.05, left: .init(keyboard: "en", document: field, time: 100)) == false)
        // started for an appearance after Apple's keyboard: its band
        #expect(band("uk", in: field, at: 104, started: 103, left: .init(keyboard: "en", document: field, time: 100)) == true)
    }

    /// This keyboard shown again at once (iOS made a new controller without a switch): no band.
    @Test func shownAgainAtOnce() {
        #expect(band(in: field, at: 100.1, left: .init(keyboard: "en", document: field, time: 100)) == false)
    }

    /// Another field, or no field to compare: not a switch within one field; the interim height decides.
    @Test func anotherField() {
        #expect(band(in: field, at: 104, left: .init(keyboard: "en", document: otherField, time: 100)) == nil)
        #expect(band(in: nil, at: 104, left: .init(keyboard: "en", document: nil, time: 100)) == nil)
        #expect(band(in: field, at: 104, left: nil) == nil)
    }
}
