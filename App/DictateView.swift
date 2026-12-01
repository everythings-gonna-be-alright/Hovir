import SwiftUI

/// Content first: the transcript is the page, set in large rounded type on the plain background.
/// Glass is only for controls (toolbar, the bottom cluster); the aura sits behind everything.
struct DictateView: View {
    @EnvironmentObject private var service: DictationService
    @Namespace private var glassSpace
    @ObservedObject private var feed = PhraseFeed.shared
    @State private var copied = false
    @State private var speakTranslation = Bridge.speakTranslation
    @AppStorage("lastTranslatePair") private var lastPair = ""

    /// recording, or about to: the press shows at once while the audio session opens in the background
    private var listening: Bool { service.state == .listening || service.starting }
    private var hasText: Bool { !feed.isEmpty }
    private var translating: Bool { !service.translatePair.isEmpty }
    /// What Copy and Share hand out: the translation when one is on.
    private var outputText: String {
        let translated = feed.translatedText
        return translating && !translated.isEmpty ? translated : feed.text
    }

    var body: some View {
        NavigationStack {
            Group {
                if hasText && translating { conversation } else { page }
            }
            .background(alignment: .top) {
                Aura(active: listening, level: service.level)
                    .frame(height: 460)
                    .ignoresSafeArea(edges: .top)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    if feed.lastRemoved != nil { undoPill.transition(.move(edge: .bottom).combined(with: .opacity)) }
                    controls
                }
                .animation(.smooth, value: feed.lastRemoved?.phrase.id)
            }
            .onChange(of: speakTranslation) { Bridge.speakTranslation = speakTranslation }
            .modifier(LiveTranslation())
            .onAppear { if translating && speakTranslation { NaturalVoice.shared.preload() } }
            .navigationTitle("Hovir")
            .navigationBarTitleDisplayMode(.inline)  // the page has its own headline ("Say something.")
            .toolbar { toolbar }
            .sensoryFeedback(trigger: copied) { _, now in now ? .success : nil }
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
            .padding(.bottom, Space.xxl + Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // short text sits at the top; once it overflows, growth keeps the newest words in view
        .defaultScrollAnchor(.top, for: .alignment)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        // no rubber-band drag while everything fits (the empty page, a short transcript)
        .scrollBounceBehavior(.basedOnSize)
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
                    // translation on: say which two languages, and how the conversation works
                    Label(pair.name, systemImage: "translate")
                        .font(.label)
                        .foregroundStyle(Color.brand)
                        .padding(.bottom, Space.xs)
                }
                Text((listening ? "Listening…" : "Say something.").localized)
                    .font(.display)
                    .foregroundStyle(listening ? .primary : .secondary)
                    .contentTransition(.opacity)
                Text(translating
                     ? "Speak either language: each phrase is translated as you go. Swipe a phrase left, then tap Remove to delete it."
                     : "Speech becomes text right on your iPhone. Nothing is sent anywhere.")
                    .font(.body)
                    .foregroundStyle(.tertiary)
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
            LiveWaveform(levels: service.levels)
                .frame(width: 180, height: 28)
                .opacity(listening ? 1 : 0)
                .animation(.smooth, value: listening)

            GlassGroup(spacing: Space.xl) {
                HStack(alignment: .top, spacing: 0) {  // the three close together
                    ControlSlot(caption: languageCaption, tint: .secondary) {
                        languageButton
                    }

                    ControlSlot(caption: hint, tint: listening ? .live : .secondary) {
                        MicOrb(listening: listening, busy: service.state == .finishing, level: service.level, pulse: true) {
                            service.toggleListening()
                        }
                        .glassID("mic", in: glassSpace)
                    }

                    ControlSlot(caption: translateCaption, tint: translating ? .brand : .secondary) {
                        translateButton
                    }
                }
            }
            .animation(.smooth, value: translating)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.s)
        .padding(.bottom, Space.m)
    }

    /// Recognition language (Auto / Українська / English), moved down beside the mic from the toolbar.
    private var languageButton: some View {
        Menu {
            Picker("Language", selection: $service.langs) {
                ForEach(languageOptions, id: \.code) { Text($0.name.localized).tag($0.code) }
            }
        } label: {
            CircleControl(systemImage: "globe", active: !service.langs.isEmpty)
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
    private var translateButton: some View {
        Menu {
            Picker("Live Translation", selection: $service.translatePair) {
                Text("Off").tag("")
                ForEach(Bridge.translatePairs, id: \.id) { Text($0.name.localized).tag($0.id) }
            }
            Toggle("Speak Translation", systemImage: "speaker.wave.2", isOn: $speakTranslation)
        } label: {
            CircleControl(systemImage: "translate", active: translating)
        } primaryAction: {
            if translating {
                lastPair = service.translatePair
                service.translatePair = ""
            } else {
                let fallback = Bridge.translatePairs.first?.id ?? ""
                service.translatePair = Bridge.translatePairs.contains { $0.id == lastPair } ? lastPair : fallback
            }
        }
        .menuStyle(.button)
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: translating)
        .glassID("translate", in: glassSpace)
        .accessibilityLabel((translating ? "Turn off translation" : "Translate").localized)
        .accessibilityHint("Touch and hold for options")
    }

    private var translateCaption: String {
        guard let p = Bridge.translatePairs.first(where: { $0.id == service.translatePair }) else { return "Translate" }
        return p.label
    }

    private var hint: String {
        switch service.state {
        case .off, .idle: "Tap to dictate"
        case .listening: "Tap to stop"
        case .finishing: "Finishing…"
        }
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
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: copyText) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel((copied ? "Copied" : "Copy").localized)
            }
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: outputText) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Share")
            }
        }
    }
}

/// One column of the bottom cluster: the control centred in a mic-tall box, a caption under it.
private struct ControlSlot<Content: View>: View {
    let caption: String
    var tint: Color = .secondary
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: Space.s) {
            content
                .frame(width: OrbSize.app, height: OrbSize.app)
            Text(caption.localized)  // captions are English keys ("Tap to dictate", "Auto", "UA ⇄ EN")
                .font(.hint)
                .foregroundStyle(tint)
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

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(active ? Color.brand : Color.primary)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: CircleControl.size, height: CircleControl.size)
            .contentShape(.circle)
            // pure interactive glass (it draws its own edge and depth: no hairline, no shadow); brand-tinted when on
            .glass(in: Circle(), tint: active ? Color.brand.opacity(0.3) : nil, interactive: true)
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
                Button(role: .destructive, action: remove) { Label("Remove", systemImage: "trash") }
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

/// Hovir's wordmark, monochrome: a small sound wave (the app icon's bars) and "hovir" in heavy rounded type.
struct Wordmark: View {
    var size: CGFloat = 24

    var body: some View {
        HStack(spacing: size * 0.3) {
            HStack(alignment: .center, spacing: size * 0.11) {
                ForEach(Array([0.45, 0.9, 0.62, 0.32].enumerated()), id: \.offset) { i, h in
                    Capsule()
                        .fill(.primary)  // monochrome: the text colour (white in dark mode, black in light)
                        .frame(width: size * 0.16, height: size * CGFloat(h))
                }
            }
            .frame(height: size)
            Text("hovir")
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize()  // the bar's title slot would otherwise truncate it ("ho…")
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("Hovir")
        .accessibilityAddTraits(.isHeader)
    }
}
