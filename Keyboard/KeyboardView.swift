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
            case .voice:
                #if DEBUG
                if let look = KeyboardModel.voiceLook { VoiceLookView(model: model, look: look) } else { VoiceKeyboard(model: model) }
                #else
                VoiceKeyboard(model: model)
                #endif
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
    case .noAccess: model.accessReset ? "Full Access was reset: turn it off and on in Settings › Hovir".localized
                                      : "Allow Full Access in Settings › Hovir".localized
    case .off:
        // in-keyboard mic failed: say why (experimental path), then the app fallback
        if case .failed(let why) = model.webState { String(format: "%@ · tap to use the app".localized, why) } else { "Tap to start Hovir".localized }
    case .ready: model.webState == .loading && !model.shared.alive ? "Getting ready…".localized : model.shared.error ?? "Tap and speak".localized
    case .listening: model.partial.isEmpty ? "Listening…".localized : model.partial
    case .finishing: "Finishing…".localized
    }
}

// MARK: - voice only

/// One big mic, the live words under it; a globe only where the system bar doesn't have one.
struct VoiceKeyboard: View {
    @ObservedObject var model: KeyboardModel
    /// held after a dictated message: ↺ Again (left) and ✦ Rewrite (right) beside the mic, picked by sliding
    @State private var redoMenu = false
    @State private var redoChoice: Int?
    @State private var redoFromHere = false
    @State private var redoTimer: Timer?
    @State private var touching = false
    /// the hold opened the menu: the button's tap on lift is not a tap
    @State private var swallowTap = false
    private static let hold: TimeInterval = 0.3
    /// each side of the mic: wide, most of the room beside it (two of them + the 84 pt mic fit a 375 pt screen)
    static let waveWidth: CGFloat = 128
    /// the language tag's and delete key's distance from the keyboard's sides (its corners are well rounded)
    static let corner: CGFloat = 18

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                // recording is shown from the press (showsRecording), not when the engine confirms it ~0.5 s later:
                // the button reacts at once, like the full layout's mic key
                side(0)
                MicOrb(listening: model.showsRecording, busy: (model.finishing && !model.showsRecording) || model.rewriting,
                       working: (model.finishing && !model.showsRecording) || model.rewriting,
                       level: model.level, size: OrbSize.keyboard, glowRecording: true, flat: !model.glassKeys) {
                    if swallowTap { swallowTap = false; return }
                    model.micTapped()
                }
                    .disabled(!model.hasFullAccess)
                    // the mic starts opening at touch-down; the tap itself (on lift) starts dictating. Held after a
                    // dictated message: the redo menu instead, slid onto (as the full layout's mic key)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                if !touching { touchDown() }
                                guard redoMenu else { return }
                                let choice: Int? = v.translation.width < -24 ? 0
                                    : (v.translation.width > 24 && model.canRewrite ? 1 : nil)
                                if choice != redoChoice {
                                    redoChoice = choice
                                    if choice != nil { model.gestureHaptic() }
                                }
                            }
                            .onEnded { _ in touchUp() }
                    )
                side(1)
            }
            // the voice: one waveform across the row, passing under the mic, tallest at the middle and going out both
            // ways; sharp out at the sides, melting into a blur as it nears the button
            .background {
                ZStack {
                    voiceWave
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.27),
                                                     .init(color: .clear, location: 0.38), .init(color: .clear, location: 0.62),
                                                     .init(color: .black, location: 0.73), .init(color: .black, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                    voiceWave
                        .blur(radius: 5)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: .black, location: 0.36),
                                                     .init(color: .black, location: 0.64), .init(color: .clear, location: 0.75)],
                                             startPoint: .leading, endPoint: .trailing))
                }
                // pressed, the mic not live yet: faint (when they turn full, speak)
                .opacity(model.showsRecording && !redoMenu ? (model.listening ? 1 : 0.3) : 0)
            }
            .opacity(model.hasFullAccess ? 1 : 0.4)
            .animation(.smooth(duration: 0.2), value: model.showsRecording)
            .animation(.snappy(duration: 0.18), value: redoMenu)

            // no live words under the mic: only what needs doing (Full Access) or what went wrong
            if model.phase == .noAccess || model.webStateFailed {
                // between the language tag and the delete key, level with them: never under either
                StatusLine(model: model)
                    .padding(.horizontal, (model.needsGlobe ? 48 : 0) + 104)
            }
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
                // a tap: the next language (MULTI, then each one here), for this keyboard
                VoiceLanguageTag(language: model.fixedLanguage, glass: model.glassKeys,
                                 action: keyboardSlot == nil ? nil : { model.nextLanguage() })
            }
            .frame(height: 40)
            // clear of the keyboard's rounded corners
            .padding(.leading, model.needsGlobe ? 8 : Self.corner)
            .padding(.bottom, Self.corner - 4)
        }
        .overlay(alignment: .bottom) {
            // stopped, the words still coming: said under the mic, level with the language tag and delete key
            if model.finishing && !model.showsRecording && model.phase != .noAccess {
                FinishingLabel()
                    .frame(height: 24)
                    .padding(.bottom, 4)  // low, clear of the mic above it
                    .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.2), value: model.finishing)
        .overlay(alignment: .bottomTrailing) {
            DeleteKey(width: 52, height: 40, capsule: true, glass: model.glassKeys, action: model.backspace)
                .padding(.trailing, Self.corner)
                .padding(.bottom, Self.corner - 4)
        }
    }
}

extension VoiceKeyboard {
    /// The row's waveform: two halves, each from the middle outwards
    private var voiceWave: some View {
        HStack(spacing: 0) {
            SmoothWaveform(levels: model.levels, active: model.showsRecording,
                           tint: model.showsRecording ? .live : .mic)
                .scaleEffect(x: -1)  // mirrored: from the middle out to the left
            SmoothWaveform(levels: model.levels, active: model.showsRecording,
                           tint: model.showsRecording ? .live : .mic)
        }
        .frame(height: 34)
    }

    /// One side of the mic's room (the waveform runs under the row): with the menu open, its option: ↺ left, ✦ right.
    @ViewBuilder private func side(_ i: Int) -> some View {
        ZStack {
            if redoMenu, i == 0 || model.canRewrite {
                HStack(spacing: 6) {
                    // the cursor inside the message: from there
                    if i == 0 && redoFromHere {
                        Image(systemName: "character.cursor.ibeam")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: i == 0 ? "arrow.counterclockwise" : "wand.and.sparkles")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Color.primary.opacity(redoChoice == i ? 0.18 : 0.06)))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(redoChoice == i ? 0.5 : 0), lineWidth: 1.5))
                        .scaleEffect(redoChoice == i ? 1.08 : 1)
                        .animation(.snappy(duration: 0.15), value: redoChoice)
                        .accessibilityLabel((i == 0 ? (redoFromHere ? "Again from here" : "Again")
                                                    : (redoFromHere ? "Rewrite from here" : "Rewrite")).localized)
                }
                // a little above the mic's middle: clear of the finger on it
                .offset(y: -18)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .frame(width: Self.waveWidth, height: 56)
    }

    private func touchDown() {
        touching = true
        model.micTouchDown()
        // after a dictated message that's still by the cursor: held, this press is for the menu (nothing has
        // started yet: the button starts dictating on lift, and a hold's lift is swallowed)
        guard !(model.showsRecording || model.finishing), model.canRedo else { return }
        let fromHere = model.redoFromCursor
        redoTimer?.invalidate()
        redoTimer = Timer.scheduledTimer(withTimeInterval: Self.hold, repeats: false) { _ in
            guard touching else { return }
            redoChoice = nil
            redoFromHere = fromHere
            swallowTap = true
            redoMenu = true
            model.gestureHaptic()
        }
    }

    private func touchUp() {
        touching = false
        redoTimer?.invalidate(); redoTimer = nil
        if redoMenu {
            let choice = redoChoice
            redoMenu = false
            redoChoice = nil
            switch choice {
            case 0: model.redoDictation()
            case 1: model.rewriteHeld()
            default: break  // let go on the mic itself: nothing
            }
            // the button's own tap (on lift, if still over it) comes now or not at all
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { swallowTap = false }
        }
    }
}

/// The language this keyboard dictates in: its one language, or MULTI for a keyboard set to Multilang (detected as you speak).
struct VoiceLanguageTag: View {
    /// the keyboard's own language; nil: Multilang (MULTI)
    var language: String?
    /// the Liquid Glass key style (not offered in Settings): a clear glass capsule (only its sheen and rim: a label, not a key) for the outline
    var glass = false
    /// a tap: the next language (nil: a label only)
    var action: (() -> Void)? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let (code, name) = language.map { (Bridge.shortName($0), Bridge.languageName($0)) }
            ?? ("MULTI", "Multilingual".localized)  // Multilang: its languages, detected as you speak
        Button { action?() } label: {
            // the delete key's size, but an outline with no fill: a label you can tap, not a key
            Text(verbatim: code)
                .font(.system(size: 14, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.2), value: code)
                .padding(.horizontal, 14)
                .frame(minWidth: 52, minHeight: 40)
                .background { if glass { KeyFace(fill: .white.opacity(scheme == .dark ? 0.04 : 0.25), capsule: true) } }
                .overlay { if !glass { Capsule().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .accessibilityLabel(String(format: "Dictation language: %@".localized, name))
        .accessibilityHint(action == nil ? "" : "Changes the dictation language".localized)
    }
}

struct StatusLine: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        let text = statusText(model)
        Text(text)
            .foregroundStyle(model.listening ? .primary : .secondary)
            .font(.system(size: 13))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.85)
            .fixedSize(horizontal: false, vertical: true)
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
            content.accessibilityAction(named: Text("Next Language"), action)
        } else {
            content
        }
    }
}
