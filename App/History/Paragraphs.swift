import Foundation
import NaturalLanguage

/// A voice memo's text in paragraphs, on device. Breaks go only between sentences, where the speaker paused
/// (measured in the recording as it's transcribed); a long monologue with no pause is still cut into readable
/// lengths. The words are never changed. `shifts` takes a topic signal per gap from a sentence-embedding model
/// when there is one: Apple's NLContextualEmbedding was tried and scored the gaps no better than chance.
enum Paragraphs {
    /// A pause in the recording: `offset` characters of the text were said before it.
    struct Pause: Equatable {
        var offset: Int
        var seconds: Double
    }

    /// The text in paragraphs (separated by a blank line, as History keeps them), or the text as it was:
    /// short, or already in paragraphs.
    static func format(_ text: String, pauses: [Pause]) -> String {
        layout(text, shifts: nil, pauses: pauses)
    }

    // MARK: the layout (pure)

    /// Too short to need paragraphs, or someone already made them.
    static func worthSplitting(_ text: String) -> Bool {
        text.count >= 200 && !text.contains("\n") && sentences(text).count >= 4
    }

    /// Each sentence and where it ends (characters from the start, its closing punctuation included).
    static func sentences(_ text: String) -> [(text: String, end: Int)] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var out: [(String, Int)] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let s = text[range]
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return true }
            // the end of the sentence without the spaces after it
            var end = range.upperBound
            while end > range.lowerBound, text[text.index(before: end)].isWhitespace { end = text.index(before: end) }
            out.append((trimmed, text.distance(from: text.startIndex, to: end)))
            return true
        }
        return out
    }

    /// shifts: how much the topic turns at each gap between sentences (0…1, nil: not known);
    /// pauses: from the recording, matched to the sentence ends.
    static func layout(_ text: String, shifts: [Double]?, pauses: [Pause]) -> String {
        guard worthSplitting(text) else { return text }
        let list = sentences(text)
        let gaps = list.count - 1
        let shifts = shifts?.count == gaps ? shifts : nil
        let seconds = list.dropLast().map { s in
            pauses.filter { abs($0.offset - s.end) <= 2 }.map(\.seconds).max() ?? 0
        }
        let scores = (0..<gaps).map { g in (shifts?[g] ?? 0) + pauseScore(seconds[g]) }
        let ends = breaks(lengths: list.map(\.text.count), scores: scores)
        var paragraphs: [String] = [], start = 0
        for end in ends + [list.count - 1] {
            paragraphs.append(list[start...end].map(\.text).joined(separator: " "))
            start = end + 1
        }
        return paragraphs.joined(separator: "\n\n")
    }

    /// 0 for a breath (under 0.6 s), 1 for a real pause (2 s and longer).
    static func pauseScore(_ seconds: Double) -> Double { min(1, max(0, (seconds - 0.6) / 1.4)) }

    /// The sentences after which a paragraph ends: the cheapest split, by dynamic programming. A paragraph
    /// costs a little in itself and more when it's outside a comfortable length (150…450 characters, a few
    /// lines on the phone); a break costs less the stronger its gap's score, and pays for itself above 0.75.
    /// A lone short sentence is never a paragraph of its own.
    static func breaks(lengths: [Int], scores: [Double]) -> [Int] {
        let n = lengths.count
        guard n > 1 else { return [] }
        func paragraphCost(_ i: Int, _ j: Int) -> Double {
            let chars = lengths[i...j].reduce(j - i, +)
            if j == i && chars < 160 && !(i == 0 && j == n - 1) { return .infinity }
            var cost = 0.1
            if chars < 150 { cost += pow(Double(150 - chars) / 150, 2) }
            if chars > 450 { cost += 3 * pow(Double(chars - 450) / 450, 2) }
            return cost
        }
        // best[k]: the cheapest layout of the first k sentences; from[k]: where its last paragraph starts
        var best = [Double](repeating: .infinity, count: n + 1), from = [Int](repeating: 0, count: n + 1)
        best[0] = 0
        for j in 0..<n {
            for i in 0...j where best[i] < .infinity {
                let brk = j < n - 1 ? 0.9 - 1.2 * scores[j] : 0
                let c = best[i] + paragraphCost(i, j) + brk
                if c < best[j + 1] { best[j + 1] = c; from[j + 1] = i }
            }
        }
        var ends: [Int] = [], k = n
        while k > 0 { let i = from[k]; if k < n { ends.append(k - 1) }; k = i }
        return ends.reversed()
    }

    /// How much the topic turns at each gap: the two sentences before it against the two after it
    /// (1 − cosine), scored against the text's own gaps (its average 0.5, two deviations above it 1).
    static func shifts(_ vectors: [[Float]]) -> [Double] {
        guard vectors.count > 1 else { return [] }
        func mean(_ r: Range<Int>) -> [Float] {
            let r = r.clamped(to: 0..<vectors.count)
            var sum = [Float](repeating: 0, count: vectors[0].count)
            for v in vectors[r] { for k in sum.indices { sum[k] += v[k] } }
            return sum
        }
        func cosine(_ a: [Float], _ b: [Float]) -> Double {
            let dot = zip(a, b).reduce(Float(0)) { $0 + $1.0 * $1.1 }
            let na = a.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot(), nb = b.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot()
            return na > 0 && nb > 0 ? Double(dot / (na * nb)) : 1
        }
        let raw = (0..<(vectors.count - 1)).map { g in 1 - cosine(mean(g - 1..<g + 1), mean(g + 1..<g + 3)) }
        let avg = raw.reduce(0, +) / Double(raw.count)
        let sd = (raw.map { ($0 - avg) * ($0 - avg) }.reduce(0, +) / Double(raw.count)).squareRoot()
        guard sd > 1e-6 else { return raw.map { _ in 0.5 } }
        return raw.map { min(1, max(0, 0.5 + ($0 - avg) / sd / 4)) }
    }

    // MARK: pauses in the recording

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
