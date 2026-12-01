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
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.live.opacity(0.22))
                    .frame(width: size, height: size)
                    .scaleEffect(listening ? 1.08 + CGFloat(min(level, 1)) * 0.45 : 1)
                    .opacity(listening ? 1 : 0)
                    .animation(.smooth(duration: 0.15), value: level)
                    .animation(.smooth, value: listening)

                Image(systemName: busy ? "ellipsis" : listening ? "stop.fill" : "mic.fill")
                    .font(.system(size: size * 0.32, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.variableColor.iterative, isActive: busy)
                    .frame(width: size, height: size)
                    // translucent tinted Liquid Glass (light and the aura show through), not a solid disc
                    .glass(in: Circle(), tint: (listening ? Color.live : Color.brand).opacity(0.7), interactive: true)
            }
        }
        .buttonStyle(OrbButtonStyle(breathing: breathing))
        .disabled(busy)
        .sensoryFeedback(.impact(weight: .medium), trigger: listening)
        .accessibilityLabel((listening ? "Stop dictation" : "Start dictation").localized)
    }
}

/// Plain button that breathes (the whole orb, icon included, as one piece) and holds still while pressed.
private struct OrbButtonStyle: ButtonStyle {
    let breathing: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .phaseAnimator([false, true]) { orb, grown in
                orb.scaleEffect(breathing && !pressed && grown ? 1.07 : 1)
            } animation: { _ in
                .easeInOut(duration: 1.3)
            }
            .animation(.smooth(duration: 0.2), value: pressed)
    }
}
