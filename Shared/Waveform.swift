import SwiftUI

/// Rolling mic-level bars, newest on the right. Fed ~12 levels a second; the bars spring to each
/// new height so the motion reads as voice, not as a jittery meter.
struct LiveWaveform: View {
    var levels: [Float]
    var bars = 28
    var tint: Color = .live

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 3
            let width = max(2, (geo.size.width - spacing * CGFloat(bars - 1)) / CGFloat(bars))
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<bars, id: \.self) { i in
                    let level = value(at: i)
                    Capsule()
                        .fill(tint.opacity(0.35 + 0.65 * Double(i) / Double(bars)))
                        .frame(width: width, height: max(width, geo.size.height * CGFloat(level)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.7), value: levels)
        }
        .accessibilityHidden(true)
    }

    /// Right-aligned: the last `bars` levels, padded with silence on the left.
    private func value(at i: Int) -> Float {
        let offset = bars - levels.count
        guard i >= offset else { return 0.06 }
        return max(0.06, min(1, levels[i - offset]))
    }
}

/// A soft, slowly drifting colour field (MeshGradient) that brightens with the voice: the
/// "something is listening" cue, kept behind content and never under text-heavy glass.
struct Aura: View {
    var active: Bool
    var level: Float = 0
    var listeningTint: Color = .live

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active || reduceMotion)) { context in
            let t = Float(context.date.timeIntervalSinceReferenceDate)
            MeshGradient(width: 3, height: 3, points: points(t), colors: colors)
        }
        .blur(radius: 50)
        .opacity(opacity)
        .animation(.smooth(duration: 0.8), value: active)
        .animation(.smooth(duration: 0.2), value: level)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var opacity: Double {
        let base = scheme == .dark ? 0.55 : 0.45
        let idle = reduceTransparency ? 0.08 : 0.16
        return active ? base + Double(min(level, 1)) * 0.4 : idle
    }

    private var colors: [Color] {
        let accent: Color = active ? listeningTint : .brand
        return [.brand, .accent, accent,
                .accent, accent.opacity(0.8), .brand,
                .clear, .clear, .clear]
    }

    private func points(_ t: Float) -> [SIMD2<Float>] {
        let w: Float = reduceMotion ? 0 : 0.12
        func d(_ phase: Float) -> Float { sin(t * 0.7 + phase) * w }
        return [
            SIMD2(0, 0), SIMD2(0.5 + d(0), 0), SIMD2(1, 0),
            SIMD2(0, 0.45 + d(1)), SIMD2(0.5 + d(2), 0.5 + d(3)), SIMD2(1, 0.45 + d(4)),
            SIMD2(0, 1), SIMD2(0.5, 1), SIMD2(1, 1),
        ]
    }
}

/// A finer, smoother voice waveform, full width from the first word: every bar answers the voice at once (no
/// history scrolling in from one edge). The loudness follows the voice (quick to rise, slower to fall); across the
/// bars, a few slow waves moving at different speeds give each its own height, so it reads as a living voice and
/// not a meter. Tallest by the mic (the canvas's leading edge), smaller outwards. Drawn in one Canvas (one layer,
/// cheap in the keyboard), at the display's rate only while `active`.
struct SmoothWaveform: View {
    var levels: [Float]
    var active: Bool
    var tint: Color = .live
    var barWidth: CGFloat = 2
    var gap: CGFloat = 2
    /// lit as the voice keyboard's recording button: a soft light of its own colour around the bars, deeper by the
    /// mic and lighter towards the far end
    var glow = false

    @State private var loudness = Loudness()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !active)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let level = loudness.step(toward: Double(levels.last ?? 0), at: context.date.timeIntervalSinceReferenceDate)
                let pitch = barWidth + gap
                let count = max(1, Int((size.width + gap) / pitch))
                let mid = size.height / 2
                if glow { g.addFilter(.shadow(color: tint.opacity(0.55), radius: 3)) }
                for i in 0..<count {
                    // 0 by the mic, 1 at the far end
                    let x = Double(i) / Double(max(1, count - 1))
                    // each bar's share of the voice: slow waves across the bars, moving at their own speeds
                    let w = 0.5 * sin(x * 9.0 - t * 5.0) + 0.3 * sin(x * 17.0 + t * 7.3) + 0.2 * sin(x * 4.1 - t * 2.1)
                    let shape = 0.55 + 0.45 * w           // 0.1…1
                    let taper = 1 - 0.35 * x              // tallest by the mic
                    let v = level * shape * taper
                    let h = max(barWidth, CGFloat(v) * size.height)
                    let rect = CGRect(x: CGFloat(i) * pitch, y: mid - h / 2, width: barWidth, height: h)
                    g.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2),
                           with: .color(glow ? Self.lit(tint, x).opacity(1 - 0.5 * x) : tint.opacity(1 - 0.55 * x)))
                }
            }
        }
        .onChange(of: active) { _, on in if on { loudness.reset() } }
        .accessibilityHidden(true)
    }

    /// the tint by the mic, mixed towards a lighter coral along the bars (the button's face: lighter at its top)
    private static func lit(_ tint: Color, _ x: Double) -> Color {
        tint.mix(with: Color(red: 1.0, green: 0.55, blue: 0.50), by: 0.6 * x)
    }
}

/// The voice's loudness as the waveform shows it: rising quickly to a louder level, falling back slowly (a voice
/// between syllables doesn't drop to nothing), a little lifted so quiet speech shows.
final class Loudness {
    private var value = 0.0
    private var last: Double?

    func reset() { value = 0; last = nil }

    func step(toward target: Double, at now: Double) -> Double {
        let dt = min(0.1, max(0, now - (last ?? now)))
        last = now
        let goal = min(1, 1.3 * pow(max(0, min(1, target)), 0.7))  // ordinary speech near the full height
        let rate = goal > value ? 18.0 : 5.0        // per second: quick up, slower down
        value += (goal - value) * min(1, rate * dt)
        return max(0.06, value)
    }
}
