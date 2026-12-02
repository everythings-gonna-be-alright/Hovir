import Foundation
import Testing
@testable import Hovir

/// The recognizer's final text: beam 4, with a greedy fallback when beam 4 returns nothing.
struct RecognizerTests {
    /// 16 kHz mono float WAV samples
    private func samples(_ name: String) throws -> [Float] {
        let data = try Data(contentsOf: Fixture.url(name))
        var off = 12
        while off + 8 <= data.count {
            let id = String(decoding: data[off..<off + 4], as: UTF8.self)
            let size = Int(data[off + 4..<off + 8].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            if id == "data" {
                return data[off + 8..<off + 8 + size].withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            }
            off += 8 + size + (size & 1)
        }
        return []
    }

    private func recognize(_ pcm: [Float], langs: String) throws -> [String] {
        let r = try Recognizer()
        r.begin(langs: langs)
        var words: [String] = []
        for start in stride(from: 0, to: pcm.count, by: 640) {
            for case .commit(let w) in r.push(Array(pcm[start..<min(start + 640, pcm.count)])) { words += w }
        }
        for case .commit(let w) in r.finish() { words += w }
        return words
    }

    /// "Перевірка алгоритмів декодування" under loud hiss (0 dB SNR, from Tools/asr-bench): a live session with
    /// beam 4 returns no words at all; greedy still hears some. With the fallback, the phrase isn't lost.
    @Test func noisyPhraseIsNotLost() throws {
        let words = try recognize(try samples("noisy-uk-beam-empty.wav"), langs: "uk")
        #expect(!words.isEmpty)
    }

    /// Silence stays silence: the fallback doesn't make words up.
    @Test func silenceGivesNothing() throws {
        #expect(try recognize([Float](repeating: 0, count: 16_000 * 2), langs: "uk").isEmpty)
    }
}
