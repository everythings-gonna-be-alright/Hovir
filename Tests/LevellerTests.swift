import Foundation
import Testing
@testable import Hovir

/// What the recognizer hears, quiet speech brought up (Leveller): speech loud enough, silence and noise left alone, never
/// clipped, the same in whatever chunks the mic delivers it.
struct LevellerTests {
    /// speech-like bursts (a 300 Hz tone, 0.3 s on, 0.1 s off) at `db` dBFS RMS, after half a second of faint noise
    static func speech(db: Double, seconds: Double = 4, noise: Double = -80) -> [Float] {
        let rate = 16_000.0, amp = pow(10, db / 20) * 2.squareRoot(), floor = pow(10, noise / 20) * 3.squareRoot()
        var seed: UInt32 = 1
        func rnd() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed) / Double(UInt32.max) * 2 - 1 }
        return (0..<Int(seconds * rate)).map { i in
            let t = Double(i) / rate, on = t >= 0.5 && (t - 0.5).truncatingRemainder(dividingBy: 0.4) < 0.3
            return Float((on ? amp * sin(2 * .pi * 300 * t) : 0) + floor * rnd())
        }
    }

    static func db(_ x: ArraySlice<Float>) -> Double {
        10 * log10(x.reduce(0) { $0 + Double($1) * Double($1) } / Double(max(x.count, 1)) + 1e-12)
    }

    /// RMS of the last burst (3.3–3.6 s: on), in dBFS
    static func lastBurst(_ y: [Float]) -> Double { db(y[Int(3.32 * 16_000)..<Int(3.58 * 16_000)]) }

    @Test func quietSpeechIsBroughtUp() {
        var l = Leveller()
        let y = l.process(Self.speech(db: -50))
        #expect(abs(Self.lastBurst(y) - Leveller.target) < 2)
    }

    @Test func veryQuietSpeechGetsAtMostTheLargestGain() {
        var l = Leveller()
        let y = l.process(Self.speech(db: -80, noise: -110))
        #expect(abs(Self.lastBurst(y) - (-80 + Leveller.maxGain)) < 2)
    }

    @Test func speechLoudEnoughIsLeftAsItIs() {
        for db in [-6.0, -18, -22] {
            var l = Leveller()
            let x = Self.speech(db: db), y = l.process(x)
            #expect(zip(x, y).allSatisfy { abs($0 - $1) < 1e-6 }, "\(db) dBFS")
        }
    }

    @Test func silenceAndSteadyNoiseAreLeftAlone() {
        var l = Leveller()
        let x = Self.speech(db: -200, noise: -55)   // no bursts: noise only
        let y = l.process(x)
        #expect(zip(x, y).allSatisfy { abs($0 - $1) < 1e-6 })
    }

    @Test func aSuddenLoudSoundAfterQuietSpeechNeverClips() {
        var l = Leveller()
        var x = Self.speech(db: -50)
        let shout = Self.speech(db: -3, seconds: 1.5)
        x += shout[8_000...]   // bursts at -3 dBFS straight after the quiet ones, gain still +30
        let y = l.process(x)
        #expect(y.allSatisfy { abs($0) <= 1 })
        // within a frame or two the gain is back where the peaks fit
        let late = y[(x.count - 8_000)...]
        #expect(late.map { abs($0) }.max()! <= 0.95)
    }

    @Test func theChunksTheMicDeliversDontMatter() {
        let x = Self.speech(db: -45)
        var whole = Leveller(), a = Leveller(), b = Leveller()
        let y = whole.process(x)
        var ya: [Float] = [], yb: [Float] = []
        for i in stride(from: 0, to: x.count, by: 1_600) { ya += a.process(Array(x[i..<min(i + 1_600, x.count)])) }
        for i in stride(from: 0, to: x.count, by: 7) { yb += b.process(Array(x[i..<min(i + 7, x.count)])) }
        #expect(y == ya)
        #expect(y == yb)
    }
}
