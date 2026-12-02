import SwiftUI
import UIKit

/// The space bar while dictating: live waveform and elapsed time, side by side (the words themselves go
/// straight into the text, so they aren't repeated here).
struct RecordingBar: View {
    @ObservedObject var model: KeyboardModel
    let startedAt: Date
    @State private var blink = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var tint: Color { model.micGrey ? .micGreyTint : .mic }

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

/// The mic key's face. Idle: blue with a white mic. Pressed: shrinks on a quick spring. Recording: inverted,
/// a white face with a blue stop square and a blue ring that breathes with the voice. Stopping: everything inside
/// the key: the white face shrinks back into the blue, a soft flash fades in it, and the mic bounces; "…" pulses
/// while the last words finish.
struct MicKeyFace: View {
    let listening: Bool
    let finishing: Bool
    let pressed: Bool
    /// the latest input level, 0…1
    let level: CGFloat
    /// Settings › Mic Key Color: a plain key face (grey) instead of blue
    var grey = false
    private var tint: Color { grey ? .micGreyTint : .mic }
    /// 1 right after recording stops, fading to 0: the flash inside the key
    @State private var flash: Double = 0
    @State private var stops = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: FullKeyboard.keyRadius, style: .continuous) }

    var body: some View {
        let voice = min(1, level * 1.6)
        ZStack {
            shape.fill(grey ? (pressed && !listening ? Color.keyPressed : Color.keyGlass)
                            : (pressed && !listening ? Color.micPressed : Color.mic))
            // recording: the white face grows out of the blue key
            shape.fill(Color.white)
                .scaleEffect(listening ? 1 : 0.2)
                .opacity(listening ? 1 : 0)
            Image(systemName: listening ? "stop.fill" : finishing ? "ellipsis" : "circle.fill")
                .font(.system(size: listening ? 15 : 16, weight: .semibold))
                .foregroundStyle(listening ? tint : grey ? Color.primary : Color.white)
                .contentTransition(.symbolEffect(.replace.downUp))
                .symbolEffect(.variableColor.iterative, isActive: finishing && !reduceMotion)
                .symbolEffect(.bounce, value: stops)
            // stopping: a soft flash, inside the key's shape
            shape.fill(Color.white.opacity(0.35 * flash))
        }
        .clipShape(shape)
        // recording: a ring that breathes with the voice
        .background {
            if listening {
                shape.fill(tint.opacity(0.35))
                    .scaleEffect(reduceMotion ? 1.12 : 1.06 + 0.22 * voice)
                    .animation(.easeOut(duration: 0.12), value: voice)
            }
        }
        .scaleEffect(pressed ? 0.86 : 1)
        .animation(.spring(response: 0.16, dampingFraction: 0.55), value: pressed)
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: listening)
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
    /// the key's long-press letter, small in the bubble's top-right corner (nil: none, or already typed)
    var hint: String? = nil
    let keyHeight: CGFloat
    /// the tallest the bubble may be (top row: the room above it inside the keyboard)
    var maxBubble: CGFloat = .infinity

    var body: some View {
        GeometryReader { g in
            // as tall as fits above the top row inside the keyboard (strip + the 8 pt margin above the rows)
            let w = g.size.width, bubbleW = w + 32
            let bubbleH = min(keyHeight * 1.4, maxBubble)
            // edge keys: slide the bubble inward so it stays on screen (as the system keyboard does)
            let keyMinX = g.frame(in: .global).minX
            let screenW = g.frame(in: .global).maxX + (UIScreen.main.bounds.width - g.frame(in: .global).maxX)
            let margin: CGFloat = 2
            let overLeft = max(0, margin - (keyMinX - (bubbleW - w) / 2))
            let overRight = max(0, (keyMinX + w + (bubbleW - w) / 2) - (screenW - margin))
            let shift = overLeft - overRight
            ZStack(alignment: .top) {
                CalloutShape(keyWidth: w, keyLeft: (bubbleW - w) / 2 - shift, bubbleWidth: bubbleW,
                             bubbleHeight: bubbleH, keyHeight: keyHeight)
                    .fill(Color.calloutFace)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                Text(text)
                    .font(.system(size: min(42, bubbleH * 0.8)))
                    .foregroundStyle(.primary)
                    .frame(width: bubbleW, height: bubbleH)
                    .overlay(alignment: .topTrailing) {
                        if let hint {
                            Text(hint)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.top, 3)
                                .padding(.trailing, 6)
                        }
                    }
            }
            .frame(width: bubbleW, height: bubbleH + keyHeight)
            .position(x: w / 2 + shift, y: g.size.height - (bubbleH + keyHeight) / 2)
        }
        .allowsHitTesting(false)
    }
}

/// Bubble on top, narrowing into the key below (the iPhone callout silhouette). keyLeft: where the key sits
/// under the bubble (centred, or off-centre for edge keys whose bubble slid inward).
struct CalloutShape: Shape {
    let keyWidth: CGFloat, keyLeft: CGFloat, bubbleWidth: CGFloat, bubbleHeight: CGFloat, keyHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 10, kr: CGFloat = 8.5
        let kl = keyLeft, kR = keyLeft + keyWidth, bh = bubbleHeight, bottom = bubbleHeight + keyHeight
        var p = Path()
        p.addRoundedRect(in: CGRect(x: 0, y: 0, width: bubbleWidth, height: bh), cornerSize: CGSize(width: r, height: r))
        // neck + key
        var k = Path()
        k.move(to: CGPoint(x: min(kl, 0), y: bh - r))
        k.addCurve(to: CGPoint(x: kl, y: bh + 10), control1: CGPoint(x: min(kl, 0), y: bh + 2), control2: CGPoint(x: kl, y: bh + 2))
        k.addLine(to: CGPoint(x: kl, y: bottom - kr))
        k.addQuadCurve(to: CGPoint(x: kl + kr, y: bottom), control: CGPoint(x: kl, y: bottom))
        k.addLine(to: CGPoint(x: kR - kr, y: bottom))
        k.addQuadCurve(to: CGPoint(x: kR, y: bottom - kr), control: CGPoint(x: kR, y: bottom))
        k.addLine(to: CGPoint(x: kR, y: bh + 10))
        let right = max(kR, bubbleWidth)
        k.addCurve(to: CGPoint(x: right, y: bh - r), control1: CGPoint(x: kR, y: bh + 2), control2: CGPoint(x: right, y: bh + 2))
        k.closeSubpath()
        // one outline: two subpaths drawn in opposite directions cancelled where they overlapped
        return p.union(k)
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
    var action: () -> Void
    @State private var timer: Timer?
    @State private var pressed = false

    var body: some View {
        Image(systemName: pressed ? "delete.left.fill" : "delete.left")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: width, height: height)
            .background(plain ? Color.clear : pressed ? Color.keyPressed : Color.keyGlass,
                        in: .rect(cornerRadius: capsule ? height / 2 : 8.5))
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
