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

    private var listening: Bool { service.state == .listening }
    private var hasText: Bool { !feed.isEmpty }
    private var translating: Bool { !service.translatePair.isEmpty }
    /// What Copy and Share hand out: the translation when one is on.
    private var outputText: String {
        let translated = feed.translatedText
        return translating && !translated.isEmpty ? translated : feed.text
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    transcript
                    if translating && hasText, let error = feed.translationError {
                        Label(error, systemImage: "translate")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let error = service.lastError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.live)
                    }
                }
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.s)
                .padding(.bottom, Space.xxl + Space.s)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // short text sits at the top; once it overflows, growth keeps the newest words in view
            .defaultScrollAnchor(.top, for: .alignment)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .background(alignment: .top) {
                Aura(active: listening, level: service.level)
                    .frame(height: 460)
                    .ignoresSafeArea(edges: .top)
            }
            .safeAreaInset(edge: .bottom) { controls }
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

    @ViewBuilder private var transcript: some View {
        if hasText && translating {
            phraseFeed
        } else if hasText {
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
                Text(listening ? "Listening…" : "Say something.")
                    .font(.display)
                    .foregroundStyle(listening ? .primary : .secondary)
                    .contentTransition(.opacity)
                Text("Speech becomes text right on your iPhone. Nothing is sent anywhere.")
                    .font(.body)
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, Space.xl)
            .animation(.smooth, value: listening)
        }
    }

    /// Translation: one row per phrase, in order, each with its language (and the translation's) in colour.
    private var phraseFeed: some View {
        let phrases = feed.visible
        let partialLang = PhraseFeed.lang(of: feed.partial)
        let last = phrases.last
        // unfinished words join the open phrase when they are in its language, else get a row of their own
        let joinsLast = last.map { !$0.closed && (partialLang == nil || partialLang == $0.lang) } ?? false
        return LazyVStack(alignment: .leading, spacing: Space.m) {
            ForEach(phrases) { p in
                PhraseRow(phrase: p, trailing: p.id == last?.id && joinsLast ? feed.partial : "")
                    .contentShape(.rect)
                    // long press: copy, hear the translation again, or drop a wrong phrase
                    .contextMenu {
                        Button("Copy", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = [p.text, p.translation].compactMap { $0 }.joined(separator: "\n")
                        }
                        if let t = p.translation {
                            Button("Speak Translation", systemImage: "speaker.wave.2") {
                                Speaker.shared.speak(t, lang: p.target)
                            }
                        }
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            withAnimation(.smooth) { feed.remove(p.id) }
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            if !feed.partial.isEmpty && !joinsLast {
                PhraseRow(phrase: Phrase(utterance: -1, raw: "", text: "", lang: partialLang ?? service.language),
                          trailing: feed.partial)
                    .id("partial")
            }
        }
        .animation(.smooth(duration: 0.25), value: phrases.count)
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
                HStack(alignment: .top, spacing: Space.l) {
                    ControlSlot(caption: languageCaption, tint: .secondary) {
                        languageButton
                    }

                    ControlSlot(caption: hint, tint: listening ? .live : .secondary) {
                        MicOrb(listening: listening, busy: service.state == .finishing, level: service.level) {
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
                ForEach(languageOptions, id: \.code) { Text($0.name).tag($0.code) }
            }
        } label: {
            CircleControl(systemImage: "globe", active: !service.langs.isEmpty)
        }
        .menuStyle(.button)
        .buttonStyle(PressableStyle())
        .glassID("language", in: glassSpace)
        .accessibilityLabel("Language")
        .accessibilityValue(Bridge.languages.first { $0.code == service.langs }?.name ?? "Automatic")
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
                ForEach(Bridge.translatePairs, id: \.id) { Text($0.name).tag($0.id) }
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
        .accessibilityLabel(translating ? "Turn off translation" : "Translate")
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
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if hasText && !listening {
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
                .accessibilityLabel(copied ? "Copied" : "Copy")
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
            Text(caption)
                .font(.hint)
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: OrbSize.app + Space.xl)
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
            .glass(in: Circle(), tint: active ? Color.brand.opacity(0.22) : nil, interactive: true)
            .overlay {
                // a hairline so clear glass still reads as a button; brand-coloured when on
                Circle().strokeBorder(active ? Color.brand.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: active ? 1 : 0.5)
            }
            .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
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
