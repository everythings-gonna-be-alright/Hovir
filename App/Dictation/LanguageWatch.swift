import Foundation

/// Automatic and translation pairs inside one speech model (Ukrainian and English): which language each sentence is
/// in, decided by tinylid instead of tinyasr. With several languages tinyasr decodes in each and keeps the more
/// confident one, and that confidence doesn't tell them apart: a Ukrainian sentence with names or brands sometimes
/// came out as English nonsense ("National way director Boghdad Mihourewich…"). tinylid was right on every sample
/// from 2 s (Tools/asr-bench quality.sh).
///
/// The session runs in one language. The speech since the last committed sentence is kept; at each checkpoint (1, 2,
/// 5, 10 s of it) tinylid hears it, and a sure enough answer for the other language switches: that speech is decoded
/// again in it. Words already committed stay. Pure: DictationService feeds it audio, commits and tinylid's answers.
struct LanguageWatch {
    let langs: [String]
    /// the language the session decodes in
    private(set) var lang: String
    /// once settled, the speech kept (s): enough for the start of the next sentence, which its commit reveals late
    static let keepWhenSettled = 5.0

    /// the speech since the current sentence began (or the last few seconds, once settled)
    private var audio: [Float] = []
    /// absolute sample positions: of audio[0], and where the current session's audio began
    private var start = 0
    private var sessionStart = 0
    private var next = 0
    private var settled = false

    init(langs: [String], start: String) {
        self.langs = langs
        lang = langs.contains(start) ? start : langs[0]
    }

    var kept: Int { audio.count }

    mutating func heard(_ pcm: [Float]) {
        audio += pcm
        let max = Int(Self.keepWhenSettled * 16_000)
        if settled, audio.count > max {
            let drop = audio.count - max
            audio.removeFirst(drop)
            start += drop
        }
    }

    /// A sentence was committed, its last word ending this far into the session: the next one is checked anew.
    mutating func committed(endingAt seconds: Double) {
        let end = sessionStart + Int(seconds * 16_000)
        if end > start {
            let drop = min(end - start, audio.count)
            audio.removeFirst(drop)
            start += drop
        }
        next = 0
        settled = false
    }

    /// The speech to ask tinylid about, when a checkpoint is reached (each is asked once).
    mutating func due() -> (clip: [Float], minShare: Double)? {
        guard !settled, next < LanguageDetection.checkpoints.count else { return nil }
        let checkpoint = LanguageDetection.checkpoints[next]
        guard Double(audio.count) / 16_000 >= checkpoint.seconds else { return nil }
        next += 1
        return (audio, checkpoint.minShare)
    }

    /// tinylid's probabilities for the clip of `due`: the language to switch to and the speech to decode again in
    /// it, or nil (the same language: settled; not sure enough: the next checkpoint asks again). A switch isn't
    /// settled: the next checkpoint hears more and may switch back (1 s of Lesya's «Сім'я з п'ятьма…» was 91 %
    /// English, 2 s of it 100 % Ukrainian).
    mutating func answer(_ probs: [String: Float], minShare: Double) -> (lang: String, audio: [Float])? {
        guard !settled, let v = LanguageDetection.verdict(probs: probs, among: langs), v.share >= minShare else { return nil }
        guard v.side != lang else { settled = true; return nil }
        lang = v.side
        sessionStart = start
        return (v.side, audio)
    }
}
