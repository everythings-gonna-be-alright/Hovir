import Foundation
import Testing
@testable import Hovir

/// The Ukrainian voice's commas: a question-like jump before a comma is capped, everything else left as the voice
/// made it. The rule and its numbers come from Tools/tts-bench (see its README).
struct CommaIntonationTests {
    /// Real contours from the voice (Tools/tts-bench --export-fixture): the app must do what the benchmark measured.
    @Test func matchesTheBenchmark() throws {
        struct Case: Decodable { let text: String; let symbols: [String]; let valueToToken: [Int]; let f0: [Float]; let expected: [Float] }
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: Fixture.url("comma-intonation.json")))
        #expect(cases.count == 6)
        for c in cases {
            let out = CommaIntonation.capRises(f0: c.f0, valueToToken: c.valueToToken, symbols: c.symbols)
            #expect(out.count == c.f0.count)
            let worst = zip(out, c.expected).map { abs($0 - $1) }.max() ?? 0
            #expect(worst < 0.05, "\(c.text): off by \(worst) Hz")
        }
        // the worst ones did change; the two questions (one with a comma) didn't
        #expect(cases.prefix(4).allSatisfy { $0.expected != $0.f0 })
        #expect(cases.suffix(2).allSatisfy { $0.expected == $0.f0 })
    }

    /// symbols: ^ a b , $ with each token's frames; f0 per frame.
    private func contour(word: [Float], mark: String, before: [Float] = Array(repeating: 120, count: 20)) -> ([Float], [Int], [String]) {
        let symbols = ["^", "x", " ", "a", "b", mark, "$"]
        var f0: [Float] = [], f2t: [Int] = []
        f0 += before; f2t += Array(repeating: 1, count: before.count)   // the word before: the speaker's level
        f0 += [0, 0]; f2t += [2, 2]                                      // the space: unvoiced
        let half = word.count / 2
        f0 += word; f2t += Array(repeating: 3, count: half) + Array(repeating: 4, count: word.count - half)
        f0 += [0, 0]; f2t += [5, 5]                                      // the mark: a pause
        return (f0, f2t, symbols)
    }

    private static func semitones(_ a: Float, over b: Float) -> Float { 12 * log2(a / b) }

    /// A jump of 8 semitones at the end of the word before a comma: brought down near the cap, its start kept.
    @Test func capsAQuestionLikeJump() {
        let rise = (0..<12).map { i in Float(120 * pow(2, Double(i) * 8 / 11 / 12)) }  // 120 Hz up 8 st
        let (f0, f2t, symbols) = contour(word: Array(repeating: 120, count: 12) + rise, mark: ",")
        let out = CommaIntonation.capRises(f0: f0, valueToToken: f2t, symbols: symbols)
        let peak = out.max()!
        #expect(Self.semitones(peak, over: 120) < 3.5)
        #expect(Self.semitones(peak, over: 120) > 2.5)   // still rises: the sentence goes on
        #expect(Array(out.prefix(34)) == Array(f0.prefix(34)))  // the level before and the word's start untouched
    }

    /// A small continuation rise (1.5 semitones) is what a comma should sound like: left alone.
    @Test func leavesASmallRise() {
        let rise = (0..<10).map { i in Float(120 * pow(2, Double(i) * 1.5 / 9 / 12)) }
        let (f0, f2t, symbols) = contour(word: Array(repeating: 120, count: 10) + rise, mark: ",")
        #expect(CommaIntonation.capRises(f0: f0, valueToToken: f2t, symbols: symbols) == f0)
    }

    /// Only commas: the same jump before a question mark or a full stop stays as the voice made it.
    @Test func leavesOtherMarks() {
        let rise = (0..<12).map { i in Float(120 * pow(2, Double(i) * 8 / 11 / 12)) }
        for mark in ["?", ".", "!", ":"] {
            let (f0, f2t, symbols) = contour(word: Array(repeating: 120, count: 12) + rise, mark: mark)
            #expect(CommaIntonation.capRises(f0: f0, valueToToken: f2t, symbols: symbols) == f0)
        }
    }

    /// A comma inside a question keeps its rise: the voice hardly marks questions at the end, so that rise may be
    /// all that makes it one. Only the question's own commas: a statement's comma before it is still capped.
    @Test func leavesCommasInQuestions() {
        let rise = (0..<12).map { i in Float(120 * pow(2, Double(i) * 8 / 11 / 12)) }
        let (f0, f2t, symbols) = contour(word: Array(repeating: 120, count: 12) + rise, mark: ",")
        let question = symbols.dropLast() + ["c", "?", "$"]
        #expect(CommaIntonation.capRises(f0: f0, valueToToken: f2t, symbols: Array(question)) == f0)
        let statementFirst = symbols.dropLast() + ["c", ".", " ", "d", "?", "$"]
        #expect(CommaIntonation.capRises(f0: f0, valueToToken: f2t, symbols: Array(statementFirst)) != f0)
        #expect(CommaIntonation.inQuestion(5, ["^", "a", " ", "b", "c", ",", "d", "?", "$"]))
        #expect(!CommaIntonation.inQuestion(5, ["^", "a", " ", "b", "c", ",", "d", "!", "$"]))
        #expect(!CommaIntonation.inQuestion(5, ["^", "a", " ", "b", "c", ",", "d", "$"]))   // no end: a statement
    }

    /// Too little voice to judge (a short word, mostly unvoiced): untouched; unvoiced frames are never changed.
    @Test func leavesShortAndUnvoiced() {
        let (f0, f2t, symbols) = contour(word: [120, 0, 0, 200, 0], mark: ",")
        #expect(CommaIntonation.capRises(f0: f0, valueToToken: f2t, symbols: symbols) == f0)
        #expect(CommaIntonation.capRises(f0: [], valueToToken: [], symbols: ["^", "$"]).isEmpty)
    }
}
