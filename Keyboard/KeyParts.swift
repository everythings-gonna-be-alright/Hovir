import SwiftUI
import UIKit

/// The space bar while dictating: live waveform and elapsed time, side by side (the words themselves go
/// straight into the text, so they aren't repeated here).
/// The space bar between the mic press and the mic delivering sound: "Starting…" with a small spinner; the
/// recording bar (light, timer, waveform) takes its place the moment it's live, which is when to speak.
struct StartingLabel: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.mini)
            Text("Starting…").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Stopped, the words still coming (the last of the speech being decoded and typed): on the space bar and under the
/// voice keyboard's mic, as Starting… is before the mic opens.
struct FinishingLabel: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.mini)
            Text("Finishing…").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A key's face, as a piece of Liquid Glass: its translucent fill over the keyboard's glass, a soft sheen from the
/// top, and a fine rim catching the light, bright along the top edge and fading down the sides (dark: a light
/// edge; light: a white one with a faint shade at the bottom). Drawn flat (a gradient and a stroke), not with
/// glassEffect: a real glass layer per key, thirty-odd of them, cost the keyboard's memory and frames.
struct KeyFace: View {
    let fill: Color
    /// the sheen and rim (off for a key drawn with its own face, such as the mic's)
    var rim = true
    /// a capsule (the voice keyboard's delete key and language) rather than a key's rounded square
    var capsule = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // a corner radius beyond half the height is drawn as a capsule
        let shape = RoundedRectangle(cornerRadius: capsule ? 999 : FullKeyboard.keyRadius, style: .continuous)
        let dark = scheme == .dark
        shape.fill(fill)
            .overlay {
                if rim {
                    // the sheen: the top a touch brighter, as glass lit from above
                    shape.fill(LinearGradient(colors: [.white.opacity(dark ? 0.07 : 0.35), .clear],
                                              startPoint: .top, endPoint: .center))
                    // the rim: light along the top, fading down; a faint shade along the bottom in light mode
                    shape.strokeBorder(LinearGradient(colors: dark
                                                      ? [.white.opacity(0.28), .white.opacity(0.06), .white.opacity(0.02)]
                                                      : [.white.opacity(0.95), .white.opacity(0.4), .black.opacity(0.06)],
                                                      startPoint: .top, endPoint: .bottom),
                                       lineWidth: 0.75)
                }
            }
    }
}

struct RecordingBar: View {
    @ObservedObject var model: KeyboardModel
    let startedAt: Date
    @State private var blink = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// recording's colour, as the mic key's: the app's red (the grey key: grey)
    private var tint: Color { model.micGrey ? .micGreyTint : .live }

    var body: some View {
        HStack(spacing: 8) {
            // a recording light, gently blinking
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .opacity(blink ? 0.35 : 1)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: blink)
                .onAppear { blink = true }
            TimelineView(.periodic(from: startedAt, by: 1)) { ctx in
                let t = max(0, Int(ctx.date.timeIntervalSince(startedAt)))
                Text(String(format: "%d:%02d", t / 60, t % 60))
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
            }
            // the voice: newest on the right, older fading out to the left
            LiveWaveform(levels: model.levels, bars: 22, tint: tint)
                .frame(height: 20)
                .frame(maxWidth: .infinity)
                .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .leading, endPoint: .trailing))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Recording, tap to stop")
    }
}

/// The mic key's face. Idle: blue with a white record dot (the owner's pick over a mic). Pressed: shrinks on a quick spring.
/// Recording: the key turns red (the app's colour for recording) with a white stop, a soft light behind it breathing
/// with the voice. Stopping: back to blue, a soft flash fading in the key; while the last words finish, a waveform
/// whose bars light up in turn.
struct MicKeyFace: View {
    let listening: Bool
    let finishing: Bool
    let pressed: Bool
    /// pressed, the mic not live yet (iOS opening it, ~0.7 s on the first press): the dot fades gently in and out;
    /// the key turns red, with a tap, the moment the mic delivers sound
    var starting = false
    /// the latest input level, 0…1
    let level: CGFloat
    /// Settings › Mic Key Color: a plain key face (grey) instead of blue
    var grey = false
    /// the Liquid Glass key style (not offered in Settings): the glass sheen and rim on its face
    var glass = true
    /// recording's colour: the app's red (the grey key: grey)
    private var recording: Color { grey ? .micGreyTint : .live }
    /// 1 right after recording stops, fading to 0: the flash inside the key
    @State private var flash: Double = 0
    @State private var stops = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: FullKeyboard.keyRadius, style: .continuous) }

    var body: some View {
        let voice = reduceMotion ? 0.3 : min(1, level * 1.6)
        ZStack {
            // one fill a state: blue at rest (a press shows by the key shrinking, not a darker blue), red recording
            shape.fill(listening ? recording
                       : grey ? (pressed ? Color.keyPressed : Color.keyGlass)
                       : Color.mic)
            // recording, as glass: a soft light behind the stop, growing with the voice (inside the key: the bottom
            // row's edge never cuts it); flat keys stay one flat red
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.45), .white.opacity(0)], center: .center,
                                     startRadius: 0, endRadius: 18))
                .frame(width: 36, height: 36)
                .scaleEffect(listening ? 0.75 + 0.6 * voice : 0.3)
                .opacity(listening && glass ? 1 : 0)
                .animation(.easeOut(duration: 0.12), value: voice)
            // the stop only once the finger is off the key and recording goes on (a tap will stop it); under the
            // finger (the press that started it, or holding to talk) still the record dot
            // finishing: a waveform whose bars light up one after another (the symbol's own animation, as iOS
            // animates its symbols): the voice being turned into words
            Image(systemName: listening && !pressed ? "stop.fill" : finishing ? "waveform" : "circle.fill")
                .font(.system(size: listening && !pressed ? 14 : 16, weight: .semibold))
                .foregroundStyle(grey && !listening ? Color.primary : Color.white)
                .contentTransition(.symbolEffect(.replace.downUp))
                .symbolEffect(.variableColor.iterative.reversing, options: .repeat(.continuous),
                              isActive: finishing && !listening && !reduceMotion)
                .symbolEffect(.bounce, value: stops)
                // starting ("getting ready", don't speak yet; the space bar says "Starting…"): the dot fades gently
                // in and out, no outline (a ring pulsing inside the key looked like a stray border)
                .modifier(StartingFade(active: starting && !listening && !reduceMotion))
            // stopping: a soft flash, inside the key's shape
            shape.fill(Color.white.opacity(0.35 * flash))
            // as glass: a sheen from the top and a light rim (the other keys' rim, brighter on the colour)
            if !grey && glass {
                shape.fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
                    .allowsHitTesting(false)
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.12), .white.opacity(0.05)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(shape)
        .scaleEffect(pressed ? 0.86 : 1)
        .animation(.spring(response: 0.16, dampingFraction: 0.55), value: pressed)
        .animation(.smooth(duration: 0.25), value: listening)
        .animation(.easeOut(duration: 0.15), value: starting)
        .onChange(of: listening) { was, now in
            guard was && !now, !reduceMotion else { return }
            stops += 1
            flash = 1
            withAnimation(.easeOut(duration: 0.45)) { flash = 0 }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    @ViewBuilder func noScrollEdgeBlur() -> some View {
        if #available(iOS 26, *) { self.scrollEdgeEffectHidden(true, for: .all) } else { self }
    }
}

struct KeyFrames: PreferenceKey {
    static var defaultValue: [Key: CGRect] = [:]
    static func reduce(value: inout [Key: CGRect], nextValue: () -> [Key: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Apple's key callout: a taller, wider bubble rising from the pressed key, showing the character large.
/// Drawn over the key (the key's own face is the bubble's foot), so it reads as one shape.
struct KeyCallout: View {
    let text: String
    /// the key's long-press letter, small in the popup's corner (nil: none, or already typed)
    var hint: String? = nil
    let keyHeight: CGFloat
    /// the room above the key inside the keyboard (top row: the strip); infinity elsewhere
    var maxBubble: CGFloat = .infinity

    /// The same rounded panel as a held і's choices (AltPanel), with the one letter: just above the key (the top
    /// row: as high as the room allows), slid inward at the screen's edges as the system keyboard does.
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let panelW = AltPanel.width(count: 1, keyWidth: w), panelH = AltPanel.height(keyHeight)
            let top = max(-6 - panelH, -maxBubble)
            let keyMinX = g.frame(in: .global).minX
            let screenW = UIScreen.main.bounds.width
            let margin: CGFloat = 2
            let left = keyMinX + (w - panelW) / 2
            let shift = max(0, margin - left) - max(0, left + panelW - (screenW - margin))
            AltPanel(options: [text], choice: 0, keyWidth: w, keyHeight: keyHeight, hint: hint)
                .fixedSize()
                .position(x: w / 2 + shift, y: top + panelH / 2)
        }
        .allowsHitTesting(false)
    }
}

/// Backspace: one delete on touch-down, then repeats while held, like the system key.
struct DeleteKey: View {
    var width: CGFloat = 48
    var height: CGFloat = 42
    /// capsule on the voice keyboard, key face on the full one
    var capsule = false
    /// no key face, just the icon (the emoji page's bottom bar, like its category icons)
    var plain = false
    /// the Liquid Glass key style (not offered in Settings): the Liquid Glass face (sheen and rim) on its capsule
    var glass = false
    var action: () -> Void
    @State private var timer: Timer?
    @State private var pressed = false

    var body: some View {
        Image(systemName: pressed ? "delete.left.fill" : "delete.left")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: width, height: height)
            .background {
                if plain {
                    Color.clear
                } else if glass {
                    KeyFace(fill: pressed ? Color.keyPressed : Color.keyGlass, capsule: capsule)
                } else {
                    (pressed ? Color.keyPressed : Color.keyGlass).clipShape(.rect(cornerRadius: capsule ? height / 2 : 8.5))
                }
            }
            .opacity(plain && pressed ? 0.5 : 1)  // plain: dims while held instead
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard timer == nil else { return }
                        pressed = true
                        UIDevice.current.playInputClick()
                        action()
                        // 0.45 s before repeating, then ~12 deletes a second
                        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                            timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in action() }
                        }
                    }
                    .onEnded { _ in
                        timer?.invalidate()
                        timer = nil
                        pressed = false
                    }
            )
            .accessibilityLabel("Delete")
            .accessibilityAddTraits(.isButton)
    }
}



/// The mic key's dot while the mic is opening: a slow fade between full and half strength.
private struct StartingFade: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if active {
            PhaseAnimator([1.0, 0.45]) { o in content.opacity(o) } animation: { _ in .easeInOut(duration: 0.45) }
        } else {
            content
        }
    }
}
