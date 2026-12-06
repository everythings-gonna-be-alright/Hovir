import SwiftUI

/// The dictation button, shared by the app and the keyboard: a Liquid Glass orb that turns red while
/// listening, with a halo that follows the mic level.
struct MicOrb: View {
    var listening: Bool
    var busy = false
    /// busy with the words just spoken (the keyboard finishing a message, rewriting): a waveform whose bars light up
    /// in turn in place of the mic (as the full keyboard's mic key), so it's clear something is still happening
    var working = false
    var level: Float = 0
    var size: CGFloat = OrbSize.app
    /// breathe (grow and shrink slowly) while waiting to be tapped: the app's main button, not the keyboard's
    var pulse = false
    /// recording drawn the newer way (the keyboard): the face itself turns red with a white stop, a soft red light
    /// behind it swells with the voice and slow ripples leave it, in place of the pale halo ring
    var glowRecording = false
    /// drawn flat, as the keyboard's keys: one colour a face, no rim or shadow
    var flat = false
    /// touch and hold (while not listening): something else than a tap (the app: a voice memo); nil: none
    var onHold: (() -> Void)? = nil
    var action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var breathing: Bool { pulse && !listening && !busy && !reduceMotion }
    /// the hold's bookkeeping, in a plain object: changing it on every press must not redraw the orb mid-press
    @State private var hold = HoldTracker()
    /// a hold fired (its haptic)
    @State private var holds = 0

    var body: some View {
        Button {
            if hold.held { hold.held = false; return }
            action()
        } label: { EmptyView() }
            // the hold is timed from the button's own press (no second gesture on it: one slowed the tap); with
            // nothing to hold for, the style has no press callback at all
            .buttonStyle(OrbStyle(listening: listening, busy: busy, working: working && !listening, animate: !reduceMotion,
                                  level: level, size: size, breathing: breathing, glow: glowRecording, flat: flat,
                                  pressed: onHold == nil || listening ? nil : { down in pressChanged(down) }))
            .disabled(busy)
            .sensoryFeedback(.impact(weight: .medium), trigger: listening)
            .sensoryFeedback(.impact(weight: .heavy), trigger: holds)
            .accessibilityLabel((listening ? "Stop dictation" : "Start dictation").localized)
            .accessibilityHint(onHold != nil && !listening ? "Touch and hold to record a voice memo".localized : "")
            // only where a hold does something (the app's main button with Recordings on), not on the keyboard
            .accessibilityActions {
                if let onHold, !listening { Button("Record Voice Memo", action: onHold) }
            }
    }

    private func pressChanged(_ down: Bool) {
        hold.timer?.cancel()
        guard down, let onHold else { return }
        hold.held = false
        let tracker = hold
        tracker.timer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.45))
            guard !Task.isCancelled else { return }
            tracker.held = true
            holds += 1
            onHold()
        }
    }
}

/// MicOrb's hold, not observed: the timer and whether the press became a hold.
@MainActor
private final class HoldTracker {
    var held = false
    var timer: Task<Void, Never>?
}

/// Draws the orb: a white disc and its icon as one flat layer, scaled as a whole while it breathes (smooth: no
/// glass to re-render). Holds still while pressed.
private struct OrbStyle: ButtonStyle {
    let listening: Bool
    let busy: Bool
    let working: Bool
    let animate: Bool
    let level: Float
    let size: CGFloat
    let breathing: Bool
    var glow = false
    var flat = false

    /// the finger down / up (MicOrb times a hold from it)
    var pressed: ((Bool) -> Void)? = nil

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let report = self.pressed
        ZStack {
            if glow {
                RecordingLight(level: level, size: size, on: listening, animate: animate)
                    // drawn wider than the button, laid out as the button: the waveforms beside it stay close
                    .frame(width: size, height: size)
            } else {
                Circle()
                    .fill(Color.live.opacity(0.22))
                    .frame(width: size, height: size)
                    .scaleEffect(listening ? 1.08 + CGFloat(min(level, 1)) * 0.45 : 1)
                    .opacity(listening ? 1 : 0)
                    .animation(.smooth(duration: 0.15), value: level)
                    .animation(.smooth, value: listening)
            }

            // The pulse runs on its own clock (not a phase animator, whose slow animation also smeared the
            // mic -> stop swap over a second), at the display's rate; the icon swap has its own short animation.
            // The face is a white disc and its icon flattened into one layer (no Liquid Glass on it: glass draws
            // its content in a layer of its own, so a scaled orb slid its icon, and resizing the glass every frame
            // re-rendered its blur and stuttered). One flat layer scales smoothly as a whole.
            TimelineView(.animation(paused: !breathing || pressed)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let grow = breathing && !pressed ? 0.035 * (1 - cos(t * 2 * .pi / 2.6)) : 0
                let red = glow && listening
                Image(systemName: listening ? "stop.fill" : working ? "waveform" : "mic.fill")
                    .font(.system(size: size * (glow && listening ? 0.28 : 0.32), weight: .semibold))
                    .symbolEffect(.variableColor.iterative.reversing, options: .repeat(.continuous), isActive: working && animate)
                    // blue mic, red stop: on a solid white face it stands out from the light behind
                    .foregroundStyle(listening ? (glow ? Color.white : Color.live) : Color.brand)
                    // the old icon fades out in place, the new one rises in: no downward slide
                    .contentTransition(.symbolEffect(.replace.offUp))
                    .animation(.snappy(duration: 0.25), value: listening)
                    .animation(.snappy(duration: 0.25), value: working)
                    .frame(width: size, height: size)
                    .background {
                        Circle().fill(Color.white)
                            // a glass-like rim: a fine light edge over a soft shadow (flat: neither)
                            .overlay(Circle().strokeBorder(
                                LinearGradient(colors: [.white, .black.opacity(flat ? 0 : 0.08)], startPoint: .top, endPoint: .bottom),
                                lineWidth: flat ? 0 : 1))
                            .shadow(color: .black.opacity(flat ? 0 : 0.12), radius: 10, y: 4)
                            // recording (glow): the face turns red, lit from above like glass, with a fine rim
                            .overlay {
                                if glow { RedFace(flat: flat).opacity(red ? 1 : 0) }
                            }
                            .animation(.smooth(duration: 0.3), value: red)
                    }
                    .compositingGroup()
                    .scaleEffect(1 + grow)
                    // the face itself answers the voice, a little
                    .scaleEffect(red ? 1 + 0.06 * CGFloat(min(max(level, 0), 1)) : 1)
                    .animation(.smooth(duration: 0.15), value: level)
                    .animation(.spring(response: 0.35, dampingFraction: 0.6), value: red)
            }
            .frame(width: size * 1.07, height: size * 1.07)
            .animation(.smooth(duration: 0.25), value: breathing)
            .animation(.smooth(duration: 0.2), value: pressed)
        }
        .contentShape(Circle())
        .onChange(of: pressed) { _, down in report?(down) }
    }
}

/// The recording face (glow): Hovir's red, a touch lighter at the top (no glossy highlight: that's the old gel
/// look), and a fine rim catching the light, as the full keyboard's keys
private struct RedFace: View {
    /// one flat red, no rim or shadow (the keyboard's flat keys)
    var flat = false

    var body: some View {
        if flat { Circle().fill(Color.live) } else { lit }
    }

    private var lit: some View {
        Circle()
            .fill(LinearGradient(colors: [Color(red: 1.0, green: 0.40, blue: 0.36), Color(red: 0.92, green: 0.20, blue: 0.20)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.0)], startPoint: .top, endPoint: .center),
                lineWidth: 1))
            .shadow(color: Color.live.opacity(0.4), radius: 12, y: 3)
    }
}

/// Behind the recording face (glow): a soft red light swelling with the voice (no edge), and slow ripples of light
/// leaving the button, so it's plain the mic is open even in silence. Still with Reduce Motion: the light only.
private struct RecordingLight: View {
    let level: Float
    let size: CGFloat
    let on: Bool
    let animate: Bool

    var body: some View {
        let v = CGFloat(min(max(level, 0), 1))
        ZStack {
            TimelineView(.animation(paused: !on || !animate)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<2, id: \.self) { i in
                        let p = CGFloat((t / 2.6 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1))
                        Circle()
                            .fill(Color.live.opacity(0.22))
                            .frame(width: size, height: size)
                            .scaleEffect(1 + 0.6 * p)
                            .opacity(Double(1 - p) * (1 - Double(p)))
                            .blur(radius: 2 + 6 * p)
                    }
                }
            }
            .opacity(on && animate ? 1 : 0)
            Circle()
                .fill(RadialGradient(colors: [Color.live.opacity(0.6), Color.live.opacity(0.2), Color.live.opacity(0)],
                                     center: .center, startRadius: size * 0.3, endRadius: size * 0.85))
                .frame(width: size * 1.7, height: size * 1.7)
                .scaleEffect(0.85 + 0.35 * v)
                .opacity(on ? 0.5 + 0.5 * Double(v) : 0)
                .animation(.smooth(duration: 0.18), value: level)
        }
        .animation(.smooth(duration: 0.35), value: on)
        .allowsHitTesting(false)
    }
}
