import Foundation
import Testing
@testable import Hovir

/// The natural voice synthesizes text in chunks; its memory grows steeply with chunk length, so a chunk must
/// never exceed the limit (one 250-character sentence took ~1.5 GB and got the app killed on an iPhone).
struct SpeechChunksTests {
    let longSentence = "Депутатка Верховної Ради Мар'яна Безугла (фракція \"Слуга народу\") вважає, що заброньованих від "
        + "військової служби в Україні має бути якомога менше, що справедливо щодо тих, хто воює без визначених "
        + "термінів служби, але бронювання не має ставати інструментом тиску на журналістів чи громадські організації"

    @Test func noChunkIsLongerThanTheLimit() {
        let chunks = Supertonic.chunks(longSentence, maxLen: 120)
        #expect(chunks.count > 1)
        for c in chunks { #expect(c.count <= 120, "too long (\(c.count)): \(c)") }
    }

    @Test func noWordIsLost() {
        let chunks = Supertonic.chunks(longSentence, maxLen: 120)
        #expect(chunks.joined(separator: " ").split(separator: " ") == longSentence.split(separator: " "))
    }

    /// Breaks where a speaker would pause: after a comma, not in the middle of a phrase.
    @Test func longSentencesBreakAtCommas() {
        let chunks = Supertonic.chunks(longSentence, maxLen: 120)
        for c in chunks.dropLast() { #expect(c.hasSuffix(","), "broke mid-phrase: \(c)") }
    }

    /// A run of words without any punctuation still gets cut, between words.
    @Test func unpunctuatedTextIsCutBetweenWords() {
        let words = Array(repeating: "слово", count: 60).joined(separator: " ")
        let chunks = Supertonic.chunks(words, maxLen: 120)
        for c in chunks { #expect(c.count <= 120 && !c.hasPrefix(" ") && !c.hasSuffix(" ")) }
        #expect(chunks.joined(separator: " ") == words)
    }
}
