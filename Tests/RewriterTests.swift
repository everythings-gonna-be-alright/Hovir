import Testing
@testable import Hovir

/// A clean-up must stay the same message: the on-device model sometimes drops half of it or answers it instead.
@MainActor
struct RewriterTests {
    @Test func cleanUpKeepsAboutTheSameLength() {
        let raw = "um so i was thinking we could meet tomorrow at like three no actually four pm at the cafe"
        #expect(Rewriter.plausible(raw, "So I was thinking we could meet tomorrow at four p.m. at the cafe.", style: .fix))
        #expect(Rewriter.plausible("ну привіт як справи", "Ну, привіт! Як справи?", style: .fix))
    }

    @Test func cleanUpThatLostOrAddedTooMuchIsRejected() {
        let raw = "please send me the report by friday and also cc mark on it thanks"
        #expect(!Rewriter.plausible(raw, "Thanks.", style: .fix))
        #expect(!Rewriter.plausible("whats the weather like there",
                                    "The weather there is sunny and warm today, with a light breeze in the afternoon and clear skies.",
                                    style: .fix))
    }

    /// The other styles change the length on purpose: only an empty result is refused.
    @Test func otherStylesOnlyNeedText() {
        #expect(Rewriter.plausible("a long text with many many words in it", "Short.", style: .shorter))
        #expect(!Rewriter.plausible("text", "", style: .list))
    }

    /// What the model wraps a reply in comes off; the text itself stays.
    @Test func unwrap() {
        #expect(Rewriter.unwrap("  Result: Привіт, як справи?\n") == "Привіт, як справи?")
        #expect(Rewriter.unwrap("\"Hi there.\"") == "Hi there.")
        #expect(Rewriter.unwrap("«Добрий день»") == "Добрий день")
        #expect(Rewriter.unwrap("Він сказав \"так\".") == "Він сказав \"так\".")
    }
}
