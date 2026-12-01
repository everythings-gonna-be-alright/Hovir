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
