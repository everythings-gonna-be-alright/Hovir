import Foundation
import Testing
@testable import Hovir

/// A voice memo's text in paragraphs: breaks only between sentences, where the speaker paused; the words
/// themselves never change.
struct ParagraphsTests {
    private let story = [
        "I went to the market this morning.", "The vegetables were fresh and cheap.",
        "I bought tomatoes, cucumbers and a big watermelon.", "The seller gave me a discount.",
        "Then I had a meeting with the team.", "We talked about the new release.",
        "Everyone agreed to ship it next Friday.", "The designers still need two days.",
        "In the evening I read a book.", "It was a detective story set in Lviv.",
        "The ending surprised me completely.", "I want to read the sequel soon.",
    ]
    private var text: String { story.joined(separator: " ") }

    private func words(_ s: String) -> [Substring] { s.split(whereSeparator: \.isWhitespace) }
    /// the pause after sentence `i` (0-based) of `text`
    private func after(_ i: Int, _ seconds: Double, in text: String) -> Paragraphs.Pause {
        .init(words: Paragraphs.sentences(text)[i].words, seconds: seconds)
    }

    @Test func oneSentenceStaysAsItIs() {
        #expect(Paragraphs.format("Buy milk and call mom at six.", pauses: []) == "Buy milk and call mom at six.")
        #expect(Paragraphs.format("", pauses: []) == "")
    }

    @Test func sentencesAndTheirWords() {
        let s = Paragraphs.sentences("Привіт. Як твої справи? Добре!")
        #expect(s.map(\.text) == ["Привіт.", "Як твої справи?", "Добре!"])
        #expect(s.map(\.words) == [1, 4, 5])
    }

    /// Pauses after the 4th and 8th sentences, breaths elsewhere: three paragraphs, there.
    @Test func breaksWhereTheSpeakerPaused() {
        let pauses = (0..<story.count - 1).map { after($0, $0 == 3 || $0 == 7 ? 1.8 : 0.4, in: text) }
        #expect(Paragraphs.format(text, pauses: pauses)
            == [story[0..<4], story[4..<8], story[8...]].map { $0.joined(separator: " ") }.joined(separator: "\n\n"))
    }

    /// A short dictation with one clear pause (what a quick test sounds like) gets its two paragraphs too.
    @Test func aShortDictationWithAPause() {
        let short = "Це перше речення для перевірки. Ось і друге. Тепер новий абзац після паузи. І ще одне речення."
        let out = Paragraphs.format(short, pauses: [after(1, 1.5, in: short)])
        #expect(out == "Це перше речення для перевірки. Ось і друге.\n\nТепер новий абзац після паузи. І ще одне речення.")
    }

    /// The case from the phone: five sentences, two clear pauses (half the gaps). Both break.
    @Test func halfTheGapsPausedInAShortText() {
        let t = "So who did you? Then I went to the market near the house. We had a meeting with the team. The designer needs two days. Overshrie young arrested."
        let out = Paragraphs.format(t, pauses: [after(1, 2.0, in: t), after(3, 1.9, in: t)])
        #expect(out.components(separatedBy: "\n\n").count == 3, "\(out)")
    }

    /// Someone who dictates slowly, a second at every full stop: only the clearly longer pause breaks.
    @Test func aSlowSpeakersUsualPausesDontBreak() {
        let pauses = (0..<story.count - 1).map { after($0, $0 == 5 ? 2.6 : 1.1, in: text) }
        let paragraphs = Paragraphs.format(text, pauses: pauses).components(separatedBy: "\n\n")
        #expect(paragraphs.count == 2)
        #expect(paragraphs[0].hasSuffix(story[5]))
    }

    /// Short breaths only, short text: one paragraph.
    @Test func noPauseNoBreakInShortText() {
        let pauses = (0..<story.count - 1).map { after($0, 0.3, in: text) }
        #expect(!Paragraphs.format(text, pauses: pauses).contains("\n"))
    }

    /// Whatever the pauses, the words are the same and in the same order, and no paragraph is a lone "Okay."
    @Test func wordsNeverChange() {
        let withShort = text + " Okay. " + text
        for _ in 0..<20 {
            let n = Paragraphs.sentences(withShort).count
            let pauses = (0..<n - 1).map { after($0, Double.random(in: 0...3), in: withShort) }
            let out = Paragraphs.format(withShort, pauses: pauses)
            #expect(words(out) == words(withShort))
            #expect(!out.components(separatedBy: "\n\n").contains("Okay."))
        }
    }

    /// A long monologue with no pause at all is still cut into readable pieces.
    @Test func longTextWithNoPauseIsStillCut() {
        let long = (story + story + story).joined(separator: " ")
        let paragraphs = Paragraphs.format(long, pauses: []).components(separatedBy: "\n\n")
        #expect(paragraphs.count >= 3)
        #expect(paragraphs.allSatisfy { $0.count <= 900 })
    }

    /// Text that already has paragraphs (typed by hand) is left alone.
    @Test func existingParagraphsAreKept() {
        let typed = story[0..<6].joined(separator: " ") + "\n\n" + story[6...].joined(separator: " ")
        #expect(Paragraphs.format(typed, pauses: []) == typed)
    }

    /// The pause around a moment of the recording: the quiet 100 ms frames on both sides of it.
    @Test func pauseFromLoudness() {
        let loud: Float = 0.2, quiet: Float = 0.001
        let frames = Array(repeating: loud, count: 10) + Array(repeating: quiet, count: 15) + Array(repeating: loud, count: 10)
        // the commit comes a little after the speech stopped
        #expect(abs(Paragraphs.pause(frames: frames, at: 13) - 1.5) < 0.01)
        // speech already resumed: the quiet just before still counts
        #expect(abs(Paragraphs.pause(frames: frames, at: 27) - 1.5) < 0.01)
        #expect(Paragraphs.pause(frames: Array(repeating: loud, count: 30), at: 15) == 0)
    }

    /// The listener: audio in any chunk size, commits counted in words, each with the pause around it.
    @Test func listenerCountsWordsAndPauses() {
        var l = Paragraphs.Listener()
        let speech = [Float](repeating: 0.2, count: 16_000), silence = [Float](repeating: 0.0005, count: 24_000)
        l.heard(speech); l.committed("one two three")
        for i in stride(from: 0, to: silence.count, by: 1000) { l.heard(Array(silence[i..<i + 1000])) }
        l.heard(speech); l.committed("four five")
        #expect(l.frames.count == 35)
        #expect(l.pauses.map(\.words) == [3, 5])
        #expect(abs(l.pauses[0].seconds - 1.5) < 0.01, "\(l.pauses)")
    }
}
