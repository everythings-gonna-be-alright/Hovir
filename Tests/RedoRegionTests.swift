import Testing
@testable import Hovir

/// The keyboard's redo of a held (push-to-talk) message: which part of it is replaced, from the text around the
/// cursor. The cursor at its end (or start): all of it; inside it: from the cursor on. Elsewhere: nothing.
struct RedoRegionTests {
    let message = " привіт як справи"

    @Test func cursorAtTheEndRedoesAll() {
        #expect(RedoRegion.keep(message: message, before: "Текст" + message, after: "") == 0)
        #expect(RedoRegion.keep(message: message, before: "Текст" + message, after: " далі") == 0)
    }

    @Test func cursorInsideRedoesFromThere() {
        // the cursor after "привіт": " привіт" (7 characters) stays
        #expect(RedoRegion.keep(message: message, before: "Текст привіт", after: " як справи") == 7)
        #expect(RedoRegion.keep(message: message, before: "Текст", after: message) == 0)
    }

    @Test func notByTheCursorIsNothing() {
        #expect(RedoRegion.keep(message: message, before: "Текст" + message + " ще", after: "") == nil)
        #expect(RedoRegion.keep(message: message, before: "інше", after: "") == nil)
        #expect(RedoRegion.keep(message: "", before: "x", after: "") == nil)
    }

    /// Selected text: the cursor is where the selection starts.
    @Test func selectionCountsFromItsStart() {
        #expect(RedoRegion.keep(message: message, before: "Текст привіт", after: " справи", selected: " як") == 7)
    }
}
