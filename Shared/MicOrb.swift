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

            Color.clear
                .frame(width: size, height: size)
                .phaseAnimator([false, true]) { slot, grown in
                    let d = size * (breathing && !pressed && grown ? 1.07 : 1)
                    slot.overlay {
                        // the icon scaled inside the glass, the glass itself resized: they grow together
                        // (a font-size change would cross-fade; a scale outside the glass slid the icon)
                        Image(systemName: listening ? "stop.fill" : "mic.fill")
                            .font(.system(size: size * 0.32, weight: .semibold))
                            // blue mic, red stop: on a solid white face it stands out from the light behind
                            .foregroundStyle(listening ? Color.live : Color.brand)
                            // a plain cross-fade in place (the default symbol "replace" slid the mic down)
                            .contentTransition(.opacity)
                            .animation(.easeInOut(duration: 0.18), value: listening)
                            .scaleEffect(d / size)
                            .frame(width: d, height: d)
                            // a solid white face under interactive glass: high contrast on the coloured light
                            .background(Circle().fill(Color.white))
                            .glass(in: Circle(), tint: nil, interactive: true)
                    }
                } animation: { _ in
                    .easeInOut(duration: 1.3)
                }
                .animation(.smooth(duration: 0.2), value: pressed)
        }
        .contentShape(Circle())
    }
}
