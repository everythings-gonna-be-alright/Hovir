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

/// One Liquid Glass bar, the whole of it the button: the dictation language, what's happening (Tap and speak, or the
/// live waveform while recording), the mic at its end (blue; red with a stop while recording); delete beside it, a
/// glass circle; a globe before it only where the system bar has none. Held after a dictated message, the bar offers
/// Again and Rewrite, picked by sliding onto one and letting go.
struct VoiceKeyboard: View {
    @ObservedObject var model: KeyboardModel
    /// held after a dictated message: ↺ Again (left) and ✦ Rewrite (right) in the bar, picked by sliding
    @State private var redoMenu = false
    @State private var redoChoice: Int?
    @State private var redoFromHere = false
    @State private var redoTimer: Timer?
    @State private var touching = false
    /// the hold opened the menu: the button's tap on lift is not a tap
    @State private var swallowTap = false
    /// the bar's width: its halves are Again and Rewrite while the menu is open
    @State private var barWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let hold: TimeInterval = 0.3
    static let barHeight: CGFloat = 64

    private var recording: Bool { model.showsRecording }
    /// stopped, the words still coming; or rewriting the last message
    private var working: Bool { (model.finishing && !recording) || model.rewriting }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                if model.needsGlobe {
                    Button(action: model.nextKeyboard) {
                        Image(systemName: "globe")
                            .font(.system(size: 19))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next keyboard")
                }
                bar
                DeleteKey(width: 52, height: 52, plain: true, action: model.backspace)
                    .glass(in: Circle())
            }
            .padding(.horizontal, 12)
            // what needs doing (Full Access) or what went wrong, under the bar
            if model.phase == .noAccess || model.webStateFailed {
                StatusLine(model: model)
                    .padding(.horizontal, 24)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth(duration: 0.25), value: recording)
        .animation(.smooth(duration: 0.2), value: working)
        .animation(.snappy(duration: 0.18), value: redoMenu)
    }

    // MARK: the bar

    private var bar: some View {
        Button {
            if swallowTap { swallowTap = false; return }
            model.micTapped()
        } label: {
            HStack(spacing: 12) {
                Text(verbatim: languageCode)
                    .font(.system(size: 12, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18)
                    .opacity(redoMenu ? 0 : 1)
                    .accessibilityHidden(true)
                middle
                    .frame(maxWidth: .infinity)
                micCircle
            }
            .frame(height: Self.barHeight)
            .overlay { if redoMenu { redoChoices.transition(.opacity) } }
            .contentShape(Capsule())
        }
        .buttonStyle(BarPressStyle())
        .glass(in: Capsule(), interactive: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .disabled(!model.hasFullAccess || working)
        .opacity(model.hasFullAccess ? 1 : 0.4)
        // the mic starts opening at touch-down; the tap itself (on lift) starts dictating. Held after a dictated
        // message: Again / Rewrite instead, slid onto
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if !touching { touchDown() }
                    guard redoMenu else { return }
                    // the bar's left half Again, its right half Rewrite (when there is one); off the bar: neither
                    let x = v.location.x, inside = abs(v.location.y - Self.barHeight / 2) < Self.barHeight
                    let choice: Int? = !inside ? nil : x < barWidth / 2 ? 0 : (model.canRewrite ? 1 : nil)
                    if choice != redoChoice {
                        redoChoice = choice
                        if choice != nil { model.gestureHaptic() }
                    }
                }
                .onEnded { _ in touchUp() }
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: recording)
        .accessibilityLabel((recording ? "Stop dictation" : "Start dictation").localized)
        .accessibilityValue(keyboardFixedLanguage.map { Bridge.languageName($0) } ?? "Multilingual".localized)
    }

    private var languageCode: String { keyboardFixedLanguage.map { Bridge.shortName($0) } ?? "MULTI" }

    /// the bar's middle: the waveform while recording (faint until the mic is live), else what's happening
    @ViewBuilder private var middle: some View {
        ZStack {
            LiveWaveform(levels: model.levels, bars: 26, tint: .live)
                .frame(height: 26)
                .opacity(recording && !redoMenu ? (model.listening ? 1 : 0.3) : 0)
            Group {
                if working {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini)
                        Text(model.rewriting ? "Rewrite" : "Finishing…")
                    }
                } else {
                    Text(idleLine)
                }
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .opacity(recording || redoMenu ? 0 : 1)
            .contentTransition(.opacity)
        }
        .animation(.smooth(duration: 0.15), value: idleLine)
    }

    /// at rest: Tap and speak (Getting ready… / an error / Tap to start Hovir, as the status line says them)
    private var idleLine: String {
        switch model.phase {
        case .noAccess: "Tap and speak".localized
        default: statusText(model)
        }
    }

    /// the mic at the bar's end: blue at rest, red with a stop while recording, a waveform lighting in turn while
    /// the last words finish
    private var micCircle: some View {
        Image(systemName: recording ? "stop.fill" : working ? "waveform" : "mic.fill")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.variableColor.iterative.reversing, options: .repeat(.continuous), isActive: working && !reduceMotion)
            .frame(width: 52, height: 52)
            .background((recording ? Color.live : Color.brand).gradient, in: .circle)
            .padding(6)
            .accessibilityHidden(true)
    }

    /// held after a dictated message: the bar's two halves, Again and Rewrite
    private var redoChoices: some View {
        HStack(spacing: 0) {
            choice(0, symbol: "arrow.counterclockwise", title: redoFromHere ? "Again from here" : "Again")
            if model.canRewrite {
                choice(1, symbol: "wand.and.sparkles", title: redoFromHere ? "Rewrite from here" : "Rewrite")
            }
        }
        .padding(4)
    }

    private func choice(_ i: Int, symbol: String, title: String) -> some View {
        Label(title.localized, systemImage: symbol)
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Capsule().fill(Color.primary.opacity(redoChoice == i ? 0.16 : 0.05)))
            .padding(2)
            .scaleEffect(redoChoice == i ? 1.03 : 1)
            .animation(.snappy(duration: 0.15), value: redoChoice)
    }
}

/// The bar's press: it gives a little under the finger (the glass's own response on top)
private struct BarPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension VoiceKeyboard {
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
            default: break  // let go off both: nothing
            }
            // the button's own tap (on lift, if still over it) comes now or not at all
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { swallowTap = false }
        }
    }
}

/// The language this keyboard dictates in: its one language, or MULTI for a keyboard set to Multilang (detected as you speak).
struct VoiceLanguageTag: View {
    var body: some View {
        let (code, name) = keyboardFixedLanguage.map { (Bridge.shortName($0), Bridge.languageName($0)) }
            ?? ("MULTI", "Multilingual".localized)  // Multilang: its languages, detected as you speak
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
