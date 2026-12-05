import Foundation
import NaturalLanguage

/// A voice memo's text in paragraphs, on device. Breaks go only between sentences, where the speaker paused
/// (measured in the audio as it's recognized, live or from a file); a long monologue with no pause is still cut
/// into readable lengths. The words are never changed. (Apple's NLContextualEmbedding was tried as a topic
/// signal and scored the gaps no better than chance; Foundation Models has no Ukrainian and rewrites.)
enum Paragraphs {
    /// A pause in the recording, after the first `words` words of the text (counted, not located: proofreading
    /// and replacements change letters, rarely the number of words).
    struct Pause: Equatable {
        var words: Int
        var seconds: Double
    }

    /// The text in paragraphs (separated by a blank line, as History keeps them), or the text as it was:
    /// one sentence, or already in paragraphs.
    static func format(_ text: String, pauses: [Pause]) -> String {
        guard !text.contains("\n") else { return text }
        let list = sentences(text)
        guard list.count > 1 else { return text }
        let ends = breaks(lengths: list.map(\.text.count), scores: scores(list.map(\.words).dropLast(), pauses: pauses))
        guard !ends.isEmpty else { return text }
        var paragraphs: [String] = [], start = 0
        for end in ends + [list.count - 1] {
            paragraphs.append(list[start...end].map(\.text).joined(separator: " "))
            start = end + 1
        }
        return paragraphs.joined(separator: "\n\n")
    }

    /// Each sentence, and how many words the text has up to its end.
    static func sentences(_ text: String) -> [(text: String, words: Int)] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var out: [(String, Int)] = [], words = 0
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let s = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { return true }
            words += wordCount(s)
            out.append((s, words))
            return true
        }
        return out
    }

    static func wordCount<S: StringProtocol>(_ s: S) -> Int { s.split(whereSeparator: \.isWhitespace).count }

    /// How strongly each gap between sentences (given by the words before it) asks for a break, 0…1: its pause
    /// against this speaker's usual one. A pause of 1.2 s is a clear break for someone who breathes 0.5 s between
    /// sentences; someone who dictates slowly, a second at every full stop, needs about twice their usual.
    static func scores(_ gaps: some Collection<Int>, pauses: [Pause]) -> [Double] {
        let seconds = gaps.map { w in pauses.filter { abs($0.words - w) <= 1 }.map(\.seconds).max() ?? 0 }
        // the usual pause: the 40th percentile over every gap (most sentence ends inside a stretch of speech have
        // none at all), and only from 6 gaps on: in a short text, its two real pauses would be "usual"
        let sorted = seconds.sorted()
        let usual = sorted.count < 6 ? 0 : sorted[sorted.count * 2 / 5]
        let scale = max(1, usual / 0.6)
        return seconds.map { min(1, max(0, ($0 / scale - 0.5) / 0.7)) }
    }

    /// The sentences after which a paragraph ends: the cheapest split, by dynamic programming. A paragraph
    /// costs a little in itself, more when it's short and much more past 450 characters (a few lines on the
    /// phone); a break costs 0.9 with no pause and pays for itself from a score of about 0.5. A lone sentence
    /// under 25 characters ("Okay.") is never a paragraph of its own.
    static func breaks(lengths: [Int], scores: [Double]) -> [Int] {
        let n = lengths.count
        guard n > 1 else { return [] }
        func paragraphCost(_ i: Int, _ j: Int) -> Double {
            let chars = lengths[i...j].reduce(j - i, +)
            if j == i && chars < 25 && n > 1 { return .infinity }
            var cost = 0.1
            if chars < 150 { cost += 0.4 * pow(Double(150 - chars) / 150, 2) }
            if chars > 450 { cost += 3 * pow(Double(chars - 450) / 450, 2) }
            return cost
        }
        // best[k]: the cheapest layout of the first k sentences; from[k]: where its last paragraph starts
        var best = [Double](repeating: .infinity, count: n + 1), from = [Int](repeating: 0, count: n + 1)
        best[0] = 0
        for j in 0..<n {
            for i in 0...j where best[i] < .infinity {
                let brk = j < n - 1 ? 0.9 - 2.4 * scores[j] : 0
                let c = best[i] + paragraphCost(i, j) + brk
                if c < best[j + 1] { best[j + 1] = c; from[j + 1] = i }
            }
        }
        var ends: [Int] = [], k = n
        while k > 0 { let i = from[k]; if k < n { ends.append(k - 1) }; k = i }
        return ends.reversed()
    }

    // MARK: pauses in the audio

    /// Loudness in 100 ms frames, collected as the audio goes by, and the moments text was committed: the
    /// pauses after each stretch of words.
    struct Listener {
        private(set) var frames: [Float] = []
        private var pending: [Float] = []
        private var marks: [(words: Int, frame: Int)] = []
        private var words = 0

        mutating func heard(_ pcm: [Float]) {
            pending += pcm
            while pending.count >= 1600 {
                frames.append(SilenceStop.rms(Array(pending[0..<1600])))
                pending.removeFirst(1600)
            }
        }

        mutating func committed(_ text: String) {
            words += Paragraphs.wordCount(text)
            marks.append((words, frames.count))
        }

        var pauses: [Pause] {
            let quiet = Paragraphs.quietLevel(frames)
            return marks.map { Pause(words: $0.words, seconds: Paragraphs.pause(frames: frames, at: $0.frame, quiet: quiet)) }
        }
    }

    /// The loudness below which a 100 ms frame is quiet: a few times the recording's own noise floor, never
    /// more than a tenth of its speech.
    static func quietLevel(_ frames: [Float]) -> Float {
        guard !frames.isEmpty else { return 0 }
        let sorted = frames.sorted()
        let floor = sorted[sorted.count / 10], speech = sorted[sorted.count * 9 / 10]
        return max(0.004, min(floor * 3, speech * 0.1))
    }

    /// The pause around frame `at` (100 ms frames of loudness), in seconds: the quiet run it's in, or, when the
    /// speech has already started again, the one ending within 1.5 s before it.
    static func pause(frames: [Float], at frame: Int, quiet: Float? = nil) -> Double {
        guard !frames.isEmpty else { return 0 }
        let level = quiet ?? quietLevel(frames)
        let isQuiet = { (k: Int) in frames[k] < level }
        var k = min(max(frame, 0), frames.count - 1)
        let limit = max(0, k - 15)
        while k > limit, !isQuiet(k) { k -= 1 }
        guard isQuiet(k) else { return 0 }
        var lo = k, hi = k
        while lo > 0, isQuiet(lo - 1) { lo -= 1 }
        while hi < frames.count - 1, isQuiet(hi + 1) { hi += 1 }
        return Double(hi - lo + 1) / 10
    }
}
