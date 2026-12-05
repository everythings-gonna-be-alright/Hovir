import Foundation

/// HolosTTS sometimes lifts the word before a comma so high that the comma sounds like a question mark. Between
/// its prosody model (which decides the pitch) and its decoder, the pitch on that word is capped: a small rise stays
/// (the sentence goes on), a question-like jump is mostly flattened. Nothing else changes: other marks, unvoiced
/// frames, and questions: a comma inside a question is left alone (the voice hardly marks a question at its end,
/// so a rise at a comma may be all that makes it sound like one).
///
/// Measured with Tools/tts-bench on 259 sentences (news, long multi-clause ones, questions) and both voices:
/// question-like commas in statements 9.5% -> 0% (long multi-clause sentences: 20.6% -> 0%), most of the ordinary
/// small rise before a comma kept, questions untouched, no added pitch jumps. A literal port of its rule
/// "both 2.5/3.0 keep 0.25, not in questions"; CommaIntonationTests checks it against the benchmark's own output.
enum CommaIntonation {
    /// above the word's own start: semitones let through as they are
    static let startCap: Float = 2.5
    /// above the speaker's level before the word
    static let levelCap: Float = 3.0
    /// share of the excess over a cap that is kept
    static let keep: Float = 0.25
    /// the speaker's level: the pitch values before the word (12.5 ms each: one second)
    static let levelValues = 80
    /// less voice than this in a word (150 ms) is too little to judge
    static let minVoiced = 12
    /// Hz: below it a frame is unvoiced (the model writes ~0 there)
    static let voiced: Float = 30

    /// f0: the pitch (two values per decoder frame); valueToToken: each value's token; symbols: the tokens ("^",
    /// phoneme characters, "$").
    static func capRises(f0: [Float], valueToToken: [Int], symbols: [String]) -> [Float] {
        let commas = symbols.indices.filter { symbols[$0] == "," && !inQuestion($0, symbols) }
        guard !commas.isEmpty, f0.count == valueToToken.count else { return f0 }
        var out = f0
        // against the word's start for every comma, then against the level before it (as the benchmark)
        for i in commas { cap(&out, word: values(before: i, symbols, valueToToken), cap: startCap, levelRef: false) }
        for i in commas { cap(&out, word: values(before: i, symbols, valueToToken), cap: levelCap, levelRef: true) }
        return out
    }

    /// The comma at i belongs to a question: the first sentence end after it is a question mark.
    static func inQuestion(_ i: Int, _ symbols: [String]) -> Bool {
        symbols[(i + 1)...].first { [".", "!", "?", "…"].contains($0) } == "?"
    }

    /// The pitch values of the word ending at token i (the mark's own too): tokens after the last space before it.
    private static func values(before i: Int, _ symbols: [String], _ valueToToken: [Int]) -> [Int] {
        var j = i - 1
        while j > 0 && symbols[j] != " " { j -= 1 }
        return valueToToken.indices.filter { valueToToken[$0] > j && valueToToken[$0] <= i }
    }

    private static func cap(_ f0: inout [Float], word: [Int], cap: Float, levelRef: Bool) {
        let voicedFrames = word.filter { f0[$0] > voiced }
        guard voicedFrames.count >= minVoiced, let first = word.first else { return }
        let startLevel = median(voicedFrames.prefix(voicedFrames.count / 2).map { f0[$0] })
        var base = startLevel
        if levelRef {
            let before = (max(0, first - levelValues)..<first).map { f0[$0] }.filter { $0 > voiced }
            if before.count >= minVoiced { base = median(before) }
        }
        guard base > 0 else { return }
        for k in voicedFrames {
            let s = 12 * log2(f0[k] / base)
            if s > cap { f0[k] = base * pow(2, (cap + (s - cap) * keep) / 12) }
        }
    }

    /// numpy's median: the middle value, or the mean of the two middle ones.
    private static func median(_ values: [Float]) -> Float {
        let s = values.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
