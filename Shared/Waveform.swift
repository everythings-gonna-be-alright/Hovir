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

/// A finer, smoother voice waveform, full width from the first word, drawn flat (one colour, no glow) and moved by
/// the voice alone: a flat line in silence. The loudness follows the voice (quick to rise, slower to fall) and
/// travels out from the mic: the bars by it answer at once, the far ones a moment later, so a word rolls outwards.
/// Each bar has its own fixed share of it (an uneven comb, not a block), tallest by the mic (the canvas's leading
/// edge). Drawn in one Canvas (one layer, cheap in the keyboard), at the display's rate only while `active`.
struct SmoothWaveform: View {
    var levels: [Float]
    var active: Bool
    var tint: Color = .live
    var barWidth: CGFloat = 2
    var gap: CGFloat = 2

    /// how long the voice takes from the mic to the far end
    static let travel = 0.3

    @State private var loudness = Loudness()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !active)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                _ = loudness.step(toward: Double(levels.last ?? 0), at: now)
                let pitch = barWidth + gap
                let count = max(1, Int((size.width + gap) / pitch))
                let mid = size.height / 2
                for i in 0..<count {
                    // 0 by the mic, 1 at the far end
                    let x = Double(i) / Double(max(1, count - 1))
                    let level = loudness.value(ago: reduceMotion ? 0 : x * Self.travel, now: now)
                    let v = level == Loudness.floor ? level : level * Self.share(i) * (1 - 0.35 * x)
                    let h = max(barWidth, CGFloat(v) * size.height)
                    let rect = CGRect(x: CGFloat(i) * pitch, y: mid - h / 2, width: barWidth, height: h)
                    g.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(tint.opacity(1 - 0.45 * x)))
                }
            }
        }
        .onChange(of: active) { _, on in if on { loudness.reset() } }
        .accessibilityHidden(true)
    }

    /// a bar's fixed share of the voice, 0.55…1, uneven from bar to bar (the same every time)
    static func share(_ i: Int) -> Double {
        let h = sin(Double(i) * 12.9898 + 4.1) * 43758.5453
        return 0.55 + 0.45 * (h - h.rounded(.down))
    }
}

/// The voice's loudness as the waveform shows it: rising quickly to a louder level, falling back slowly (a voice
/// between syllables doesn't drop to nothing), a little lifted so quiet speech shows. Kept for a moment, so the bars
/// further from the mic can show it later.
final class Loudness {
    /// silence: the bars' least (a flat line of dots)
    static let floor = 0.06
    private var value = 0.0
    private var last: Double?
    /// the last second's values, oldest first
    private var trail: [(t: Double, v: Double)] = []

    func reset() { value = 0; last = nil; trail.removeAll() }

    @discardableResult
    func step(toward target: Double, at now: Double) -> Double {
        let dt = min(0.1, max(0, now - (last ?? now)))
        last = now
        let goal = min(1, 1.3 * pow(max(0, min(1, target)), 0.7))  // ordinary speech near the full height
        let rate = goal > value ? 18.0 : 5.0        // per second: quick up, slower down
        value += (goal - value) * min(1, rate * dt)
        trail.append((now, value))
        if let first = trail.first, now - first.t > 1 { trail.removeAll { now - $0.t > 1 } }
        return max(Self.floor, value)
    }

    /// what it was `ago` seconds before `now` (silence before the first step)
    func value(ago: Double, now: Double) -> Double {
        let at = now - ago
        guard let i = trail.lastIndex(where: { $0.t <= at + 1e-9 }) else { return Self.floor }
        return max(Self.floor, trail[i].v)
    }
}
