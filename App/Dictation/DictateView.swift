import SwiftUI

/// Content first: the transcript is the page, set in large rounded type on the plain background.
/// Glass is only for controls (toolbar, the bottom cluster); the aura sits behind everything.
struct DictateView: View {
    @EnvironmentObject private var service: DictationService
    @Namespace private var glassSpace
    @ObservedObject private var feed = PhraseFeed.shared
    @State private var copied = false
    @State private var rewriting = false
    @State private var speakTranslation = Bridge.speakTranslation
    @AppStorage("lastTranslatePair") private var lastPair = ""

    /// recording: only once the mic is really live (the iPhone takes ~1 s to switch it on; until then the
    /// button shows "Starting…", so nobody speaks into a mic that isn't on yet)
    private var listening: Bool { service.state == .listening || fakeListening }
    /// DEBUG: HOVIR_FAKE_TOGGLE flips the recording look on and off (to film the transition in the simulator)
    @State private var fakeListening = false
    private var hasText: Bool { !feed.isEmpty }
    private var translating: Bool { !service.translatePair.isEmpty }
    /// What Copy and Share hand out: the translation when one is on.
    private var outputText: String {
        let translated = feed.translatedText
        return translating && !translated.isEmpty ? translated : feed.text
    }

    /// set by the welcome tour as it closes from its orange last page
    @AppStorage("tourWarm") private var tourWarm = false
    @State private var warm: Double = 0
    // the app opening: the light blooms, the greeting types in; the time of day's colours
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// the tabs' shared light: coming from another tab, its colour laid over this screen's light and faded away
    @Environment(\.settingsBackdrop) private var backdrop
    @State private var veil = 0.0
    @State private var dayPart = DayPart.now
    @State private var bloom = 1.0
    /// when the app last opened (not a tab switch): the lines type themselves in, timed from it
    @State private var openedAt = Date.distantPast
    /// each opening's turn: the greeting, then a fact from History, the greeting, the next fact… (`HomeFacts`)
    @AppStorage("homeTurn") private var homeTurn = 0
    /// what this opening says over the prompt (nil: the greeting)
    @State private var fact: String?
    /// this opening's invitation to speak, the big line ("Talk to me.", `HomePrompts`): the catalog's key
    @State private var prompt = HomePrompts.plain
    /// the setup and keyboard check cards: in once the lines have typed themselves in (each opening)
    @State private var cardsIn = true
    /// gone to the background since the last opening (a tab switch isn't an opening)
    @State private var away = true

    /// the download island's tap: Settings, where each voice shows its own progress. A reference that stays the same
    /// (a closure here was new at each of the root's updates, so this whole screen was redrawn at every tab switch)
    var tabs = TabRouter()
    private func openSettings() { tabs.go(.settings) }

    /// the languages sheet (hold Translate), and the button held down
    @State private var showPairs = false
    private static let holdDuration = 0.3
    @State private var holdTimer: Task<Void, Never>?
    /// this touch's hold already opened the languages (its lift is no tap)
    @State private var heldOpened = false
    /// Voice Memos are on (Settings › Voice Memos): only then does holding the mic record one (off: a hold is
    /// a tap, nothing kept as audio). Read again whenever the screen shows.
    @State private var memosOn = Bridge.recordings != .off

    /// the page's scroll: kept at the end while dictating, unless scrolled up by hand
    @State private var pagePosition = ScrollPosition(edge: .top)
    @State private var followEnd = true
    @State private var atEnd = true
    @State private var touched = false

    #if DEBUG
    private static var autostarted = false
    #endif

    var body: some View {
        NavigationStack {
            // a split screen (iPhone Duo: a fold, or the large screen on its side): the text in one pane, the mic
            // and its light in the other; else the mic under the text, as on the phone
            Panes(share: 0.6) { split in
                Group {
                    if hasText && translating { conversation } else { page }
                }
                // voices downloading (started in the tour): right under the wordmark, the page moved down for it
                .safeAreaInset(edge: .top, spacing: 0) {
                    DownloadIsland(open: { openSettings() })
                        .padding(.bottom, Space.s)
                        .readableColumn(scroll: false)
                }
                .background {
                    if split == .single {
                        WithLive(live: service.live) { live in
                            ButtonLight(active: listening, level: live.level, warm: warm, shades: true,
                                        dayPart: dayPart, bloom: bloom)
                        }
                            .ignoresSafeArea()
                            .overlay { if let backdrop, veil > 0 { SettingsBackdropView(backdrop: backdrop).opacity(veil) } }
                            .heldInPlace()  // while the tab's screen slides in
                            .onAppear { arriveFromTab() }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if split == .single { bottomCluster.readableColumn(scroll: false) }  // large screens: under the text, off the fold
                }
            } secondary: {
                micPane
            }
            // just out of the welcome tour (its last page glows orange): start orange, ease back to blue
            .onChange(of: tourWarm, initial: true) {
                guard tourWarm else { return }
                tourWarm = false
                warm = 1
                withAnimation(.easeInOut(duration: 1.6).delay(0.25)) { warm = 0 }
            }
            .onChange(of: speakTranslation) { Bridge.speakTranslation = speakTranslation }
            // each opening of the app (not a tab switch): the time of day's colours, the light blooming up from
            // the button, the greeting typing itself in
            .onAppear { if away { opened() } }
            #if DEBUG
            .task {
                guard ProcessInfo.processInfo.environment["HOVIR_HOME_FACT"] != nil else { return }
                try? await Task.sleep(for: .seconds(2))
                fact = Self.fact(turn: homeTurn)
                openedAt = .now
            }
            #endif
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { away = true }
                if phase == .active && away { opened() }
            }
            .modifier(LiveTranslation())
            .onAppear {
                if translating && speakTranslation { NaturalVoice.shared.preload() }
                service.prewarm()  // the mic session ready before the first press
                #if DEBUG
                // HOVIR_PAIRS=1: the languages sheet (screenshots)
                if ProcessInfo.processInfo.environment["HOVIR_PAIRS"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        showPairs = true
                    }
                }
                // HOVIR_TEST_WAV with HOVIR_AUTOSTART=1: press the mic by itself (the file plays in as the mic);
                // HOVIR_AUTOSTART=memo: hold it (a voice memo)
                if let auto = ProcessInfo.processInfo.environment["HOVIR_AUTOSTART"], !Self.autostarted {
                    Self.autostarted = true  // onAppear can run twice: once
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        auto == "memo" ? service.startMemo() : service.toggleListening()
                    }
                }
                if ProcessInfo.processInfo.environment["HOVIR_FAKE_TOGGLE"] != nil {
                    Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { _ in
                        Task { @MainActor in fakeListening.toggle() }
                    }
                }
                #endif
            }
            .navigationTitle("Hovir")
            .navigationBarTitleDisplayMode(.inline)  // the page has its own headline ("Say something.")
            .toolbar { toolbar }
            .sheet(isPresented: $rewriting) { RewriteView(original: feed.text) }
            .sensoryFeedback(trigger: copied) { _, now in now ? .success : nil }
        }
    }

    /// The undo pill (after a phrase is removed) over the controls.
    private var bottomCluster: some View {
        VStack(spacing: 0) {
            if feed.lastRemoved != nil { undoPill.transition(.move(edge: .bottom).combined(with: .opacity)) }
            controls
        }
        .animation(.smooth, value: feed.lastRemoved?.phrase.id)
    }

    /// The app opened (or came back from the background): this moment's colours, then the light blooms up from the
    /// button and the greeting types in.
    private func opened() {
        away = false
        dayPart = .now
        homeTurn += 1
        fact = Self.fact(turn: homeTurn)
        prompt = Self.prompt(turn: homeTurn, dayPart: dayPart)
        openedAt = .now
        guard !reduceMotion else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { bloom = 0 }
        withAnimation(.smooth(duration: 1.6).delay(0.05)) { bloom = 1 }
    }

    /// This turn's invitation to speak (App Store screenshots: always the plain one; HOVIR_PROMPT=n in Debug builds:
    /// the nth of the time of day's, counted from 1, to screenshot each)
    private static func prompt(turn: Int, dayPart: DayPart) -> String {
        if screenshots { return HomePrompts.plain }
        #if DEBUG
        if let n = ProcessInfo.processInfo.environment["HOVIR_PROMPT"].flatMap(Int.init) {
            return HomePrompts.pick(turn: n - 1, dayPart: dayPart, hasHistory: true)
        }
        #endif
        return HomePrompts.pick(turn: turn, dayPart: dayPart, hasHistory: !HistoryStore.shared.items.isEmpty)
    }

    /// This turn's fact from History, in the app's language (HOVIR_HOME_FACT=n in Debug builds: always the nth
    /// fact, counted from 1, once the demo History is in: screenshots)
    private static func fact(turn: Int) -> String? {
        let facts = HomeFacts.facts(HistoryStore.shared.items)
        #if DEBUG
        if let n = ProcessInfo.processInfo.environment["HOVIR_HOME_FACT"].flatMap(Int.init), !facts.isEmpty {
            return facts[(n - 1) % facts.count].text()
        }
        #endif
        return HomeFacts.pick(turn: turn, from: facts)?.text()
    }

    /// Come from another tab: its light laid over this one, turning blue and fading away over a second, as
    /// Settings' pages fade between their colours.
    private func arriveFromTab() {
        backdrop?.atMain = true
        guard let backdrop, backdrop.tint != .rest else { return }
        veil = 1
        backdrop.show(.rest)
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: SettingsBackdrop.fadeSeconds)) { veil = 0 }
        }
    }

    /// A split screen's other pane: the controls in its middle, the light behind them centred on the mic.
    private var micPane: some View {
        GeometryReader { g in
            bottomCluster
                .frame(width: g.size.width, height: g.size.height)
                .background {
                    // the light's centre from the pane's bottom edge (it reaches past the safe area): about the mic
                    WithLive(live: service.live) { live in
                        ButtonLight(active: listening, level: live.level,
                                    fromBottom: g.safeAreaInsets.bottom + g.size.height / 2 + Space.l, warm: warm,
                                    shades: true, dayPart: dayPart, bloom: bloom)
                    }
                        .ignoresSafeArea()
                }
        }
    }

    // MARK: transcript

    /// Dictation without translation: the text is the page.
    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                transcript
                if let error = service.lastError { errorLabel(error) }
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, Space.s)
            // past the fade's start (fadingEdges): at the end, the newest words sit fully clear of it
            .padding(.bottom, Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // short text sits at the top; once it overflows, the newest words are kept in view as they come
        // (unless scrolled up by hand to read back: followed again once back at the end, or at the next press)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollPosition($pagePosition)
        .onScrollGeometryChange(for: Bool.self) { g in
            // the container is the page between the toolbar and the buttons (the insets are outside it)
            g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 40
        } action: { _, end in atEnd = end }
        // only a finger decides (the page's own glides to the end end in .idle too, maybe short of a grown end)
        .onScrollPhaseChange { old, new in
            if new == .interacting { touched = true }
            if new == .idle, touched { touched = false; followEnd = atEnd }
        }
        .onChange(of: feed.text) { if followEnd { withAnimation(.smooth(duration: 0.25)) { pagePosition.scrollTo(edge: .bottom) } } }
        .onChange(of: listening) { if listening { followEnd = true } }
        // a long text fades out as it reaches the buttons (and the toolbar), no blur: the page's own edges
        .fadingEdges()
        // no rubber-band drag while everything fits (the empty page, a short transcript)
        .scrollBounceBehavior(.basedOnSize)
        .readableColumn()
    }

    private func errorLabel(_ error: String) -> some View {
        Label(error, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(Color.live)
    }

    @ViewBuilder private var transcript: some View {
        if hasText {
            // proofread phrases as one text; unfinished words in grey
            let done = feed.visible.map(\.text).joined(separator: " ")
            (Text(done)
                + Text(done.isEmpty || feed.partial.isEmpty ? "" : " ")
                + Text(feed.partial).foregroundStyle(.secondary))
                .font(.transcript)
                .lineSpacing(Space.xs)
                .textSelection(.enabled)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.25), value: feed.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                if let pair = Bridge.translatePairs.first(where: { $0.id == service.translatePair }) {
                    // translation on: which two languages, as a glass chip that opens the languages
                    PairBadge(name: pair.name) { showPairs = true }
                        .padding(.bottom, Space.xs)
                }
                // the three lines type themselves in as the app opens, one after another: the greeting ("Good
                // evening", or now and then a fact from History: "1,240 words dictated this week"), the prompt, the
                // line under it (quicker: it's longer)
                let greeting = fact ?? dayPart.greeting.localized
                let promptText = (listening ? "Listening…" : prompt).localized
                let promptDelay = 350 + greeting.count * 30 + 120
                let lineDelay = promptDelay + promptText.count * 30 + 120
                let line = (translating
                     ? "Speak either language: each phrase is translated as you go. Swipe a phrase left, then tap Remove to delete it."
                     : "Speech becomes text right on your iPhone. Nothing is sent anywhere.").localized
                let typed = lineDelay + line.count * 12
                if !listening {
                    TypedLine(text: greeting, since: openedAt)
                        .font(.label)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
                TypedLine(text: promptText, since: openedAt, delay: promptDelay)
                    .font(.display)
                    .foregroundStyle(listening ? .primary : .secondary)
                    .contentTransition(.opacity)
                TypedLine(text: line, since: openedAt, delay: lineDelay, pace: 12)
                    .font(.body)
                    .foregroundStyle(.tertiary)
                // what's left to set up (until done), or a check after an update (the keyboard's Full Access): after
                // the lines have typed themselves in, rising into place (their room kept meanwhile: nothing moves)
                if !listening && !Self.screenshots {
                    VStack(alignment: .leading, spacing: 0) {
                        SetupCard().padding(.top, Space.l)
                        if !SetupCard.needed { KeyboardCheckBanner().padding(.top, Space.l) }
                    }
                    .opacity(cardsIn ? 1 : 0)
                    .offset(y: cardsIn ? 0 : 12)
                    .allowsHitTesting(cardsIn)
                    // once an opening, timed from it: shown again later (a tab switch), there at once
                    .task(id: openedAt) {
                        let left = typed + 200 - Int(Date.now.timeIntervalSince(openedAt) * 1000)
                        guard !reduceMotion, left > 0 else { cardsIn = true; return }
                        cardsIn = false
                        try? await Task.sleep(for: .milliseconds(left))
                        withAnimation(.smooth(duration: 0.5)) { cardsIn = true }
                    }
                }
            }
            .padding(.top, Space.xl)
            .animation(.smooth, value: listening)
        }
    }

    /// Translation: a conversation, one bubble per phrase on its language's side. Swipe left removes a wrong
    /// phrase (with Undo); swipe right speaks or copies it; touch and hold for the same actions.
    private var conversation: some View {
        let phrases = feed.visible
        let partialLang = PhraseFeed.lang(of: feed.partial)
        let last = phrases.last
        // unfinished words join the open phrase when they are in its language, else get a bubble of their own
        let joinsLast = last.map { !$0.closed && (partialLang == nil || partialLang == $0.lang) } ?? false
        let second = Bridge.pairLangs(service.translatePair).last
        return ScrollViewReader { proxy in
            List {
                ForEach(phrases) { p in
                    PhraseBubble(phrase: p, trailing: p.id == last?.id && joinsLast ? feed.partial : "",
                                 trailingSide: p.lang == second)
                        .conversationRow()
                        .phraseActions(p, remove: { withAnimation(.smooth) { feed.remove(p.id) } })
                        .id(p.id)
                }
                if !feed.partial.isEmpty && !joinsLast {
                    let lang = partialLang ?? service.language
                    PhraseBubble(phrase: Phrase(utterance: -1, raw: "", text: "", lang: lang),
                                 trailing: feed.partial, trailingSide: lang == second)
                        .conversationRow()
                        .id("partial")
                }
                if let error = feed.translationError {
                    Label(error, systemImage: "translate")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .conversationRow()
                }
                if let error = service.lastError { errorLabel(error).conversationRow() }
                Color.clear.frame(height: Space.s).conversationRow().id("end")
            }
            .conversationList()
            .readableColumn()
            .environment(\.defaultMinListRowHeight, 1)
            .animation(.smooth(duration: 0.25), value: phrases.map(\.id))
            // keep the newest phrase in view as the conversation grows
            .onChange(of: phrases.count) { withAnimation(.smooth) { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: feed.partial.isEmpty) { withAnimation(.smooth) { proxy.scrollTo("end", anchor: .bottom) } }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private func copy(_ p: Phrase) {
        UIPasteboard.general.string = [p.text, p.translation].compactMap { $0 }.joined(separator: "\n")
    }

    /// After a phrase is removed: "Phrase removed · Undo" for a few seconds.
    private var undoPill: some View {
        HStack(spacing: Space.m) {
            Text("Phrase removed").font(.footnote).foregroundStyle(.secondary)
            Button("Undo") { withAnimation(.smooth) { feed.undoRemove() } }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.brand)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.s)
        .glass(in: Capsule())
        .padding(.top, Space.s)
        .task(id: feed.lastRemoved?.phrase.id) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { withAnimation(.smooth) { feed.forgetRemoved() } }
        }
    }

    // MARK: bottom cluster

    /// Three equal slots — Language · Mic · Translate — always all present, so the row stays balanced and
    /// the mic, the only solid control, stays centred. Each slot puts a caption under its control.
    private var controls: some View {
        VStack(spacing: Space.s) {
            // held to record a voice memo: said above the waveform while it records (it's kept as audio too)
            if service.memoMode {
                // white on solid red, a size up: readable over the moving light behind it
                Label("Voice Memo", systemImage: "record.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .symbolEffect(.pulse, options: .repeating, isActive: listening)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color.live, in: .capsule)
                    .shadow(color: Color.live.opacity(0.35), radius: 8, y: 3)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            WithLive(live: service.live) { LiveWaveform(levels: $0.levels) }
                .frame(width: 180, height: 28)
                .opacity(listening ? 1 : 0)
                .animation(.smooth, value: listening)

            GlassGroup(spacing: Space.xl) {
                HStack(alignment: .top, spacing: 0) {  // the three close together
                    // translating: the pair's two languages are heard (Bridge.recognizerLangs), so the language
                    // choice has no effect then: dimmed and not tappable
                    ControlSlot(caption: languageCaption, tint: .secondary) {
                        languageButton
                    }
                    .disabled(translating)
                    .opacity(translating ? 0.35 : 1)
                    .accessibilityHint(translating ? "Translation sets the languages" : "")

                    ControlSlot(caption: hint, tint: listening ? .live : .secondary) {
                        // tap: dictate; hold: a voice memo, only when Settings › Voice Memos allows it (and not while
                        // translating: a conversation keeps no audio)
                        WithLive(live: service.live) { live in
                            MicOrb(listening: listening, busy: service.state == .finishing || service.starting, level: live.level,
                                   pulse: true, onHold: translating || !memosOn ? nil : { service.startMemo() }) {
                                service.toggleListening()
                            }
                        }
                        .glassID("mic", in: glassSpace)
                    }

                    ControlSlot(caption: translateCaption, tint: translating ? .primary : .secondary) {
                        translateButton
                    }
                }
            }
            .animation(.smooth, value: translating)
        }
        .animation(.smooth, value: service.memoMode)
        .onAppear { memosOn = Bridge.recordings != .off }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.s)
        .padding(.bottom, Space.xl)  // a clear gap above the tab bar
    }

    /// Recognition language (Auto / Українська / English), moved down beside the mic from the toolbar.
    private var languageButton: some View {
        Menu {
            Picker("Language", selection: $service.langs) {
                ForEach(languageOptions, id: \.code) { Text($0.name.localized).tag($0.code) }
            }
        } label: {
            CircleControl(systemImage: "globe", dimmed: translating)  // a picker, not a toggle: never shown "on"
        }
        .menuStyle(.button)
        .buttonStyle(PressableStyle())
        .glassID("language", in: glassSpace)
        .accessibilityLabel("Language")
        .accessibilityValue((Bridge.languages.first { $0.code == service.langs }?.name ?? "Automatic").localized)
    }

    private var languageCaption: String {
        Bridge.languages.first { $0.code == service.langs }?.short ?? "Auto"
    }

    private func copyText() {
        UIPasteboard.general.string = outputText
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            copied = false
        }
    }

    /// Tap: translation on/off. Hold: the pair and "Speak Translation".
    /// Tap: translation on (the last pair) / off. Hold: the languages (TranslationPairSheet).
    private var translateButton: some View {
        // a real Button (as the language one): iOS shows its press the moment the finger lands; a custom gesture
        // here got the touch late. The style reports the press: held past holdDuration, the languages open,
        // and the lift that follows is no tap.
        Button {
            if heldOpened { return }
            toggleTranslation()
        } label: {
            CircleControl(systemImage: "translate", active: translating, interactive: false)
        }
        .buttonStyle(HoldButtonStyle { down in
            if down {
                heldOpened = false
                holdTimer?.cancel()
                holdTimer = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(Self.holdDuration))
                    guard !Task.isCancelled else { return }
                    heldOpened = true
                    showPairs = true  // the sheet's own slide-up
                }
            } else {
                holdTimer?.cancel()
                // the button's action (on lift) has run by now: the next press starts fresh
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { heldOpened = false }
            }
        })
            .sensoryFeedback(.selection, trigger: translating)
            .sensoryFeedback(.impact(weight: .medium), trigger: showPairs) { _, now in now }
            .glassID("translate", in: glassSpace)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel((translating ? "Turn off translation" : "Translate").localized)
            .accessibilityHint("Touch and hold to choose the languages")
            .accessibilityAction { toggleTranslation() }
            .accessibilityAction(named: Text("Languages")) { showPairs = true }
            // the app icon's menu › Translate
            .onReceive(NotificationCenter.default.publisher(for: .hovirShowPairs)) { _ in showPairs = true }
            // Settings › Dictation › Copy When Finished: the text on screen copied once it's final (the Copy
            // button shows its tick, as when tapped)
            .onReceive(NotificationCenter.default.publisher(for: .hovirDictationFinished)) { _ in
                if UserDefaults.standard.bool(forKey: "copyWhenFinished") && !outputText.isEmpty { copyText() }
            }
            .sheet(isPresented: $showPairs) {
                TranslationPairSheet(speakTranslation: $speakTranslation)
                    // most of the screen, the app still showing above it; pulled up: all of it
                    .presentationDetents([.fraction(0.7), .large])
            }
    }

    private func toggleTranslation() {
        if translating {
            lastPair = service.translatePair
            service.translatePair = ""
        } else {
            let fallback = Bridge.translatePairs.first?.id ?? ""
            service.translatePair = Bridge.translatePairs.contains { $0.id == lastPair } ? lastPair : fallback
        }
    }

    /// "Translate" whether it's on or off: the pair itself is above the text (and in the sheet), not under the button
    private var translateCaption: String { "Translate".localized }

    private var hint: String {
        switch service.state {
        case .off, .idle: "Tap to dictate"
        case .listening: "Tap to stop"
        case .finishing: "Finishing…"
        }
    }


    /// DEBUG HOVIR_SHOTS: App Store screenshots: no setup card or keyboard check on the main screen
    static var screenshots: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["HOVIR_SHOTS"] != nil
        #else
        false
        #endif
    }

    // MARK: toolbar

    /// Text actions sit at the top, next to the text they act on; they appear once there is some.
    /// DEBUG: promo screenshots (HOVIR_DEMO_FEED) leave the toolbar out
    private var showsToolbar: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HOVIR_DEMO_FEED"] != nil { return false }
        #endif
        return true
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // the wordmark instead of a plain "Hovir" title
        ToolbarItem(placement: .principal) { Wordmark() }
        if hasText && !listening && showsToolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Clear") {
                    withAnimation(.smooth) {
                        service.clearTranscript()
                        feed.clear()
                    }
                }
                .tint(.primary)  // white: blue clashed with the light behind
            }
            if Rewriter.isAvailable {
                ToolbarItem(placement: .topBarTrailing) {
                    // the dictated text (not its translation), rewritten on device: shorter, polite, formal…
                    Button("Rewrite", systemImage: "wand.and.stars") { rewriting = true }
                        .tint(.primary)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: copyText) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel((copied ? "Copied" : "Copy").localized)
                .tint(.primary)
            }
            // dictation only: a conversation's phrases are copied (or shared from History), not shared from here
            if !translating {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: outputText) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share")
                        .tint(.primary)
                }
            }
        }
    }
}

/// One column of the bottom cluster: the control centred in a mic-tall box, a caption under it.
private struct ControlSlot<Content: View>: View {
    let caption: String
    var tint: Color = .secondary
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: Space.s) {
            content
                .frame(width: OrbSize.app, height: OrbSize.app)
            // white (black in light mode) with a soft shadow: grey or red text was lost in the light behind;
            // active captions full strength, the rest a little dimmer
            let on = tint != .secondary
            Text(caption.localized)  // captions are English keys ("Tap to dictate", "Auto", "UA ⇄ EN")
                .font(.hint.weight(on ? .semibold : .medium))
                .foregroundStyle(Color.primary.opacity(on ? 1 : 0.8))
                .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0), radius: 3, y: 1)  // a dark halo only helps white text
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: OrbSize.app + Space.m)
                .contentTransition(.opacity)
                .animation(.smooth, value: caption)
        }
    }
}

/// The round glass control beside the mic. Off: clear glass, primary symbol. On: a soft brand tint, brand
/// symbol and rim — never solid, so the mic orb stays the one primary control.
struct CircleControl: View {
    let systemImage: String
    var active = false
    /// not available right now: the icon faded (glass ignores the view's opacity inside a GlassGroup)
    var dimmed = false
    /// the glass's own press response; off where a gesture of ours handles the touch (Translate: interactive
    /// glass held a hold's touch back ~0.6 s before the gesture saw it)
    var interactive = true

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 20, weight: .semibold))
            // on: blue on a white face; off: the text colour (white in dark mode, black in light mode, where a
            // white icon vanished against the pale glass)
            .foregroundStyle(active ? Color.brand : Color(uiColor: dimmed ? .tertiaryLabel : .label))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: CircleControl.size, height: CircleControl.size)
            .contentShape(.circle)
            // on: a solid white face with a blue icon (the light behind doesn't show through it)
            .background(Circle().fill(Color.activeFace).opacity(active ? 1 : 0))
            // pure interactive glass (it draws its own edge and depth: no hairline, no shadow)
            .glass(in: Circle(), tint: nil, interactive: interactive)
            .animation(.smooth(duration: 0.25), value: active)
    }

    static let size: CGFloat = 60
}

/// A gentle press-down for controls (glass adds its own shimmer on iOS 26).
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension View {
    /// The conversation List's frame: inset on the right only, so the red Remove button isn't at the screen edge.
    /// (Not on the left: a swiped row is clipped at the list's left edge, which must be the screen's.)
    func conversationList() -> some View {
        self.listStyle(.plain)
            .scrollContentBackground(.hidden)
            .padding(.trailing, Space.m)
    }

    /// A List row that looks like part of the page: no separator, no background, the page's margins.
    func conversationRow() -> some View {
        // the list is inset on the right by Space.m (conversationList), so the swipe button keeps off the screen edge
        self.listRowInsets(EdgeInsets(top: Space.xs, leading: Space.l, bottom: Space.xs, trailing: Space.l - Space.m))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// A phrase bubble's actions: swipe left for the red Remove button (tap it; a full swipe doesn't delete),
    /// touch and hold for Copy / Speak / Remove.
    func phraseActions(_ p: Phrase, remove: @escaping () -> Void) -> some View {
        self.swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive, action: remove) { SwipeIcon("trash.fill", "Remove") }
                    .tint(.red)  // explicit: the screen tint would otherwise turn it blue
            }
            .contextMenu {
                Button("Copy", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = [p.text, p.translation].compactMap { $0 }.joined(separator: "\n")
                }
                if let t = p.translation {
                    Button("Speak Translation", systemImage: "speaker.wave.2") { Speaker.shared.speak(t, lang: p.target) }
                }
                Button("Remove", systemImage: "trash", role: .destructive, action: remove)
            }
    }
}

/// Hovir's wordmark: a small sound wave and "hovir" in heavy rounded type. White in dark mode (black in light
/// mode, where white would vanish against the pale top of the screen).
struct Wordmark: View {
    var size: CGFloat = 24
    var color: Color = .primary

    var body: some View {
        HStack(spacing: size * 0.3) {
            HStack(alignment: .center, spacing: size * 0.11) {
                ForEach(Array([0.45, 0.9, 0.62, 0.32].enumerated()), id: \.offset) { i, h in
                    Capsule()
                        .fill(color)
                        .frame(width: size * 0.16, height: size * CGFloat(h))
                }
            }
            .frame(height: size)
            Text("hovir")
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(color)
                .lineLimit(1)
                .fixedSize()  // the bar's title slot would otherwise truncate it ("ho…")
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("Hovir")
        .accessibilityAddTraits(.isHeader)
    }
}

/// The background: a soft light rising from behind the record button, as if the button glows, with a tighter
/// glow hugging the button. Blue at rest (breathing); red while recording, where it swells with the voice and
/// two light cores drift around the button so it feels alive. Radial gradients with many stops on a bell-shaped
/// falloff (no visible edges), moved with scale, offset and opacity only: cheap GPU compositing.
/// The app's background: a blue light rising from the record button (red while recording). History uses it too,
/// rising from the tab bar.
struct ButtonLight: View {
    var active: Bool = false
    var level: Float = 0
    /// where the light's centre sits, from the bottom of the screen (the record button's centre by default)
    var fromBottom: CGFloat = orbFromBottom
    /// Ambient (History): dimmer and still. No clock, no breathing: a moving light behind a scrolling list
    /// re-rendered its gradients every frame on the main thread and made scrolling stutter.
    var ambient = false
    /// 0 blue, 1 orange: the welcome tour's last page, and the home screen fading back to blue after it
    var warm: Double = 0
    /// 0…1 violet in place of blue: the welcome tour's sharing page (warm + violet ≤ 1)
    var violet: Double = 0
    /// a colour of its own in place of blue (Settings: grey on its main page, each area's colour on its page)
    var tint: Color? = nil
    /// its two colours given outright (Settings mixes them from one page's colour to the next)
    var colors: Colors? = nil
    /// at rest, the blue drifts slowly through its shades (the main screen): azure, a deeper blue, sky, round again (never as far as violet)
    var shades = false
    /// the main screen's colour for the time of day (in place of the blue at rest; nil: the blue)
    var dayPart: DayPart? = nil
    /// 0 → 1 as the app opens: the light blooms up from the button
    var bloom: Double = 1
    /// the soft glow hugging the record button (off where there's no button: the main screen's light laid over
    /// another tab's as it fades, where it showed as a blue circle)
    var ring = true

    /// HOVIR_SHADES=0 (Debug): the drift off, to measure what it costs
    static let shadesAllowed: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.environment["HOVIR_SHADES"] != "0"
        #else
        return true
        #endif
    }()

    struct Colors { var deep: Color; var core: Color }
    /// the main screen's blue
    static let rest = Colors(deep: .restDeep, core: .restCore)
    /// a colour's own light: itself deep, lighter at the core
    static func colors(_ tint: Color) -> Colors { Colors(deep: tint, core: tint.mix(with: .white, by: 0.45)) }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    /// the record button's centre, from the bottom of the screen
    static let orbFromBottom: CGFloat = 177

    #if DEBUG
    /// HOVIR_LIGHT_LIVE=0.6: a steady fake voice level (simulator screenshots of recording). Read once: the
    /// environment is built afresh at each read, and the light reads it at every frame while recording.
    private static let fakeLevel: Double? = ProcessInfo.processInfo.environment["HOVIR_LIGHT_LIVE"].flatMap(Double.init)
    #endif

    private var voice: CGFloat {
        #if DEBUG
        if let v = Self.fakeLevel { return v }
        #endif
        return active ? CGFloat(min(level, 1)) : 0
    }
    private var on: Bool {
        #if DEBUG
        if Self.fakeLevel != nil { return true }
        #endif
        return active
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let centre = CGPoint(x: w / 2, y: g.size.height - fromBottom)
            // the clock only runs while recording (the drift); at rest a phase animator breathes instead
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !on || reduceMotion)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ZStack {
                    // blue at rest and red while recording, cross-faded (colours themselves don't animate smoothly)
                    if let colors {
                        light(deep: colors.deep, core: colors.core, w: w, t: t)
                    } else if let tint {
                        light(deep: tint, core: tint.mix(with: .white, by: 0.45), w: w, t: t)
                    } else if shades && !reduceMotion && !ambient && Self.shadesAllowed {
                        restShades(w: w, t: t).opacity(on ? 0 : max(0, 1 - warm - violet) * (dayPart?.lightStrength ?? 1))
                    } else {
                        light(deep: rest.deep, core: rest.core, w: w, t: t)
                            .opacity(on ? 0 : max(0, 1 - warm - violet) * (dayPart?.lightStrength ?? 1))
                    }
                    if violet > 0 {
                        light(deep: .violetDeep, core: .violetCore, w: w, t: t).opacity(on ? 0 : violet)
                    }
                    light(deep: .warmDeep, core: .warmCore, w: w, t: t).opacity(on ? 0 : warm)
                    light(deep: .liveDeep, core: .liveCore, w: w, t: t).opacity(on ? 1 : 0)
                }
            }
            // opening: it grows up out of the button and brightens
            .scaleEffect(0.55 + 0.45 * bloom)
            .opacity(bloom)
            .position(centre)
            .opacity(ambient ? (scheme == .dark ? 0.5 : 0.6) : 1)
            .animation(.smooth(duration: 0.12), value: voice)
            .animation(.smooth(duration: 0.6), value: on)
            // a new size or place (the screen turned, unfolded, a pane appeared): there at once. Swept into the
            // breathing's slow ease, the lights glided across the screen for a second or two after a rotation.
            .transaction(value: [g.size.width, g.size.height, fromBottom]) { t in
                t.animation = nil
                t.disablesAnimations = true
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// the light at rest: the time of day's colour on the main screen, else Hovir's blue
    private var rest: Colors { dayPart?.light ?? Self.rest }

    /// The rest light drifting through blues: one light, its hue turned slowly (a colour filter, nothing redrawn),
    /// azure → a deeper blue → sky → round again, 7 s each (+4° / −12°: further up the wheel the blue turned violet). Three lights cross-faded by opacity cost a third of a core and
    /// more (each frame redrew their gradients); this costs next to nothing.
    private func restShades(w: CGFloat, t: Double) -> some View {
        light(deep: rest.deep, core: rest.core, w: w, t: t)
            .phaseAnimator([0.0, 4.0, -12.0]) { v, degrees in
                v.hueRotation(.degrees(degrees))
            } animation: { _ in .easeInOut(duration: 7) }
    }

    private func light(deep: Color, core: Color, w: CGFloat, t: Double) -> some View {
        let dark = scheme == .dark
        let drift = on && !reduceMotion ? 1.0 : 0
        let k = 1.0
        // two cores circling the button slowly, in opposite directions
        let a = CGSize(width: cos(t * 0.9 * k) * 22 * drift, height: sin(t * 1.1 * k) * 14 * drift)
        let b = CGSize(width: cos(-t * 0.7 * k + 2) * 26 * drift, height: sin(-t * 0.8 * k + 2) * 16 * drift)
        let swell: CGFloat = 1
        let breathe = !on && !ambient && !reduceMotion
        return ZStack {
            // the wide glow: fills the lower screen and fades out long before the text
            Self.blend(core, into: deep, peak: dark ? 0.75 : 0.35, radius: w * 0.95)
                .scaleEffect(on ? 1.1 + voice * 0.4 : swell)
                .breathing(breathe, by: 1.05, period: 3.2)
            // two bright cores behind the button
            Self.glow(core, peak: dark ? 0.38 : 0.25, radius: w * 0.6)
                .offset(a)
                .scaleEffect(on ? 1.15 + voice * 0.9 : 1)
                .opacity(on ? 0.7 + Double(voice) * 0.3 : 0.5)
            Self.glow(core, peak: dark ? 0.28 : 0.18, radius: w * 0.52)
                .offset(b)
                .scaleEffect(on ? 1.1 + voice * 0.7 : 0.9)
                .opacity(on ? 0.6 + Double(voice) * 0.4 : 0.35)
            // a soft glow hugging the button's edge
            Self.ring(core, peak: dark ? 0.6 : 0.4, radius: OrbSize.app * 1.25)
                .scaleEffect(on ? 1.05 + voice * 0.45 : 1)
                .opacity(on ? 0.65 + Double(voice) * 0.35 : 0.6)
                .opacity((ambient && !on) || !ring ? 0 : 1)  // the ring hugs the record button; History has none
                .breathing(breathe, by: 1.08, period: 1.9)
        }
    }

    /// 1 at the centre to 0 at the edge along a smootherstep curve: no knee where the fade starts or ends.
    private static func fade(_ x: Double) -> Double { 1 - x * x * x * (x * (x * 6 - 15) + 10) }

    /// A round light with a smooth falloff: many stops, so no visible edge or banding.
    private static func glow(_ color: Color, peak: Double, radius: CGFloat) -> some View {
        let stops = (0...16).map { i -> Gradient.Stop in
            let x = Double(i) / 16
            return .init(color: color.opacity(peak * fade(x)), location: x)
        }
        return RadialGradient(stops: stops, center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
    }

    /// Like glow, but its colour also shifts gradually from `core` (centre) to `deep` (outside): the bright
    /// centre melts into the deep glow instead of sitting on top of it.
    private static func blend(_ core: Color, into deep: Color, peak: Double, radius: CGFloat) -> some View {
        let stops = (0...20).map { i -> Gradient.Stop in
            let x = Double(i) / 20
            let tone = core.mix(with: deep, by: min(1, x * 1.6))
            return .init(color: tone.opacity(peak * fade(x)), location: x)
        }
        return RadialGradient(stops: stops, center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
    }

    /// A soft ring of light (brightest just outside the button), smooth on both sides.
    private static func ring(_ color: Color, peak: Double, radius: CGFloat) -> some View {
        let stops = (0...14).map { i -> Gradient.Stop in
            let x = Double(i) / 14
            let d = (x - 0.45) / 0.36
            return .init(color: color.opacity(peak * exp(-d * d) * (1 - x * x * x)), location: x)  // exactly 0 at the edge: no visible box
        }
        return RadialGradient(stops: stops, center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
    }
}

private extension View {
    /// grows and shrinks slowly while `on`. Off, no phase animator at all: one left running (scaling by 1) put
    /// every change under it in its slow animation, so a light's first layout glided in from the top-left corner
    /// (Settings' still light, the first time Settings opened).
    @ViewBuilder func breathing(_ on: Bool, by scale: CGFloat, period: Double) -> some View {
        if on {
            phaseAnimator([false, true]) { v, up in
                v.scaleEffect(up ? scale : 1)
            } animation: { _ in
                .easeInOut(duration: period)
            }
        } else {
            self
        }
    }
}

private extension Color {
    /// the face of an active round control: solid white (its icon is blue)
    static let activeFace = Color.white
    /// blue at rest (deep glow, lighter core) and red while recording
    static let restDeep = Color(red: 0.05, green: 0.30, blue: 0.85)
    /// orange: the welcome tour's last page
    static let warmDeep = Color(red: 0.90, green: 0.38, blue: 0.02)
    static let warmCore = Color(red: 1.0, green: 0.70, blue: 0.28)
    static let restCore = Color(red: 0.35, green: 0.68, blue: 1.0)
    /// violet: the welcome tour's sharing page (History's article colour)
    static let violetDeep = Color(red: 0.42, green: 0.16, blue: 0.85)
    static let violetCore = Color(red: 0.72, green: 0.55, blue: 1.0)
    static let liveDeep = Color(red: 0.75, green: 0.08, blue: 0.10)
    static let liveCore = Color(red: 1.0, green: 0.38, blue: 0.32)
}

/// The language button's press (PressableStyle), telling its owner when the finger goes down and up: the
/// Translate button times its hold from it.
struct HoldButtonStyle: ButtonStyle {
    let pressed: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in pressed(down) }
    }
}

/// The translation pair on the main screen: a glass chip, the conversation's green translate icon, the two languages
/// with the swap arrows between them, and a chevron: a tap opens the languages (as holding Translate does).
private struct PairBadge: View {
    let name: String
    let action: () -> Void

    var body: some View {
        let sides = name.components(separatedBy: " ⇄ ")
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "translate")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(HistoryView.tint(.conversation).gradient, in: .circle)
                Text(sides.first ?? name)
                if sides.count == 2 {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(sides[1])
                }
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.leading, 5)
            .padding(.trailing, 12)
            .frame(height: 34)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glass(in: Capsule(), interactive: true)
        .accessibilityLabel(name)
        .accessibilityHint("Choose the languages".localized)
    }
}
