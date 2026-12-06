import Foundation
import Testing
@testable import Hovir

/// The keyboard's waveform: driven by the voice alone (flat in silence), the voice travelling out from the mic.
struct LoudnessTests {
    /// 60 frames a second for `seconds`, the mic at `level`
    private func run(_ l: Loudness, level: Double, from start: Double, seconds: Double) -> Double {
        var t = start
        while t < start + seconds { _ = l.step(toward: level, at: t); t += 1.0 / 60 }
        return t
    }

    @Test func silenceIsFlat() {
        let l = Loudness()
        let now = run(l, level: 0, from: 0, seconds: 2)
        for i in 0..<20 {
            #expect(l.value(ago: Double(i) * 0.02, now: now) == Loudness.floor)
        }
    }

    @Test func theVoiceReachesTheFarBarsLater() {
        let l = Loudness()
        var now = run(l, level: 0, from: 0, seconds: 1)
        // speech starts: by the mic at once, out at the far end a moment later
        now = run(l, level: 0.6, from: now, seconds: 0.15)
        let near = l.value(ago: 0, now: now)
        let far = l.value(ago: 0.3, now: now)
        #expect(near > 0.5)
        #expect(far == Loudness.floor)
        // a little later the far end has it too
        now = run(l, level: 0.6, from: now, seconds: 0.5)
        #expect(l.value(ago: 0.3, now: now) > 0.5)
    }

    @Test func beforeTheFirstFrameIsSilence() {
        let l = Loudness()
        _ = l.step(toward: 1, at: 10)
        #expect(l.value(ago: 0.5, now: 10) == Loudness.floor)
    }
}
