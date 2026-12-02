import AVFoundation
import SwiftUI

/// Four short steps: what Hovir is, which keyboard, the microphone, adding the keyboard. The last step
/// completes by itself once the keyboard has run with Full Access (it drops a marker file in the App Group).
struct OnboardingView: View {
    var onDone: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    /// saved: iOS may restart the app while it's in Settings (adding the keyboard), and setup resumes here
    @AppStorage("onboardingStep") private var step = 0
    @State private var layout = Bridge.keyboardLayout
    @State private var micGranted = AVAudioApplication.shared.recordPermission == .granted
    @State private var keyboardReady = Bridge.keyboardReady
    /// "Open Settings" was tapped on the last step: coming back means setup is done, go to the app
    @AppStorage("onboardingOpenedSettings") private var openedSettings = false

    private static let steps = 6
    @ObservedObject private var natural = NaturalVoice.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                // back a page: a small round glass button, like the system's
                Button { back() } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 22, height: 22)
                }
                .glassButtonStyle()
                .buttonBorderShape(.circle)
                .accessibilityLabel("Back")
                .opacity(step > 0 ? 1 : 0)
                .disabled(step == 0)
                Spacer()
                Button("Skip") { onDone() }
                    .glassButtonStyle()
                    .opacity(step < Self.steps - 1 ? 1 : 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            Group {
                switch step {
                case 0: welcome
                case 1: keyboardChoice
                case 2: microphone
                case 3: naturalVoice
                case 4: sharing
                default: addKeyboard
                }
            }
            .frame(maxHeight: .infinity)
            // forward: the new page comes in from the right; back: from the left
            .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            .id(step)

            HStack(spacing: 8) {
                ForEach(0..<Self.steps, id: \.self) { i in
                    Capsule()
                        .fill(i == step ? Color.brand : Color.secondary.opacity(0.3))
                        .frame(width: i == step ? 22 : 8, height: 8)
                }
            }
            .animation(.smooth, value: step)
            .padding(.bottom, 16)

            primaryButton
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
        }
        .onChange(of: scenePhase) {
            // gone to Settings from the last step: finish now, out of sight, so the return shows the app at once
            if scenePhase == .background && openedSettings && step == Self.steps - 1 {
                openedSettings = false
                onDone()
                return
            }
            guard scenePhase == .active else { return }
            keyboardReady = Bridge.keyboardReady
            micGranted = AVAudioApplication.shared.recordPermission == .granted
            // back from adding the keyboard in Settings: onboarding is over, show the app
            if openedSettings && step == Self.steps - 1 {
                openedSettings = false
                onDone()
            }
        }
        // the app's own background: the blue light rising from below, here from behind the main button
        .background {
            ButtonLight(fromBottom: 110)
                .ignoresSafeArea()
        }
        .onAppear {
            // iOS may have restarted the app while it was in Settings: same as coming back
            if openedSettings && step == Self.steps - 1 {
                openedSettings = false
                onDone()
            }
        }
        .sensoryFeedback(.success, trigger: keyboardReady)
        .sensoryFeedback(.selection, trigger: layout)
        #if DEBUG
        // HOVIR_ONBOARD_STEP=n: open on that step (simulator screenshots)
        .onAppear { if let n = ProcessInfo.processInfo.environment["HOVIR_ONBOARD_STEP"].flatMap(Int.init) { step = n } }
        // HOVIR_ONBOARD_NOKB: the last step as before the keyboard is added
        .task { if ProcessInfo.processInfo.environment["HOVIR_ONBOARD_NOKB"] != nil { try? await Task.sleep(for: .seconds(1)); keyboardReady = false } }
        // HOVIR_ONBOARD_KB: the last step as after the keyboard is added
        .onAppear { if ProcessInfo.processInfo.environment["HOVIR_ONBOARD_KB"] != nil { keyboardReady = true } }
        #endif
    }

    // MARK: steps

    private var welcome: some View {
        StepLayout(symbol: "hovir.logo", tile: .brand, title: "Speak, translate, listen.",
                   text: "Works offline. Private by design.") {
            // the app's own colours: the same tiles as History and Settings
            VStack(alignment: .leading, spacing: 16) {
                Feature(symbol: "mic.fill", color: .brand, title: "Dictate", text: "Words appear as you speak.")
                Feature(symbol: "bubble.left.and.text.bubble.right.fill", color: Kind.translation, title: "Translate",
                        text: "Conversations, in real time.")
                Feature(symbol: "doc.text.fill", color: Kind.article, title: "Listen",
                        text: "Web pages read aloud, audio as text.")
                Feature(symbol: "lock.shield.fill", color: .gray, title: "Private", text: "Your voice never leaves the phone.")
            }
            .padding(20)
            .glass(in: .rect(cornerRadius: Radius.card))
            .padding(.horizontal, 24)
        }
    }

    private var keyboardChoice: some View {
        StepLayout(symbol: "keyboard", tile: Kind.keyboard, title: "Pick your keyboard",
                   text: "You can switch anytime in Settings.") {
            VStack(spacing: 12) {
                LayoutCard(layout: .full, selected: layout == .full, recommended: false,
                           title: "Full Keyboard", text: "Type and dictate. A complete keyboard with a mic key.") {
                    choose(.full)
                }
                LayoutCard(layout: .voice, selected: layout == .voice, recommended: false,
                           title: "Voice Only", text: "One big button. Tap and talk.") {
                    choose(.voice)
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var microphone: some View {
        StepLayout(symbol: micGranted ? "checkmark" : "mic.fill", tile: micGranted ? Kind.translation : .brand,
                   title: "Allow the microphone",
                   text: "Hovir listens only while you dictate. Audio becomes text on this iPhone and is discarded.") {
            EmptyView()
        }
    }

    /// the natural voice isn't on this iPhone and isn't downloading: offer it
    private var voiceOffered: Bool {
        switch voiceStatus {
        case .notInstalled, .failed: true
        default: false
        }
    }

    private var voiceStatus: NaturalVoice.Status {
        #if DEBUG
        // HOVIR_VOICE_OFFER: show the step as before the download (simulator screenshots)
        if ProcessInfo.processInfo.environment["HOVIR_VOICE_OFFER"] != nil { return .notInstalled }
        #endif
        return natural.status
    }

    /// Optional: the natural voice that reads translations aloud.
    private var naturalVoice: some View {
        StepLayout(symbol: "speaker.wave.3.fill", tile: .orange, title: "Hear it aloud",
                   text: "A natural voice reads translations and web pages. It runs on your iPhone too.") {
            VStack(alignment: .leading, spacing: 16) {
                Feature(symbol: "waveform.and.person.filled", color: .orange, title: "Natural voice",
                        text: "More lifelike than the standard voice.")
                switch voiceStatus {
                case .downloading(let p):
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: p).tint(Color.brand)
                        Text(String(format: "Downloading… %lld%%".localized, Int(p * 100)))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                case .installed:
                    Feature(symbol: "checkmark", color: Kind.translation, title: "Voice ready", text: "Translations will be read in it.")
                default:
                    Feature(symbol: "arrow.down", color: .brand, title: String(format: "%lld MB download".localized, NaturalVoice.downloadMB),
                            text: "Optional. You can get it later in Settings › Voice.")
                }
            }
            .padding(20)
            .glass(in: .rect(cornerRadius: Radius.card))
            .padding(.horizontal, 24)
            .animation(.smooth, value: natural.status)
        }
    }

    /// Share › Hovir from any app: what it takes and what it does with each.
    private var sharing: some View {
        StepLayout(symbol: "square.and.arrow.up", tile: Kind.article, title: "Share to Hovir",
                   text: "In Safari, Notes, Telegram or any app: tap Share, then Hovir.") {
            VStack(alignment: .leading, spacing: 16) {
                Feature(symbol: "doc.text.fill", color: Kind.article, title: "Web pages",
                        text: "Read aloud, or translated.")
                Feature(symbol: "text.quote", color: .brand, title: "Selected text",
                        text: "Select it, share it, listen.")
                Feature(symbol: "waveform", color: Kind.translation, title: "Audio and video",
                        text: "Voice messages turned into text.")
            }
            .padding(20)
            .glass(in: .rect(cornerRadius: Radius.card))
            .padding(.horizontal, 24)
        }
    }

    private var addKeyboard: some View {
        StepLayout(symbol: keyboardReady ? "heart.fill" : "keyboard.badge.ellipsis",
                   tile: keyboardReady ? .brand : Kind.keyboard, glyph: keyboardReady ? .accent : .white,
                   title: keyboardReady ? "Thanks for trying Hovir" : "Add the keyboard",
                   text: keyboardReady ? "You're all set. Here's how to start."
                                       : "English and Ukrainian in one keyboard.") {
            if keyboardReady {
                // three ways in, as the first page's list: the keyboard, the app, sharing
                VStack(alignment: .leading, spacing: 16) {
                    Feature(symbol: "keyboard.fill", color: Kind.keyboard, title: "In any app",
                            text: "Tap 🌐 and switch to Hovir.")
                    Feature(symbol: "mic.fill", color: .brand, title: "Here in Hovir",
                            text: "Tap the mic and speak.")
                    Feature(symbol: "square.and.arrow.up", color: Kind.article, title: "From any app",
                            text: "Share a page or text to hear it.")
                }
                .padding(20)
                .glass(in: .rect(cornerRadius: Radius.card))
                .padding(.horizontal, 24)
            } else {
                VStack(spacing: 14) {
                    // the three taps on Hovir's page in iOS Settings (where Open Settings lands)
                    VStack(spacing: 0) {
                        SetupRow(number: 1, text: "Tap **Keyboards**")
                        Divider().padding(.leading, 56)
                        SetupRow(number: 2, text: "Turn on **Hovir Multilang**", recommended: true)
                        Divider().padding(.leading, 56)
                        SetupRow(number: 3, text: "Turn on **Allow Full Access**")
                    }
                    .padding(.vertical, 4)
                    .glass(in: .rect(cornerRadius: Radius.card))

                    Label("Full Access is only for the mic.", systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
            }
        }
    }

    private func choose(_ l: KeyboardLayout) {
        withAnimation(.smooth(duration: 0.2)) { layout = l }
        Bridge.keyboardLayout = l
    }

    // MARK: actions

    @ViewBuilder private var primaryButton: some View {
        let title: String = switch step {
        case 0, 1: "Continue"
        case 2: micGranted ? "Continue" : "Allow Microphone"
        case 3: voiceOffered ? "Download Voice" : "Continue"
        case 4: "Continue"
        default: keyboardReady ? "Start Dictating" : "Open Settings"
        }
        Button {
            primaryAction()
        } label: {
            Text(title.localized).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .glassButtonStyle(prominent: true)
        .controlSize(.large)

        if step == 3 && voiceOffered {
            Button("Not now") { next() }
                .font(.subheadline)
                .padding(.top, 10)
        }
        if step == Self.steps - 1 && !keyboardReady {
            Button("I'll do it later") { onDone() }
                .font(.subheadline)
                .padding(.top, 10)
        }
    }

    @State private var forward = true

    private func next() { turn(by: 1) }

    private func back() { if step > 0 { turn(by: -1) } }

    /// The direction is set first and the page changes on the next run loop turn, so the page leaving already
    /// has the right transition (set in the same update, it would still slide the old way).
    private func turn(by delta: Int) {
        forward = delta > 0
        DispatchQueue.main.async {
            withAnimation(.smooth) { step += delta }
        }
    }

    private func primaryAction() {
        switch step {
        case 0:
            next()
        case 1:
            Bridge.keyboardLayout = layout
            next()
        case 2 where !micGranted:
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async {
                    micGranted = granted
                    if granted { next() }
                }
            }
        case 2:
            next()
        case 3 where voiceOffered:
            natural.download()  // stays on this step: its progress shows here, Continue moves on
        case 3, 4:
            next()
        default:
            if keyboardReady {
                onDone()
            } else if let url = URL(string: UIApplication.openSettingsURLString) {
                openedSettings = true
                UIApplication.shared.open(url)
            }
        }
    }
}

private struct StepLayout<Extra: View>: View {
    let symbol: String
    /// the hero tile's colour and its symbol's (white on a colour; the welcome is the app icon's blue and yellow)
    var tile: Color = .brand
    var glyph: Color = .white
    let title: String
    let text: String
    @ViewBuilder var extra: Extra
    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            Group {
                if symbol == Self.logo {
                    // the app's own mark (the wordmark's four bars), not a system symbol
                    LogoBars(height: 46).foregroundStyle(glyph)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(glyph)
                        .symbolEffect(.bounce, value: symbol)
                        .contentTransition(.symbolEffect(.replace))
                        // the share symbol's box sits low in its frame: lifted to look centred in the tile
                        .offset(y: symbol == "square.and.arrow.up" ? -4 : 0)
                }
            }
                .frame(width: 96, height: 96)
                .background(tile.gradient, in: .rect(cornerRadius: 26, style: .continuous))
                .shadow(color: tile.opacity(0.35), radius: 18, y: 8)
                .animation(.smooth, value: tile)
            VStack(spacing: 10) {
                Text(title.localized)
                    .font(.display)
                    .multilineTextAlignment(.center)
                Self.withSymbols(text.localized)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            extra
            Spacer(minLength: 12)
        }
    }

    /// symbol: the Hovir logo instead of a system symbol
    static var logo: String { "hovir.logo" }

    /// The text with each 🌐 drawn as the monochrome globe symbol (the keyboard switch key's own glyph), in the
    /// text's colour, instead of the colour emoji.
    static func withSymbols(_ s: String) -> Text {
        let parts = s.components(separatedBy: "🌐")
        var out = Text(verbatim: parts[0])
        for part in parts.dropFirst() {
            out = Text("\(out)\(Image(systemName: "globe"))\(Text(verbatim: part))")
        }
        return out
    }
}

/// The four bars of Hovir's wordmark (Wordmark), on their own: the app's mark.
private struct LogoBars: View {
    let height: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: height * 0.11) {
            ForEach(Array([0.45, 0.9, 0.62, 0.32].enumerated()), id: \.offset) { _, h in
                Capsule().frame(width: height * 0.16, height: height * CGFloat(h))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// One tap in iOS Settings: a numbered badge and what to do, the setting's name in bold.
private struct SetupRow: View {
    let number: Int
    let text: LocalizedStringKey
    var recommended = false

    var body: some View {
        HStack(spacing: 14) {
            Text(verbatim: "\(number)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.brand, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if recommended {
                    Text("Recommended")
                        .font(.caption2.weight(.bold))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.brand)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
    }
}

/// An icon, a short bold title and one line of text.
private struct Feature: View {
    let symbol: String
    var color: Color = .brand
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // a coloured tile, as in History and Settings
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color.gradient, in: .rect(cornerRadius: Radius.chip - 1, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title.localized).font(.headline)
                StepLayout<EmptyView>.withSymbols(text.localized)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

/// A keyboard layout to choose: a small drawing of it, its name and one line; the chosen one is marked.
private struct LayoutCard: View {
    let layout: KeyboardLayout
    let selected: Bool
    let recommended: Bool
    let title: String
    let text: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                KeyboardSketch(layout: layout)
                    .frame(width: 80, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    if recommended {
                        Text("Recommended")
                            .font(.caption2.weight(.bold))
                            .textCase(.uppercase)
                            .foregroundStyle(Color.brand)
                    }
                    Text(title.localized)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .fixedSize()
                    Text(text.localized)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(selected ? Color.brand : Color.secondary.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(16)
            .contentShape(.rect)
            .glass(in: .rect(cornerRadius: Radius.card), tint: selected ? Color.brand.opacity(0.18) : nil, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A tiny drawing of a keyboard layout: three rows of keys with a blue mic key, or one big mic button.
private struct KeyboardSketch: View {
    let layout: KeyboardLayout

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.secondary.opacity(0.14))
            if layout == .full {
                VStack(spacing: 3) {
                    ForEach([10, 9, 7], id: \.self) { n in
                        HStack(spacing: 2) {
                            ForEach(0..<n, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 1.5).fill(Color.primary.opacity(0.35)).frame(width: 5, height: 8)
                            }
                        }
                    }
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.primary.opacity(0.35)).frame(width: 9, height: 8)
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.mic).frame(width: 9, height: 8)
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.primary.opacity(0.35)).frame(width: 30, height: 8)
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.primary.opacity(0.35)).frame(width: 12, height: 8)
                    }
                }
            } else {
                Circle().fill(Color.mic).frame(width: 34, height: 34)
                    .overlay { Image(systemName: "circle.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white) }
            }
        }
        .accessibilityHidden(true)
    }
}

private extension Color {
    static let mic = Color(uiColor: .systemBlue)
}

/// History's colours for each kind (HistoryView), so the tour looks like the app it introduces.
private enum Kind {
    static let keyboard = HistoryView.color(.keyboard)
    static let translation = HistoryView.color(.conversation)
    static let article = HistoryView.color(.article)
}
