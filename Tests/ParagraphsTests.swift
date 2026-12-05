import Foundation
import Testing
@testable import Hovir

/// A voice memo's text in paragraphs: breaks only between sentences, where the topic turns or the speaker
/// paused; the words themselves never change.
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

    @Test func shortTextStaysOneParagraph() {
        let short = "Buy milk. Call mom at six."
        #expect(Paragraphs.layout(short, shifts: nil, pauses: []) == short)
        #expect(Paragraphs.layout("", shifts: nil, pauses: []) == "")
    }

    @Test func sentencesAndWhereTheyEnd() {
        let s = Paragraphs.sentences("Привіт. Як справи? Добре!")
        #expect(s.map(\.text) == ["Привіт.", "Як справи?", "Добре!"])
        #expect(s.map(\.end) == [7, 18, 25])
    }

    /// The topic turns after the 4th and the 8th sentence: the breaks go there.
    @Test func breaksWhereTheTopicTurns() {
        var shifts = Array(repeating: 0.2, count: story.count - 1)
        shifts[3] = 1; shifts[7] = 1
        let out = Paragraphs.layout(text, shifts: shifts, pauses: [])
        #expect(out == [story[0..<4], story[4..<8], story[8...]].map { $0.joined(separator: " ") }
            .joined(separator: "\n\n"))
    }

    /// No topic signal, but a long pause after the 6th sentence.
    @Test func breaksWhereTheSpeakerPaused() {
        let end = Paragraphs.sentences(text)[5].end
        let out = Paragraphs.layout(text, shifts: nil, pauses: [.init(offset: end, seconds: 2.5)])
        let paragraphs = out.components(separatedBy: "\n\n")
        #expect(paragraphs.count >= 2)
        #expect(paragraphs[0].hasSuffix(story[5]))
    }

    /// Whatever the signals, the words are the same and in the same order, and no paragraph is a lone
    /// short sentence.
    @Test func wordsNeverChange() {
        for seed in 0..<20 {
            var g = SystemRandomNumberGenerator()
            let shifts = (0..<(story.count - 1)).map { _ in Double.random(in: 0...1, using: &g) }
            let out = Paragraphs.layout(text, shifts: seed.isMultiple(of: 2) ? shifts : nil, pauses: [])
            #expect(words(out) == words(text))
            for p in out.components(separatedBy: "\n\n") {
                #expect(Paragraphs.sentences(p).count >= 2 || p.count >= 160, "\(p)")
            }
        }
    }

    /// A long monologue with no signal at all is still cut into readable pieces.
    @Test func longTextWithNoSignalIsStillCut() {
        let long = (story + story + story).joined(separator: " ")
        let paragraphs = Paragraphs.layout(long, shifts: nil, pauses: []).components(separatedBy: "\n\n")
        #expect(paragraphs.count >= 3)
        #expect(paragraphs.allSatisfy { $0.count <= 900 })
    }

    /// Text that already has paragraphs (typed by hand) is left alone.
    @Test func existingParagraphsAreKept() {
        let typed = story[0..<6].joined(separator: " ") + "\n\n" + story[6...].joined(separator: " ")
        #expect(Paragraphs.layout(typed, shifts: nil, pauses: []) == typed)
    }

    /// Topic shift from sentence vectors: the windows either side of a gap compared, scored 0…1.
    @Test func shiftsFromVectors() {
        let a: [Float] = [1, 0, 0], b: [Float] = [0, 1, 0]
        let shifts = Paragraphs.shifts([a, a, a, b, b, b])
        #expect(shifts.count == 5)
        #expect(shifts.firstIndex(of: shifts.max()!) == 2)
        #expect(shifts.allSatisfy { (0...1).contains($0) })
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
}

