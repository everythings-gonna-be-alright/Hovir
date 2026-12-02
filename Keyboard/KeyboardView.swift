import SwiftUI
import UIKit

/// The keyboard in one of two layouts (Settings in the app): Voice Only, one big tap-to-speak button; or Full,
/// a typing keyboard laid out like Apple's with a mic key beside the space bar. Dictation never translates here.
struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    static var voiceHeight: CGFloat { 150 * scale }
    static var fullHeight: CGFloat { FullKeyboard.height }
    /// 1 in portrait; 0.88 in landscape (the keyboard 12% smaller there). Set by the controller on layout.
    static var scale: CGFloat = 1
    static var landscape: Bool { scale < 1 }

    var body: some View {
        Group {
            switch model.layout {
            case .voice: VoiceKeyboard(model: model)
            case .full: FullKeyboard(model: model)
            }
        }
        .ignoresSafeArea()  // see KeyboardViewController: the box, not whatever insets iOS reports this time
        // Keys end exactly at the view's bottom. The system keyboard's bottom row reaches 4 pt lower, but iOS
        // clips a keyboard extension's window there from outside the process (unclipping our views and
        // offsetting was tried: the row is cut at the same line), so this is as low as an extension can draw.
    }
}

/// Status line text for both layouts.
private func statusText(_ model: KeyboardModel) -> String {
    // pressed, the engine still starting: already "Listening…" (it catches up in a moment)
    if model.micPending && model.phase != .listening && model.hasFullAccess { return "Listening…".localized }
    return switch model.phase {
    case .noAccess: "Turn on Allow Full Access in Settings › Hovir".localized
    case .off:
        // in-keyboard mic failed: say why (experimental path), then the app fallback
        if case .failed(let why) = model.webState { String(format: "%@ · tap to use the app".localized, why) } else { "Tap to start Hovir".localized }
    case .ready: model.webState == .loading && !model.shared.alive ? "Getting ready…".localized : model.shared.error ?? "Tap and speak".localized
    case .listening: model.partial.isEmpty ? "Listening…".localized : model.partial
    case .finishing: "…"
    }
}

// MARK: - voice only

/// One big mic, the live words under it; a globe only where the system bar doesn't have one.
struct VoiceKeyboard: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 16) {
                // recording is shown from the press (showsRecording), not when the engine confirms it ~0.5 s later:
                // the button reacts at once, like the full layout's mic key
                LiveWaveform(levels: model.levels, bars: 14, tint: .mic)
                    .scaleEffect(x: -1)
                    .frame(width: 84, height: 26)
                    .opacity(model.showsRecording ? 1 : 0)
                MicOrb(listening: model.showsRecording, busy: model.finishing && !model.showsRecording, level: model.level,
                       size: OrbSize.keyboard, action: model.micTapped)
                    .disabled(!model.hasFullAccess)
                    // the mic starts opening at touch-down; the tap itself (on lift) starts dictating
                    .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in model.micTouchDown() })
                LiveWaveform(levels: model.levels, bars: 14, tint: .mic)
                    .frame(width: 84, height: 26)
                    .opacity(model.showsRecording ? 1 : 0)
            }
            .opacity(model.hasFullAccess ? 1 : 0.4)
            .animation(.smooth(duration: 0.2), value: model.showsRecording)

            StatusLine(model: model)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) {
            // language badge level with the delete key (a globe first, where the system bar has none)
            HStack(spacing: 4) {
                if model.needsGlobe {
                    Button(action: model.nextKeyboard) {
                        Image(systemName: "globe")
                            .font(.system(size: 20))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 40)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next keyboard")
                }
                VoiceLanguageTag()
            }
            .frame(height: 40)
            .padding(.leading, model.needsGlobe ? 4 : 10)
            .padding(.bottom, 10)
        }
        .overlay(alignment: .bottomTrailing) {
            DeleteKey(width: 52, height: 40, capsule: true, action: model.backspace)
                .padding(10)
        }
    }
}

/// The language this keyboard dictates in: its one language, or both for Hovir Multilang (detected as you speak).
struct VoiceLanguageTag: View {
    var body: some View {
        let (code, name) = switch keyboardFixedLanguage {
        case "uk": ("UA", "Українська")
        case "en": ("EN", "English")
        default: ("EN · UA", "English · Українська")
        }
        // the delete key's size, but an outline with no fill: a label, not a key
        Text(verbatim: code)
            .font(.system(size: 14, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 40)
            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1))
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(String(format: "Dictation language: %@".localized, name))
    }
}

struct StatusLine: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        let text = statusText(model)
        Text(text)
            .font(.system(size: 15, weight: model.listening ? .medium : .regular))
            .foregroundStyle(model.listening ? .primary : .secondary)
            .lineLimit(1)
            .truncationMode(.head)  // newest words stay visible
            .padding(.horizontal, 16)
            .contentTransition(.opacity)
            .animation(.smooth(duration: 0.15), value: text)
    }
}

extension Color {
    /// iOS 26 key face: translucent white over the keyboard's glass (lighter while pressed)
    /// the emoji search field: more see-through than a key, as on Apple's emoji keyboard
    static let searchField = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 0, alpha: 0.06) })
    static let keyGlass = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.18) : UIColor(white: 1, alpha: 0.5) })
    static let keyPressed = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.32) : UIColor(white: 1, alpha: 0.85) })
    /// the callout bubble: opaque, like the system's
    static let calloutFace = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 0.42, alpha: 1) : .white })
    /// suggestion-strip dividers: as faint as the system's (dark: 49 on a 32 background, measured)
    static let stripDivider = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.075) : UIColor(white: 0, alpha: 0.08) })
    /// the dictation key: the system blue (pressed: a shade darker), so it stands apart from the letters
    static let mic = Color(uiColor: .systemBlue)
    /// the grey mic key's colour while recording (stop square, ring, the space bar's waveform)
    static let micGreyTint = Color(uiColor: .systemGray)
    static let micPressed = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.00, green: 0.44, blue: 0.85, alpha: 1) : UIColor(red: 0.00, green: 0.38, blue: 0.80, alpha: 1) })
}

/// VoiceOver's "Switch to …" on the space bar, only where there's something to switch to.
struct LanguageSwitchAction: ViewModifier {
    let typingLang: String
    let action: () -> Void
    func body(content: Content) -> some View {
        if keyboardFixedLanguage == nil {
            content.accessibilityAction(named: Text(typingLang == "uk" ? "Switch to English" : "Switch to Ukrainian"), action)
        } else {
            content
        }
    }
}
