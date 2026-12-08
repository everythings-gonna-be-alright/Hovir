import Foundation

/// What the recognizer hears, quiet speech brought up: toward -25 dBFS, at most +40 dB; speech loud enough is left as it
/// is. tinyasr loses words on quiet input (an iPhone held low, a soft voice; Voice Memos at arm's length: -40 dBFS):
/// Ukrainian public clips turned down 20 dB went from 9.1% to 16.5% WER, 30 dB to 20.8%; levelled, 9.2% both, and
/// unchanged at their own level (Tools/asr-bench/level.sh, README). Turning loud speech down only moved words at random.
/// Live, so only from what came before: 10 ms frames; a frame is speech if it's 12 dB over the noise floor
/// (which follows the quietest frames down at once, up 2 dB a second); the speech level is the mean power of the
/// speech frames, then a moving one (~0.5 s of speech). The gain follows it at once for the first 0.3 s of speech,
/// then up at most 5 dB a second, down 30; a peak that wouldn't fit drops it at once. Until anything is speech,
/// the gain is 0 dB: silence and steady noise pass as they are. Each frame moves smoothly from the last gain to the
/// next, and a softly rounded limit above 0.9 keeps the first frame of a sudden shout from clipping.
/// The keyboard runs the same in JavaScript (`Keyboard/Web/engine.html`, class Leveller: keep the two alike;
/// level.sh checks they agree). Only the recognizer's (and language detection's) input: recordings, pauses and
/// Stop After Silence keep the mic's own level.
struct Leveller {
    static let target = -25.0, maxGain = 40.0, minGain = 0.0
    static let frame = 160

    private(set) var gainDB = 0.0
    private var floorDB: Double?
    private var speechPower = 0.0, speechFrames = 0
    private var from = 1.0, to = 1.0           // this frame's gain, at its start and its end (linear)
    private var sum = 0.0, peak = 0.0, n = 0    // the frame so far (the input's own level)

    mutating func process(_ pcm: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: pcm.count)
        for (i, s) in pcm.enumerated() {
            let x = Double(s)
            let g = from + (to - from) * Double(n) / Double(Self.frame)
            out[i] = Float(Self.soft(x * g))
            sum += x * x; peak = max(peak, abs(x)); n += 1
            if n == Self.frame { endFrame() }
        }
        return out
    }

    /// up to 0.9 as it is; above, rounded off toward 1
    private static func soft(_ y: Double) -> Double {
        let a = abs(y)
        return a <= 0.9 ? y : (y < 0 ? -1 : 1) * (0.9 + 0.1 * tanh((a - 0.9) / 0.1))
    }

    private mutating func endFrame() {
        let power = sum / Double(Self.frame), e = 10 * log10(power + 1e-12)
        if let f = floorDB { floorDB = e < f ? e : min(e, f + 0.02) } else { floorDB = e }
        if e > floorDB! + 12, e > -90 {
            speechFrames += 1
            speechPower += (power - speechPower) * max(1 / Double(speechFrames), 0.02)
            let want = min(max(Self.target - 10 * log10(speechPower + 1e-12), Self.minGain), Self.maxGain)
            gainDB = speechFrames <= 30 ? want : want > gainDB ? min(want, gainDB + 0.05) : max(want, gainDB - 0.3)
        }
        if peak > 0 { gainDB = min(gainDB, 20 * log10(0.9 / peak)) }
        from = to; to = pow(10, gainDB / 20)
        sum = 0; peak = 0; n = 0
    }
}
