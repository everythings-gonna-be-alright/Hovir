import Foundation
import Testing
@testable import Hovir

/// Next-word suggestions: the Swift reader must agree with Tools/predict/build.py on words, contexts, keys and the
/// file. Fixtures/next-word/uk.ngram is build.py's output for Fixtures/next-word/ukr/sentences.tsv
/// (python3 -I Tools/predict/build.py Tests/Fixtures/next-word Tests/Fixtures/next-word uk).
struct NextWordTests {
    private var model: NextWordModel {
        get throws { try #require(NextWordModel(url: Fixture.url("next-word/uk.ngram"))) }
    }

    @Test func wordsAsTheModelWasBuilt() {
        #expect(NextWord.tokens("Я п’ю каву, а Том чай 2 рази") == ["я", "п'ю", "каву", "а", "<name>", "чай", "<num>", "рази"])
        #expect(NextWord.tokens("Don't stop") == ["don't", "stop"])
    }

    @Test func contextsLongestFirst() {
        #expect(NextWord.contexts([]) == ["<s>"])
        #expect(NextWord.contexts(["я"]) == ["<s> я", "я"])
        #expect(NextWord.contexts(["ми", "я", "хочу"]) == ["я хочу", "хочу"])
    }

    @Test func theSentenceSoFar() {
        #expect(NextWord.sentence(before: "") == [])
        #expect(NextWord.sentence(before: "Привіт. ") == [])
        #expect(NextWord.sentence(before: "Привіт. Я ") == ["я"])
        #expect(NextWord.sentence(before: "Як справи?\nДобре, я ") == ["добре", "я"])
        #expect(NextWord.sentence(before: "Я хоч") == nil)   // a word in progress: completions, not this
    }

    /// The same 64-bit keys as build.py's fnv().
    @Test func keysMatchTheBuilder() {
        #expect(NextWord.key("<s>") == 0x6fd4_8a18_2fe3_4c12)
        #expect(NextWord.key("я хочу") == 0x6aab_c996_a83d_68bb)
    }

    @Test func readsTheBuildersFile() throws {
        let m = try model
        #expect(m.next(after: []) .first == "я")                 // most sentences start with it
        #expect(m.next(after: ["я"]) == ["хочу", "люблю"])
        #expect(m.next(after: ["я", "хочу"]) == ["кави", "спати"])
        #expect(m.next(after: ["я", "люблю"]) == ["Київ"])      // as written mid-sentence, with its capital
        #expect(m.next(after: ["щось", "невідоме"]).isEmpty)
    }

    @Test func rejectsWhatIsntAModel() {
        #expect(NextWordModel(data: Data("not a model".utf8)) == nil)
        #expect(NextWordModel(data: Data("HVNG".utf8) + Data(repeating: 0, count: 3)) == nil)
    }

    // MARK: what this user types

    private func memory() -> (NextWordMemory, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nw-\(UUID().uuidString).json")
        return (NextWordMemory(url: url), url)
    }

    @Test func aWordTypedTwiceComesFirst() {
        let (m, _) = memory()
        m.learn("Hovir", after: ["я", "люблю"])
        #expect(m.next(after: ["я", "люблю"]).isEmpty)          // once is chance
        m.learn("Hovir", after: ["я", "люблю"])
        #expect(m.next(after: ["я", "люблю"]) == ["Hovir"])
        #expect(m.next(after: ["ми", "люблю"]) == ["Hovir"])    // the one-word context learned it too
    }

    /// An autocorrection undone: the corrected word it learned is taken back (or two undos would teach it).
    @Test func anUndoneStepIsForgotten() {
        let (m, _) = memory()
        m.learn("hover", after: ["я", "люблю"])
        m.learn("hover", after: ["я", "люблю"])
        m.unlearn("hover", after: ["я", "люблю"])
        #expect(m.next(after: ["я", "люблю"]).isEmpty)
        m.unlearn("hover", after: ["я", "люблю"])
        m.unlearn("hover", after: ["я", "люблю"])   // never below nothing
        m.learn("hover", after: ["я", "люблю"])
        #expect(m.next(after: ["я", "люблю"]).isEmpty)
    }

    @Test func keptBetweenSessions() {
        let (m, url) = memory()
        for _ in 0..<2 { m.learn("кави", after: ["я", "хочу"]) }
        m.save()
        #expect(NextWordMemory(url: url).next(after: ["я", "хочу"]) == ["кави"])
    }

    @Test func numbersAndSingleLettersArentLearned() {
        let (m, _) = memory()
        for _ in 0..<3 { m.learn("a2b", after: ["x"]); m.learn("z", after: ["x"]) }
        #expect(m.next(after: ["x"]).isEmpty)
    }

    /// Settings › Keyboard › Learned Words: what's suggested from the user's typing, each word after the word before
    /// it (the two-word contexts would list it twice), most used first.
    @Test func learnedListsWhatIsSuggested() {
        let (m, _) = memory()
        for _ in 0..<3 { m.learn("кави", after: ["я", "хочу"]) }
        for _ in 0..<2 { m.learn("Hovir", after: []) }
        m.learn("чаю", after: ["хочу"])                       // once: not suggested, not listed
        #expect(m.learned() == [
            NextWordMemory.Learned(context: "хочу", word: "кави", count: 3),
            NextWordMemory.Learned(context: "<s>", word: "Hovir", count: 2),
        ])
        #expect(m.learned()[1].startsSentence)
    }

    /// Removing one: no longer suggested after that word, whatever came before it, and gone from the file.
    @Test func forgettingOneWord() {
        let (m, url) = memory()
        for _ in 0..<2 { m.learn("кави", after: ["я", "хочу"]); m.learn("чаю", after: ["я", "хочу"]) }
        m.forget("кави", after: "хочу")
        #expect(m.next(after: ["я", "хочу"]) == ["чаю"])
        #expect(m.next(after: ["ми", "хочу"]) == ["чаю"])
        #expect(NextWordMemory(url: url).learned().map(\.word) == ["чаю"])
    }

    @Test func clearForgets() {
        let (m, url) = memory()
        for _ in 0..<2 { m.learn("кави", after: ["хочу"]) }
        m.save()
        m.clear()
        #expect(m.next(after: ["хочу"]).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
