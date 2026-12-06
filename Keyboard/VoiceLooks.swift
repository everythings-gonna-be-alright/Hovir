#if DEBUG
import SwiftUI

/// Design studies for the voice-only keyboard (Debug builds only, not offered to anyone): three looks drawn beside
/// the current one, to compare on screen before one is built properly. Picked by the app's HOVIR_KB_LOOK (a file in
/// the App Group, read as the keyboard appears). Each keeps the keyboard's height and its three things: the mic,
/// the dictation language, delete.
///
/// - glow: the app's main screen in the keyboard: its blue light rising behind the white mic, swelling with the voice
/// - capsule: one Liquid Glass bar: the language, the live waveform (or "Tap and speak"), the mic at its end; the
///   whole bar is the button
/// - words: words first: what's being said, large, as the main screen's headline; the mic below with the voice
///   drawn around it
enum VoiceLook: String { case glow, capsule, words }

struct VoiceLookView: View {
    @ObservedObject var model: KeyboardModel
    let look: VoiceLook

    var body: some View {
        switch look {
        case .glow: GlowLook(model: model)
        case .capsule: CapsuleLook(model: model)
        case .words: WordsLook(model: model)
        }
    }
}

// MARK: - shared parts

private extension KeyboardModel {
    var recording: Bool { showsRecording }
    var working: Bool { (finishing && !showsRecording) || rewriting }
    /// the line a look shows: the live words, or what's happening
    var line: String {
        if showsRecording { return partial.isEmpty ? "Listening…".localized : partial }
        if working { return "Finishing…".localized }
        return "Tap and speak".localized
    }
    var voice: CGFloat { CGFloat(min(1, (levels.last ?? 0) * 1.6)) }
}

/// The language as a small glass capsule (MULTI, EN, UK…)
private struct GlassLanguage: View {
    var body: some View {
        let code = keyboardFixedLanguage.map { Bridge.shortName($0) } ?? "MULTI"
        Text(verbatim: code)
            .font(.system(size: 13, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 40)
            .glass(in: Capsule())
    }
}

/// Delete as a glass circle
private struct GlassDelete: View {
    let action: () -> Void
    var body: some View {
        DeleteKey(width: 52, height: 40, plain: true, action: action)
            .glass(in: Capsule())
    }
}

/// The main screen's light around the mic: its deep blue wide, its lighter core close (ButtonLight's rest colours),
/// fading out well inside the keyboard's edges (a light cut by the keyboard's bottom looked like a band)
private struct RisingLight: View {
    /// 0…1: how strongly it shines (the voice while recording)
    let strength: CGFloat
    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.05, green: 0.30, blue: 0.85).opacity(0.75), Color(red: 0.05, green: 0.30, blue: 0.85).opacity(0.25), .clear],
                           center: .center, startRadius: 0, endRadius: 150)
                .frame(width: 300, height: 300)
            RadialGradient(colors: [Color(red: 0.35, green: 0.68, blue: 1.0).opacity(0.6), .clear],
                           center: .center, startRadius: 0, endRadius: 70)
                .frame(width: 140, height: 140)
        }
        .scaleEffect(x: 1.6, y: 0.5)  // wide and low, as the main screen's
        .opacity(0.55 + 0.45 * strength)
        .scaleEffect(1 + 0.18 * strength)
        .allowsHitTesting(false)
    }
}

// MARK: - A: glow

private struct GlowLook: View {
    @ObservedObject var model: KeyboardModel
    @State private var breathe = false

    var body: some View {
        ZStack {
            VStack(spacing: 8) {
                Text(model.line)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(model.recording ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .padding(.horizontal, 120)
                    .contentTransition(.opacity)
                MicOrb(listening: model.recording, busy: model.working, working: model.working,
                       level: model.level, size: 76) { model.micTapped() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RisingLight(strength: model.recording ? model.voice : (breathe ? 0.35 : 0.1))
                .animation(model.recording ? .easeOut(duration: 0.12) : .easeInOut(duration: 2.6).repeatForever(), value: model.recording ? model.voice : (breathe ? 1 : 0))
                .offset(y: 12)  // behind the mic (under the line above it)
                .onAppear { breathe = true }
        }
        .overlay(alignment: .bottomLeading) { GlassLanguage().padding(10) }
        .overlay(alignment: .bottomTrailing) { GlassDelete(action: model.backspace).padding(10) }
    }
}

// MARK: - B: capsule

private struct CapsuleLook: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                // the whole bar is the button: tap anywhere on it to speak, again to stop
                Button { model.micTapped() } label: {
                    HStack(spacing: 12) {
                        Text(verbatim: keyboardFixedLanguage.map { Bridge.shortName($0) } ?? "MULTI")
                            .font(.system(size: 12, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 18)
                        ZStack {
                            LiveWaveform(levels: model.levels, bars: 26, tint: .live)
                                .frame(height: 26)
                                .opacity(model.recording ? 1 : 0)
                            Text(model.line)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.secondary)
                                .opacity(model.recording ? 0 : 1)
                        }
                        .frame(maxWidth: .infinity)
                        // the mic at the bar's end: blue at rest, red with a stop while recording
                        Image(systemName: model.recording ? "stop.fill" : model.working ? "waveform" : "mic.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.variableColor.iterative.reversing, options: .repeat(.continuous), isActive: model.working)
                            .frame(width: 52, height: 52)
                            .background((model.recording ? Color.live : Color.brand).gradient, in: .circle)
                            .padding(6)
                    }
                    .frame(height: 64)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glass(in: Capsule(), interactive: true)
                DeleteKey(width: 52, height: 52, plain: true, action: model.backspace)
                    .glass(in: Circle())
            }
            .padding(.horizontal, 12)
        }
        .animation(.smooth(duration: 0.25), value: model.recording)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - C: words

private struct WordsLook: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // the headline: what's being said, or the main screen's invitation
            Text(model.recording ? model.line : model.working ? model.line : "Say something.".localized)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(model.recording ? .primary : .secondary)
                .lineLimit(2)
                .truncationMode(.head)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .contentTransition(.opacity)
            Spacer(minLength: 0)
            HStack {
                GlassLanguage()
                Spacer()
                ZStack {
                    VoiceRing(levels: model.levels, on: model.recording)
                        .frame(width: 84, height: 84)
                    MicOrb(listening: model.recording, busy: model.working, working: model.working,
                           level: 0, size: 58) { model.micTapped() }
                }
                Spacer()
                GlassDelete(action: model.backspace)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
        .animation(.smooth(duration: 0.2), value: model.line)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The voice drawn around the mic: short bars on a circle, the newest at the top going round
private struct VoiceRing: View {
    let levels: [Float]
    let on: Bool
    private let count = 40

    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2
            ZStack {
                ForEach(0..<count, id: \.self) { i in
                    let v = i < levels.count ? CGFloat(levels[levels.count - 1 - i]) : 0
                    Capsule()
                        .fill(Color.live.opacity(on ? 0.35 + 0.65 * Double(v) : 0))
                        .frame(width: 2.5, height: 3 + 9 * min(1, v * 1.6))
                        .offset(y: -r + 6)
                        .rotationEffect(.degrees(Double(i) / Double(count) * 360))
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .animation(.easeOut(duration: 0.1), value: levels.last)
        .allowsHitTesting(false)
    }
}
#endif
