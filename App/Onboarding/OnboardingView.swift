import AVFoundation
import SwiftUI

/// Short steps: what Hovir is, which keyboard, the microphone, adding the keyboard (Full Access), the voices to
/// download, sharing, and how to start. Coming back from adding the keyboard in Settings goes on to the voices.
struct OnboardingView: View {
    var onDone: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    /// saved: iOS may restart the app while it's in Settings (adding the keyboard), and setup resumes here
    @AppStorage("onboardingStep") private var step = 0
    @State private var layout = Bridge.keyboardLayout
    @State private var micGranted = AVAudioApplication.shared.recordPermission == .granted
    @State private var keyboardReady = Bridge.keyboardReady
    /// "Open Settings" was tapped on the keyboard step: coming back goes on to the next step
    @AppStorage("onboardingOpenedSettings") private var openedSettings = false

    private static let steps = 8
    /// the step that adds the keyboard in iOS Settings, then the one that tries it
    private static let keyboardStep = 3
    private static let tryStep = 4
    private static let voicesStep = 5
    @ObservedObject private var kokoro = KokoroVoice.shared
    @ObservedObject private var holos = HolosVoice.shared
    @ObservedObject private var natural = NaturalVoice.shared
    @ObservedObject private var models = SpeechModelStore.shared
    /// The iPhone's own language when it's one Hovir downloads (Spanish, Italian, Portuguese, French, German), and
    /// its speech model when that isn't here yet: offered on the first page, ticked; downloaded on Continue.
    private static let localLanguage = Bridge.downloadableLocalLanguage(preferred: Locale.preferredLanguages)
    @State private var offeredModel: SpeechModel? = {
        guard let l = OnboardingView.localLanguage else { return nil }
        let m = SpeechModel.model(for: l)
        return m.isInstalled ? nil : m
    }()
    @State private var wantLanguage = true
    /// the voices ticked on the voices step (both, unless one is unticked): only those are downloaded
    /// the Hovir keyboard came up on the try page (switched to with the globe)
    @State private var hovirUp = false
    /// every voice is offered (Ukrainian, English, the Natural Voice for the other languages); the ones for this
    /// iPhone come ticked (Bridge.tourVoicesTicked): only the ticked are downloaded
    private static let region: String? = {
        #if DEBUG
        // HOVIR_REGION=US: the tour as in that country (simulator screenshots)
        if let r = ProcessInfo.processInfo.environment["HOVIR_REGION"] { return r }
        #endif
        return Locale.current.region?.identifier
    }()
    private static let ticked = Bridge.tourVoicesTicked(region: region, preferred: Locale.preferredLanguages,
                                                        natural: Supertonic.languages)
    @State private var wantKokoro = OnboardingView.ticked.contains("en")
    @State private var wantHolos = OnboardingView.ticked.contains("uk")
    @State private var wantNatural = OnboardingView.ticked.contains("natural")
    /// the try step's text field: what was typed or dictated into it, and whether it has the keyboard
    @State private var tried = ""
    @FocusState private var tryFocused: Bool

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
                TourProgress(step: step, steps: Self.steps)
                    .padding(.horizontal, 12)
                // skipped: the main screen's setup card picks up what's left (finished: no card)
                Button("Skip") { UserDefaults.standard.set(true, forKey: "tourSkipped"); onDone() }
                    .glassButtonStyle()
                    .opacity(step < Self.steps - 1 ? 1 : 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            // the page as it is where it fits (every phone); on a short screen (iPhone Duo's cover screen) it
            // scrolls, so it doesn't push the top row and the button off the screen. Not the try page: the keyboard
            // coming up made it not fit, the scrolling copy took its place with a new text field (the keyboard went
            // down, it fitted again, the keyboard came up again…: the keyboard reloading over and over). It's built
            // to fit above the keyboard as it is.
            Group {
                if step == Self.tryStep {
                    page
                } else {
                    ViewThatFits(in: .vertical) {
                        page
                        ScrollView { page.padding(.vertical, 8) }
                            .scrollBounceBehavior(.basedOnSize)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            // forward: the new page comes in from the right; back: from the left
            .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            .id(step)

            primaryButton
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
        }
        .onChange(of: scenePhase) {
            // gone to Settings to add the keyboard: turn the page now, out of sight, so the return shows the voices
            if scenePhase == .background { leftForSettings() }
            guard scenePhase == .active else { return }
            keyboardReady = Bridge.keyboardReady
            micGranted = AVAudioApplication.shared.recordPermission == .granted
            leftForSettings()
        }
        // the app's own background: the blue light rising from below, here from behind the main button
        .background {
            // blue, except sharing (violet, as its tile) and the last page (orange, its button too); the home
            // screen fades from the orange back to blue
            ButtonLight(fromBottom: 110, warm: step == Self.steps - 1 ? 1 : 0, violet: step == 6 ? 1 : 0)
                .ignoresSafeArea()
                .animation(.smooth(duration: 0.7), value: step)
        }
        // iOS may have restarted the app while it was in Settings: same as coming back
        .onAppear { leftForSettings() }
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

    @ViewBuilder private var page: some View {
        switch step {
        case 0: welcome
        // the microphone first, then everything about the keyboard in a row: pick it, add it, try it
        case 1: microphone
        case 2: keyboardChoice
        case 3: addKeyboard
        case 4: tryKeyboard
        case 5: voices
        case 6: sharing
        default: done
        }
    }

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

    /// A language's name in itself ("Français", "Español"), as the iPhone would show it.
    private static func languageName(_ code: String) -> String {
        let locale = Locale(identifier: code)
        return (locale.localizedString(forLanguageCode: code) ?? code).capitalized(with: locale)
    }

    private static func rowState(_ status: SpeechModelStore.Status) -> VoiceRow.State {
        switch status {
        case .downloading(let p): .downloading(p)
        case .installed: .ready
        case .notInstalled, .failed: .offered
        }
    }

    private var keyboardChoice: some View {
        StepLayout(symbol: "keyboard", tile: Kind.keyboard, title: "Pick your keyboard",
                   text: "You can switch anytime in Settings.") {
            EqualHeightStack(spacing: 12) {
                LayoutCard(layout: .full, selected: layout == .full, recommended: false,
                           title: "Full Keyboard", text: "Type and dictate. A complete keyboard with a mic key.") {
                    choose(.full)
                }
                LayoutCard(layout: .voice, selected: layout == .voice, recommended: false,
                           title: "Voice Only", text: "One big button. Tap and talk.") {
                    choose(.voice)
                }
            }
            // both cards as tall as the taller one (their texts wrap to different lengths)
            .padding(.horizontal, 24)
        }
    }

    private var microphone: some View {
        StepLayout(symbol: micGranted ? "checkmark" : "mic.fill", tile: micGranted ? Kind.translation : .brand,
                   title: "Allow the microphone",
                   text: "Hovir listens only while you dictate. Audio becomes text on this iPhone and is discarded.") {
            // the iPhone's own language, when it's one to download (Spanish, Italian, Portuguese, French, German)
            // and isn't here yet: offered here, ticked; the button below gets it as it asks for the mic
            if let m = offeredModel, let lang = Self.localLanguage {
                VStack(spacing: 12) {
                    VoiceRow(symbol: "globe", color: .brand, title: Self.languageName(lang),
                             text: "Dictate in your language, offline.",
                             mb: m.downloadMB, state: Self.rowState(models.status(of: m)), selected: $wantLanguage)
                        .padding(20)
                        .glass(in: .rect(cornerRadius: Radius.card))
                        .animation(.smooth, value: models.status(of: m))
                    Text("Downloaded once, then it works without the internet. Change it later in Settings › Dictation.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 24)
            }
        }
    }

    /// The iPhone's own language, if ticked: its download starts (on the mic page's button) and runs on through
    /// the tour, its progress on that page.
    private func downloadLanguage() {
        if let m = offeredModel, wantLanguage, Self.rowState(models.status(of: m)) == .offered { models.download(m) }
    }

    /// a voice that isn't on this iPhone and isn't downloading: offered
    private static func offered(_ status: KokoroVoice.Status) -> Bool {
        switch status {
        case .notInstalled, .failed: true
        default: false
        }
    }

    private static func offered(_ status: HolosVoice.Status) -> Bool {
        switch status {
        case .notInstalled, .failed: true
        default: false
        }
    }

    private static func offered(_ status: NaturalVoice.Status) -> Bool {
        switch status {
        case .notInstalled, .failed: true
        default: false
        }
    }

    private var kokoroStatus: KokoroVoice.Status {
        #if DEBUG
        // HOVIR_VOICE_OFFER: show the step as before the download (simulator screenshots)
        if ProcessInfo.processInfo.environment["HOVIR_VOICE_OFFER"] != nil { return .notInstalled }
        #endif
        return kokoro.status
    }

    private var holosStatus: HolosVoice.Status {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HOVIR_VOICE_OFFER"] != nil { return .notInstalled }
        #endif
        return holos.status
    }

    private var naturalStatus: NaturalVoice.Status {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HOVIR_VOICE_OFFER"] != nil { return .notInstalled }
        #endif
        return natural.status
    }

    /// some voice is still to download
    private var voicesOffered: Bool {
        Self.offered(kokoroStatus) || Self.offered(holosStatus) || Self.offered(naturalStatus)
    }

    /// Optional but recommended: every voice (Ukrainian, English, the Natural Voice for the other languages), the
    /// ones for this iPhone ticked and first; the rest can be had later in Settings › Voice.
    private var voices: some View {
        StepLayout(symbol: "speaker.wave.3.fill", tile: .orange, title: "Hear it aloud",
                   text: "Natural voices read translations and web pages, right on your iPhone.") {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    // one short line saying they're worth it, as the keyboard cards' "Recommended"
                    if voicesOffered {
                        Label("Recommended for the best experience", systemImage: "sparkles")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.brand)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    // the ones for this iPhone first
                    ForEach(Self.voiceOrder, id: \.self) { v in voiceRow(v) }
                }
                .padding(20)
                .glass(in: .rect(cornerRadius: Radius.card))
                .animation(.smooth, value: kokoro.status)
                .animation(.smooth, value: holos.status)
                .animation(.smooth, value: natural.status)

                Text(voicesOffered ? "Tick the ones you want. You can get them later in Settings › Voice."
                                   : "Voices for other languages are in Settings › Voice.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
        }
    }

    private static func rowState(_ status: KokoroVoice.Status) -> VoiceRow.State {
        if case .downloading(let p) = status { return .downloading(p) }
        return status == .installed ? .ready : .offered
    }

    private static func rowState(_ status: HolosVoice.Status) -> VoiceRow.State {
        if case .downloading(let p) = status { return .downloading(p) }
        return status == .installed ? .ready : .offered
    }

    private static func rowState(_ status: NaturalVoice.Status) -> VoiceRow.State {
        if case .downloading(let p) = status { return .downloading(p) }
        return status == .installed ? .ready : .offered
    }

    /// Ukrainian, English, the other languages: the one for where the user lives first, then the ticked ones
    private static let voiceOrder: [String] = Bridge.tourVoiceOrder(region: region, ticked: ticked, natural: Supertonic.languages)

    /// "French, Spanish…" in France, "Spanish, French…" elsewhere: in the app's language, the first capitalised
    private static let naturalLanguages: String = {
        let app = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        let names = Bridge.tourNaturalLanguages(region: region, natural: Supertonic.languages)
            .compactMap { app.localizedString(forLanguageCode: $0) }
        let joined = names.joined(separator: ", ") + "…"
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }()

    @ViewBuilder private func voiceRow(_ v: String) -> some View {
        switch v {
        // the kind of voice, then its languages, short (three rows and the hero fit without scrolling)
        case "uk":
            VoiceRow(symbol: "waveform.badge.mic", color: .brand, title: "Enhanced Voice",
                     text: "Ukrainian · Beta", mb: HolosVoice.downloadMB,
                     state: Self.rowState(holosStatus), selected: $wantHolos, sizeBelow: true)
        case "en":
            VoiceRow(symbol: "waveform.and.person.filled", color: .orange, title: "Enhanced Voice",
                     text: "English", mb: KokoroVoice.downloadMB,
                     state: Self.rowState(kokoroStatus), selected: $wantKokoro, sizeBelow: true)
        default:
            VoiceRow(symbol: "person.wave.2.fill", color: .purple, title: "Basic Natural Voices",
                     text: Self.naturalLanguages, mb: NaturalVoice.downloadMB,
                     state: Self.rowState(naturalStatus), selected: $wantNatural, sizeBelow: true)
        }
    }

    /// a ticked voice is still to download
    private var voicesChosen: Bool {
        (wantKokoro && Self.offered(kokoroStatus)) || (wantHolos && Self.offered(holosStatus))
            || (wantNatural && Self.offered(naturalStatus))
    }

    /// The ticked voices that aren't here yet. The Ukrainian one becomes the voice for Ukrainian, the male blend.
    private func downloadVoices() {
        if wantKokoro && Self.offered(kokoro.status) {
            kokoro.enabled = true
            kokoro.download()
        }
        if wantHolos && Self.offered(holos.status) {
            holos.voice = "male"
            holos.enabled = true
            holos.download()
        }
        if wantNatural && Self.offered(natural.status) {
            natural.enabled = true
            natural.download()
        }
    }

    /// Share › Hovir from any app: what it takes and what it does with each.
    private var sharing: some View {
        StepLayout(symbol: "square.and.arrow.up", tile: Kind.article, title: "Share to Read & Listen",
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
        StepLayout(symbol: keyboardReady ? "checkmark" : "keyboard.badge.ellipsis",
                   tile: keyboardReady ? Kind.translation : Kind.keyboard,
                   title: keyboardReady ? "Keyboard added" : "Add the keyboard",
                   text: keyboardReady ? "Tap 🌐 in any app and switch to Hovir." : keyboardLanguagesText) {
            if !keyboardReady {
                VStack(spacing: 14) {
                    // the three taps on Hovir's page in iOS Settings (where Open Settings lands)
                    VStack(spacing: 0) {
                        SetupRow(number: 1, text: "Tap **Keyboards**")
                        Divider().padding(.leading, 56)
                        SetupRow(number: 2, text: "Turn on **Hovir Primary**", recommended: true)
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

    /// What the keyboard types, as it will (Bridge.typingLanguages: English and the iPhone's language, Ukrainian for
    /// a Russian one): "Ukrainian and English in one keyboard."; an English iPhone, English with more in Settings.
    private var keyboardLanguagesText: String {
        guard let local = Bridge.typingLanguages.first(where: { $0 != "en" }) else {
            return "Speak and type in English. Add more languages in Settings.".localized
        }
        // the language's name in the interface's language ("Ukrainian", "українська" → "Українська")
        let ui = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        let name = (ui.localizedString(forLanguageCode: local) ?? Bridge.languageName(local)).capitalized(with: ui)
        return String(format: "%@ and English in one keyboard.".localized, name)
    }

    /// Try it: a text field with the keyboard up; switch to Hovir with 🌐, tap the mic, speak. A line under the
    /// field follows along: Hovir's keyboard came up (it ran with Full Access), then the words arrived.
    private var tryKeyboard: some View {
        // compact: it all has to fit above the keyboard, with the tour's buttons
        VStack(alignment: .leading, spacing: 10) {
            Text("Try the keyboard")
                .font(.title2.bold())
                .padding(.bottom, 8)   // a little air before the steps
            // two steps, each ticked as it happens: the globe (the Hovir keyboard came up), then the words
            VStack(alignment: .leading, spacing: 6) {
                TryStep(number: 1, done: hovirUp, active: !hovirUp,
                        title: "Tap 🌐 below the keyboard",
                        text: hovirUp ? "Hovir is on." : "Tap it until the Hovir keyboard appears.",
                        symbol: "globe")
                TryStep(number: 2, done: !tried.isEmpty, active: hovirUp && tried.isEmpty,
                        title: "Tap the mic and say something",
                        text: tried.isEmpty ? "Your words appear in the field below." : "It works.",
                        symbol: nil)
            }
            TextField("Your words appear here", text: $tried, axis: .vertical)
                .font(.body)
                .lineLimit(1...3)
                .focused($tryFocused)
                .padding(12)
                .glass(in: .rect(cornerRadius: Radius.card))
                .padding(.top, 10)   // set apart from the steps above
            // what holding the mic does right after a message (the keyboard's redo menu)
            VStack(alignment: .leading, spacing: 6) {
                Label("Then hold the mic to say it again.", systemImage: "arrow.counterclockwise")
                if Rewriter.isAvailable {
                    Label("Or to rewrite English with Apple Intelligence.", systemImage: "wand.and.sparkles")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .labelStyle(TipLabelStyle())
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)   // clear of the back button and the progress bar above
        .animation(.smooth, value: hovirUp)
        .animation(.smooth, value: tried.isEmpty)
        .sensoryFeedback(.success, trigger: hovirUp) { _, now in now }
        .sensoryFeedback(.success, trigger: tried.isEmpty) { was, now in was && !now }
        .task {
            // the keyboard up a moment after the page slides in
            let shown = Date()
            try? await Task.sleep(for: .milliseconds(500))
            tryFocused = true
            // Hovir's keyboard marks each appearance (with Full Access): up since this page opened = switched to
            while !Task.isCancelled {
                keyboardReady = Bridge.keyboardReady
                if let seen = Bridge.keyboardSeen, seen > shown.addingTimeInterval(-1) { hovirUp = true }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    /// The last page: thanks, and three ways in, as the first page's list: the keyboard, the app, sharing.
    private var done: some View {
        StepLayout(symbol: "heart.fill", tile: .brand, glyph: .accent, title: "Thanks for trying Hovir",
                   text: "You're all set. Here's how to start.") {
            // three ways in, side by side: the keyboard, the app, sharing
            HStack(alignment: .top, spacing: 10) {
                StartTile(symbol: "keyboard.fill", color: Kind.keyboard, title: "Keyboard", text: "Tap 🌐 in any app")
                StartTile(symbol: "mic.fill", color: .brand, title: "In Hovir", text: "Tap the mic")
                StartTile(symbol: "square.and.arrow.up", color: Kind.article, title: "Share", text: "A page or text")
            }
            // all three as tall as the tallest (texts wrap to different lengths)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 24)
        }
    }

    /// Back from (or gone to) iOS Settings to add the keyboard: on to the next step, without a slide.
    private func leftForSettings() {
        guard openedSettings, step == Self.keyboardStep else { return }
        openedSettings = false
        forward = true
        step += 1
    }

    private func choose(_ l: KeyboardLayout) {
        withAnimation(.smooth(duration: 0.2)) { layout = l }
        Bridge.keyboardLayout = l
    }

    // MARK: actions

    @ViewBuilder private var primaryButton: some View {
        let title: String = switch step {
        case 0, 2: "Continue"
        case 1: micGranted ? "Continue" : "Allow Microphone"
        case 3: keyboardReady ? "Continue" : "Open Settings"
        case 4: "Continue"
        case 5: voicesChosen ? "Download Voices" : "Continue"
        case 6: "Continue"
        default: "Start Dictating"
        }
        Button {
            primaryAction()
        } label: {
            Text(title.localized).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .glassButtonStyle(prominent: true)
        // the last page's button stands out: orange, off into the app
        .tint(step == Self.steps - 1 ? Color.orange : step == 6 ? Kind.article : nil)  // sharing violet, as its glow
        .controlSize(.large)

        if step == Self.voicesStep && voicesChosen {
            Button("Not now") { next() }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.top, 10)
        }
        if step == Self.keyboardStep && !keyboardReady {
            // no keyboard to try: past the try step, on to the voices
            Button("I'll do it later") { turn(by: 2) }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.top, 10)
        }
    }

    @State private var forward = true

    private func next() { turn(by: 1) }

    private func back() {
        tryFocused = false
        if step > 0 { turn(by: -1) }
    }

    /// The direction is set first and the page changes on the next run loop turn, so the page leaving already
    /// has the right transition (set in the same update, it would still slide the old way).
    private func turn(by delta: Int) {
        forward = delta > 0
        let to = step + delta
        DispatchQueue.main.async {
            withAnimation(.smooth) { step = to }
        }
    }

    private func primaryAction() {
        switch step {
        case 0:
            next()
        case 1 where !micGranted:
            downloadLanguage()
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async {
                    micGranted = granted
                    if granted { next() }
                }
            }
        case 1:
            downloadLanguage()
            next()
        case 2:
            Bridge.keyboardLayout = layout
            next()
        case 3 where !keyboardReady:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openedSettings = true
                UIApplication.shared.open(url)
            }
        case 5 where voicesChosen:
            downloadVoices()  // stays on this step: the progress shows here, Continue moves on
        case 3, 4, 5, 6:
            tryFocused = false
            next()
        default:
            UserDefaults.standard.set(true, forKey: "tourWarm")
            UserDefaults.standard.set(false, forKey: "tourSkipped")
            onDone()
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
                .background(tile.gradient, in: .circle)   // Apple-style circles, as Settings' icons
                .shadow(color: tile.opacity(0.35), radius: 18, y: 8)
                .animation(.smooth, value: tile)
            VStack(spacing: 10) {
                // never cut off: a long title (French, Ukrainian) wraps and, short of room, shrinks a little
                Text(title.localized)
                    .font(.display)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
                Self.withSymbols(text.localized)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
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

/// One way to start, as a tile: its symbol in a coloured circle, a word or two, and how.
private struct StartTile: View {
    let symbol: String
    let color: Color
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(color.gradient, in: .circle)
            VStack(spacing: 3) {
                Text(title.localized)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                StepLayout<EmptyView>.withSymbols(text.localized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 140, maxHeight: .infinity, alignment: .top)
        .glass(in: .rect(cornerRadius: Radius.card))
    }
}

/// A hint line: its symbol in a small circle, then the text.
private struct TipLabelStyle: LabelStyle {
    var tint: Color = .primary

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.icon
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.primary.opacity(0.08)))
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            configuration.title
        }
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
            // a coloured circle, as in Settings
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color.gradient, in: .circle)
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

/// A voice to download: its tile, name and one line, and at the right its size, its progress or a checkmark.
private struct VoiceRow: View {
    enum State: Equatable { case offered, downloading(Double), ready }

    let symbol: String
    let color: Color
    let title: String
    let text: String
    let mb: Int
    let state: State
    /// offered: ticked to be downloaded (tap the row to change)
    @Binding var selected: Bool
    /// the size after the line under the name, not at the right (the voices page: room for its names)
    var sizeBelow = false

    private var line: String {
        guard sizeBelow, state == .offered else { return text.localized }
        return text.localized + " · " + String(format: "%lld MB".localized, mb)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color.gradient, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.localized).font(.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if case .downloading(let p) = state {
                    ProgressView(value: p).tint(Color.primary).padding(.top, 6)
                }
            }
            Spacer(minLength: 0)
            Group {
                switch state {
                case .offered:
                    HStack(spacing: 8) {
                        if !sizeBelow { Text(String(format: "%lld MB".localized, mb)) }
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selected ? Color.brand : Color.secondary)
                            .contentTransition(.symbolEffect(.replace))
                    }
                case .downloading(let p):
                    Text(verbatim: "\(Int(p * 100))%")
                case .ready:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(HistoryView.color(.conversation))
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .contentTransition(.numericText())
        }
        .contentShape(.rect)
        .onTapGesture { if state == .offered { withAnimation(.snappy(duration: 0.2)) { selected.toggle() } } }
        .accessibilityAddTraits(state == .offered ? [.isButton] : [])
        .accessibilityValue(state == .offered ? (selected ? "Selected" : "Not selected").localized : "")
    }
}

/// A column whose rows are all as tall as its tallest (each measured at the column's width).
private struct EqualHeightStack: Layout {
    var spacing: CGFloat = 0

    private func rowHeight(_ width: CGFloat?, _ subviews: Subviews) -> CGFloat {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let h = rowHeight(proposal.width, subviews)
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width, height: h * CGFloat(subviews.count) + spacing * CGFloat(max(subviews.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let h = rowHeight(bounds.width, subviews)
        var y = bounds.minY
        for v in subviews {
            v.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: h))
            y += h + spacing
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
            HStack(spacing: 14) {
                KeyboardPicture(layout: layout)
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
            .frame(maxHeight: .infinity)
            .padding(16)
            .contentShape(.rect)
            .glass(in: .rect(cornerRadius: Radius.card), tint: selected ? Color.brand.opacity(0.18) : nil, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Each keyboard as it looks, in miniature: the iPhone keyboard's grey panel and flat keys (light or dark, as the
/// iPhone is). Full Keyboard: its rows of letters, the blue record key beside the space bar. Voice Only: the white mic
/// button with the voice drawn either side, the language tag and delete below.
private struct KeyboardPicture: View {
    let layout: KeyboardLayout
    @Environment(\.colorScheme) private var scheme

    static let size = CGSize(width: 124, height: 82)

    // the system keyboard's own colours: its panel, letter keys, and the grey of shift, delete, 123, return
    private var dark: Bool { scheme == .dark }
    private var panel: Color { dark ? Color(white: 0.17) : Color(red: 0.82, green: 0.83, blue: 0.86) }
    private var key: Color { dark ? Color(white: 0.42) : .white }
    private var special: Color { dark ? Color(white: 0.27) : Color(red: 0.67, green: 0.69, blue: 0.73) }
    private var ink: Color { dark ? .white : .black }

    var body: some View {
        Group {
            if layout == .full { full } else { voice }
        }
        .padding(5)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    // MARK: Full Keyboard

    private var full: some View {
        VStack(spacing: 3) {
            keys(10)
            keys(9).padding(.horizontal, 5)
            HStack(spacing: 2) {
                symbolKey("shift.fill", width: 13)
                Spacer(minLength: 1)
                keys(7)
                Spacer(minLength: 1)
                symbolKey("delete.left", width: 13)
            }
            HStack(spacing: 2) {
                cap(special, width: 13)
                // the record key: Hovir's blue, a white dot
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color(uiColor: .systemBlue))
                    .frame(width: 13)
                    .overlay(Circle().fill(.white).frame(width: 5, height: 5))
                cap(key)
                symbolKey("return.left", width: 22)
            }
        }
    }

    private func keys(_ n: Int) -> some View {
        HStack(spacing: 2) { ForEach(0..<n, id: \.self) { _ in cap(key) } }
    }

    private func cap(_ fill: Color, width: CGFloat? = nil) -> some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(fill)
            .frame(width: width)
            .frame(maxWidth: width == nil ? .infinity : nil, maxHeight: .infinity)
    }

    private func symbolKey(_ symbol: String, width: CGFloat) -> some View {
        cap(special, width: width)
            .overlay(Image(systemName: symbol).font(.system(size: 6, weight: .semibold)).foregroundStyle(ink))
    }

    // MARK: Voice Only

    /// the voice either side of the mic, tallest by it
    private static let wave: [CGFloat] = [11, 15, 9, 13, 7, 10, 5, 7, 3, 4]

    private var voice: some View {
        ZStack {
            HStack(spacing: 6) {
                bars.scaleEffect(x: -1)
                Image(systemName: "mic.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .systemBlue))
                    .frame(width: 38, height: 38)
                    .background(.white, in: .circle)
                    .shadow(color: .black.opacity(dark ? 0 : 0.08), radius: 2, y: 1)
                bars
            }
            .offset(y: -8)
            HStack {
                Text(verbatim: "MULTI")
                    .font(.system(size: 5.5, weight: .bold))
                    .foregroundStyle(ink.opacity(0.55))
                    .padding(.horizontal, 4)
                    .frame(height: 12)
                    .overlay(Capsule().strokeBorder(ink.opacity(0.3), lineWidth: 0.5))
                Spacer()
                Image(systemName: "delete.left")
                    .font(.system(size: 6, weight: .semibold))
                    .foregroundStyle(ink)
                    .frame(width: 18, height: 12)
                    .background(key, in: .capsule)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal, 2)
            .padding(.bottom, 1)
        }
    }

    private var bars: some View {
        HStack(spacing: 1.5) {
            ForEach(Array(Self.wave.enumerated()), id: \.offset) { i, h in
                Capsule()
                    .fill(Color(uiColor: .systemBlue).opacity(1 - Double(i) * 0.06))
                    .frame(width: 1.5, height: h)
            }
        }
    }
}

/// History's colours for each kind (HistoryView), so the tour looks like the app it introduces.
private enum Kind {
    static let keyboard = HistoryView.color(.keyboard)
    static let translation = HistoryView.color(.conversation)
    static let article = HistoryView.color(.article)
}

/// The tour's progress at the top, between Back and Skip: a segment per chapter (welcome, microphone, keyboard,
/// voices, sharing, done), filled in ink as it's passed; the keyboard's three pages fill its segment in thirds. Ink,
/// not blue: it sits on the blue (and, last, orange) light.
private struct TourProgress: View {
    let step: Int
    let steps: Int

    /// the steps of each chapter (OnboardingView's pages: the keyboard is 2...4)
    private static let chapters: [ClosedRange<Int>] = [0...0, 1...1, 2...4, 5...5, 6...6, 7...7]

    /// how full a chapter's segment is: done 1, ahead 0, the current one by its pages (shown when reached)
    private func fill(_ c: ClosedRange<Int>) -> CGFloat {
        if step > c.upperBound { return 1 }
        if step < c.lowerBound { return 0 }
        return CGFloat(step - c.lowerBound + 1) / CGFloat(c.count)
    }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Self.chapters, id: \.lowerBound) { c in
                Capsule()
                    .fill(Color.primary.opacity(0.15))
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule()
                                .fill(Color.primary)
                                .frame(width: g.size.width * fill(c))
                        }
                    }
                    .clipShape(.capsule)
                    .frame(height: 4)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.smooth(duration: 0.45), value: step)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(String(format: "Step %lld of %lld".localized, step + 1, steps))
    }
}

/// A step of trying the keyboard: its number (a green check once done), what to do and a line under it; the one
/// to do now is bright, its symbol breathing.
private struct TryStep: View {
    let number: Int
    let done: Bool
    let active: Bool
    let title: String
    let text: String
    /// the thing to tap; nil: the keyboard's own record key (a blue key with a white dot), as it looks
    let symbol: String?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                // the step to do in the text's own colour (black, white in dark mode), not blue
                Circle().fill(done ? Kind.translation : active ? Color.primary : Color.secondary.opacity(0.25))
                if done {
                    Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                } else {
                    Text(verbatim: "\(number)").font(.subheadline.weight(.bold))
                        .foregroundStyle(active ? Color(.systemBackground) : .white)
                }
            }
            .frame(width: 26, height: 26)
            .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                StepLayout<EmptyView>.withSymbols(title.localized)
                    .font(.headline)
                    .foregroundStyle(done || active ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // the line under it only while it's the step to do, or once done (compact: above the keyboard)
                if active || done {
                    Text(text.localized).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Group {
                if let symbol {
                    // the same 30 pt square as the record key beside the other step
                    Image(systemName: symbol)
                        .font(.system(size: 27, weight: .regular))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(active ? Color.primary : .secondary)
                } else {
                    // the record key: a blue key with a white dot, small
                    Image(systemName: "circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)   // square, as the keyboard's record key
                        .background(active ? Color.brand : Color.secondary.opacity(0.5),
                                    in: .rect(cornerRadius: 8, style: .continuous))
                }
            }
            .symbolEffect(.pulse, isActive: active)
            .opacity(done ? 0.35 : 1)
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 12)
        // both steps the same size, whichever has its line under the title
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(active ? Color.primary.opacity(0.07) : Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(active ? Color.primary.opacity(0.6) : .clear, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(done ? .isSelected : [])
    }
}
