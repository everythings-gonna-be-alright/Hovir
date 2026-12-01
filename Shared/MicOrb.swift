import SwiftUI

/// The dictation button, shared by the app and the keyboard: a Liquid Glass orb that turns red while
/// listening, with a halo that follows the mic level.
struct MicOrb: View {
    var listening: Bool
    var busy = false
    var level: Float = 0
    var size: CGFloat = OrbSize.app
    /// breathe (grow and shrink slowly) while waiting to be tapped: the app's main button, not the keyboard's
    var pulse = false
    var action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var breathing: Bool { pulse && !listening && !busy && !reduceMotion }

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(OrbStyle(listening: listening, busy: busy, level: level, size: size, breathing: breathing))
            .disabled(busy)
            .sensoryFeedback(.impact(weight: .medium), trigger: listening)
            .accessibilityLabel((listening ? "Stop dictation" : "Start dictation").localized)
    }
}

/// Draws the orb. Breathing changes its real size (circle and icon together), not a scale transform:
/// Liquid Glass renders its content in a layer of its own, and a scaled orb slid its icon sideways.
/// Holds still while pressed.
private struct OrbStyle: ButtonStyle {
    let listening: Bool
    let busy: Bool
    let level: Float
    let size: CGFloat
    let breathing: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        ZStack {
            Circle()
                .fill(Color.live.opacity(0.22))
                .frame(width: size, height: size)
                .scaleEffect(listening ? 1.08 + CGFloat(min(level, 1)) * 0.45 : 1)
                .opacity(listening ? 1 : 0)
                .animation(.smooth(duration: 0.15), value: level)
                .animation(.smooth, value: listening)

            // The pulse runs on its own clock (not a phase animator, whose slow animation also smeared the
            // mic -> stop swap over a second); the icon swap has its own short animation.
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !breathing || pressed)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let grow = breathing && !pressed ? 0.035 * (1 - cos(t * 2 * .pi / 2.6)) : 0
                let d = size * (1 + grow)
                // the icon scaled inside the glass, the glass itself resized: they grow together
                // (a font-size change would cross-fade; a scale outside the glass slid the icon)
                Image(systemName: listening ? "stop.fill" : "mic.fill")
                    .font(.system(size: size * 0.32, weight: .semibold))
                    // blue mic, red stop: on a solid white face it stands out from the light behind
                    .foregroundStyle(listening ? Color.live : Color.brand)
                    // the old icon fades out in place, the new one rises in: no downward slide
                    .contentTransition(.symbolEffect(.replace.offUp))
                    .animation(.snappy(duration: 0.25), value: listening)
                    .scaleEffect(d / size)
                    .frame(width: d, height: d)
                    // a solid white face under interactive glass: high contrast on the coloured light
                    .background(Circle().fill(Color.white))
                    .glass(in: Circle(), tint: nil, interactive: true)
            }
            .frame(width: size * 1.07, height: size * 1.07)
            .animation(.smooth(duration: 0.25), value: breathing)
            .animation(.smooth(duration: 0.2), value: pressed)
        }
        .contentShape(Circle())
    }
}
