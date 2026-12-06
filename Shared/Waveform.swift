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

/// A finer, smoother voice waveform: many thin bars that glide, newest at the right. The levels arrive in steps
/// (~10 a second); each one is time-stamped as it comes, and every frame the bars read the voice at their own moment
/// in the last `window` seconds, eased between those steps: the wave flows to the left instead of jumping bar by bar.
/// Drawn in one Canvas (one layer, cheap in the keyboard), at the display's rate only while `active`.
struct SmoothWaveform: View {
    var levels: [Float]
    var active: Bool
    var tint: Color = .live
    /// seconds of voice across the width
    var window: Double = 2.4
    var barWidth: CGFloat = 2
    var gap: CGFloat = 2

    @State private var history = WaveHistory()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !active || reduceMotion)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let pitch = barWidth + gap
                let count = max(1, Int((size.width + gap) / pitch))
                let mid = size.height / 2
                for i in 0..<count {
                    // i = 0 at the right edge (now), older to the left
                    let t = now - 0.12 - Double(i) / Double(count) * window
                    let v = reduceMotion ? history.latest(back: i) : history.value(at: t)
                    // a little height even in silence, the rest from the voice (a soft curve: quiet sounds show)
                    let h = max(barWidth, CGFloat(pow(Double(v), 0.8)) * size.height)
                    let x = size.width - CGFloat(i) * pitch - barWidth
                    let rect = CGRect(x: x, y: mid - h / 2, width: barWidth, height: h)
                    // fading out to the left: the newest strongest
                    let fade = 1 - Double(i) / Double(count)
                    g.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2),
                           with: .color(tint.opacity(0.18 + 0.82 * fade * fade)))
                }
            }
        }
        .onChange(of: levels) { _, new in
            if let v = new.last { history.add(v) }
        }
        .onChange(of: active) { _, on in if on { history.reset() } }
        .accessibilityHidden(true)
    }
}

/// The voice's recent levels with the moment each arrived, read back smoothly at any moment.
final class WaveHistory {
    private var samples: [(t: Double, v: Float)] = []
    private static let floor: Float = 0.05

    func add(_ v: Float) {
        let now = Date.timeIntervalSinceReferenceDate
        samples.append((now, max(Self.floor, min(1, v))))
        // a few seconds is all any width shows
        if let first = samples.first, now - first.t > 6 { samples.removeFirst(samples.count / 4) }
    }

    func reset() { samples.removeAll() }

    /// the level at `t`, eased (smoothstep) between the two levels around it; silence before the first
    func value(at t: Double) -> Float {
        guard let last = samples.last else { return Self.floor }
        if t >= last.t { return last.v }
        guard let j = samples.lastIndex(where: { $0.t <= t }) else { return Self.floor }
        let a = samples[j], b = samples[j + 1]
        let u = Float((t - a.t) / max(0.001, b.t - a.t))
        let s = u * u * (3 - 2 * u)
        return a.v + (b.v - a.v) * s
    }

    /// Reduce Motion: plain steps, the `back`th level from the newest
    func latest(back: Int) -> Float {
        let i = samples.count - 1 - back
        return i >= 0 ? samples[i].v : Self.floor
    }
}
