import Foundation
import Testing
@testable import Hovir

/// Completions that know the sentence, and punctuation as each language writes it.
struct SmartTypingTests {
    // MARK: completions

    private let rank: [String: Int] = ["go": 3, "good": 9, "great": 40, "got": 12, "going": 20]

    /// "I want to g": the sentence makes "go" likely, so it comes before "good" and "great".
    @Test func theSentencesWordsComeFirst() {
        let out = NextWord.completions(prefix: "g", contextual: ["do", "go", "be"], dictionary: ["good", "great", "go", "got"],
                                       rank: { rank[$0] })
        #expect(out.prefix(3) == ["go", "good", "got"])
    }

    /// Without context, the dictionary's completions in order of how common each word is.
    @Test func commonWordsFirst() {
        let out = NextWord.completions(prefix: "go", contextual: [], dictionary: ["gondola", "going", "good", "got"],
                                       rank: { rank[$0] })
        #expect(out == ["good", "got", "going", "gondola"])
    }

    @Test func neitherTheWordItselfNorDuplicates() {
        let out = NextWord.completions(prefix: "Go", contextual: ["Go", "good"], dictionary: ["good", "go"], rank: { rank[$0] })
        #expect(out == ["good"])
    }

    // MARK: quotes

    @Test func quotesAsEachLanguageWritesThem() {
        #expect(SmartPunctuation.quote("\"", before: "Він сказав ", lang: "uk") == "«")
        #expect(SmartPunctuation.quote("\"", before: "Він сказав «так", lang: "uk") == "»")
        #expect(SmartPunctuation.quote("\"", before: "Er sagte ", lang: "de") == "„")
        #expect(SmartPunctuation.quote("\"", before: "Er sagte „ja", lang: "de") == "“")
        #expect(SmartPunctuation.quote("\"", before: "He said ", lang: "en") == "“")
        #expect(SmartPunctuation.quote("\"", before: "He said “yes", lang: "en") == "”")
    }

    /// French puts a no-break space inside « » (so they never sit alone at a line's end).
    @Test func frenchSpacesInsideItsQuotes() {
        #expect(SmartPunctuation.quote("\"", before: "Il a dit ", lang: "fr") == "«\u{00A0}")
        #expect(SmartPunctuation.quote("\"", before: "Il a dit «\u{00A0}oui", lang: "fr") == "\u{00A0}»")
    }

    /// An apostrophe inside a word, in every language: «п’ю», "don’t".
    @Test func apostrophes() {
        #expect(SmartPunctuation.quote("'", before: "п", lang: "uk") == "’")
        #expect(SmartPunctuation.quote("'", before: "don", lang: "en") == "’")
        #expect(SmartPunctuation.quote("'", before: "say ", lang: "en") == "‘")
    }

    // MARK: dashes

    @Test func twoHyphensMakeADash() {
        #expect(SmartPunctuation.dash(typing: "-", before: "wait-", lang: "en") == .init(delete: 1, insert: "—"))
        #expect(SmartPunctuation.dash(typing: "-", before: "wait", lang: "en") == nil)
        #expect(SmartPunctuation.dash(typing: "-", before: "wait—", lang: "en") == nil)
    }

    /// Ukrainian writes a spaced тире where a hyphen between spaces was typed: «Київ — столиця».
    @Test func ukrainianSpacedHyphenBecomesATyre() {
        #expect(SmartPunctuation.dash(typing: " ", before: "Київ -", lang: "uk") == .init(delete: 1, insert: "— "))
        #expect(SmartPunctuation.dash(typing: " ", before: "Kyiv -", lang: "en") == nil)
        #expect(SmartPunctuation.dash(typing: " ", before: "-", lang: "uk") == nil)   // a list's dash at the start
    }
}
