import Testing
@testable import Hovir

/// The keyboard's autocorrect, closer to the system's: neighbouring keys are the likeliest slip, English
/// contractions and a lone "i", the user's text replacements.
struct AutocorrectTests {
    @Test func neighboursOnTheLayout() {
        #expect(Autocorrect.neighbours("q", "w"))
        #expect(Autocorrect.neighbours("g", "h"))
        #expect(Autocorrect.neighbours("s", "z"))   // the row below
        #expect(!Autocorrect.neighbours("q", "p"))
        #expect(Autocorrect.neighbours("й", "ц"))
        #expect(Autocorrect.neighbours("в", "с"))   // с sits under в
        #expect(!Autocorrect.neighbours("й", "ю"))
    }

    @Test func aNeighbourSlipWinsOverOtherFixes() {
        // "thw": w is next to e, not to o
        #expect(Autocorrect.best(typed: "thw", guesses: ["two", "thaw", "the"]) == "the")
        #expect(Autocorrect.best(typed: "ldd", guesses: ["add", "lad"]) == "lad" || Autocorrect.best(typed: "ldd", guesses: ["add", "lad"]) == "add")
        #expect(Autocorrect.best(typed: "привт", guesses: ["привід", "привіт"]) == "привіт")
    }

    /// A tap that didn't register is as likely as a neighbour slip: "helo" is "hello", not "help".
    @Test func aMissedLetterIsLikelyToo() {
        #expect(Autocorrect.best(typed: "helo", guesses: ["help", "hello", "halo"]) == "hello")
    }

    @Test func farFetchedGuessesAreLeftAlone() {
        #expect(Autocorrect.best(typed: "qzx", guesses: ["quiz"]) == nil)
        #expect(Autocorrect.best(typed: "cat", guesses: ["cart in"]) == nil)
    }

    @Test func englishApostrophesAndI() {
        #expect(Autocorrect.englishFix("dont") == "don't")
        #expect(Autocorrect.englishFix("Dont") == "Don't")
        #expect(Autocorrect.englishFix("im") == "I'm")
        #expect(Autocorrect.englishFix("i") == "I")
        #expect(Autocorrect.englishFix("ill") == nil)   // a word of its own
        #expect(Autocorrect.englishFix("hello") == nil)
    }

    @Test func textReplacements() {
        let entries = [("omw", "On my way!"), ("Олена", "Олена")]
        #expect(Autocorrect.replacement(for: "omw", in: entries) == "On my way!")
        #expect(Autocorrect.replacement(for: "OMW", in: entries) == "On my way!")
        #expect(Autocorrect.replacement(for: "Олена", in: entries) == nil)  // a contact's name: kept, not replaced
        #expect(Autocorrect.isKnown("олена", in: entries))
    }
}
