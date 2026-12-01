import Combine
import SwiftUI
import Translation

// MARK: adapters: the real voice and translator behind ReadingSession's small protocols

/// The app's voice (the natural voice when installed, else Apple's), one line at a time.
@MainActor
final class SpeakerVoice: ReadingVoice {
    func say(_ text: String, lang: String) async -> Bool {
        let speaker = Speaker.shared
        speaker.speak(text, lang: lang)
        // until it has been read out or stopped (the phase goes back to idle); spoken only if audio actually played
        var spoken = false
        for await phase in speaker.$phase.values {
            if phase == .speaking { spoken = true }
            if phase == .idle { break }
        }
        return spoken
    }

    func stop() { Speaker.shared.stop() }

    var speed: Float {
        get { Speaker.shared.speed }
        set { Speaker.shared.speed = newValue }
    }
}

extension Translator: ReadingTranslator {}

// MARK: the screen's model

/// One shared link: loads the page, finds its article, and reads it (in the chosen language).
@MainActor
final class ListenModel: ObservableObject {
    enum Phase { case loading, ready, failed(String) }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var session: ReadingSession?
    /// nil: read as written; "uk" / "en": translated into that language
    @Published private(set) var target: String?
    /// the page to load (nil: reading saved text)
    let url: URL?
    /// false: it came from History, it's saved already
    let canSave: Bool
    private var article: Article?
    private var forward: AnyCancellable?

    /// Reads a saved History entry: no page to load, ready at once.
    init(saved article: Article) {
        url = article.url
        canSave = false
        self.article = article
        start(article, target: ReadingSession.defaultTarget(forPageIn: article.lang), at: 0, play: true)
        phase = .ready
    }

    init(url: URL) {
        self.url = url
        canSave = true
        #if DEBUG
        NSLog("Hovir diag: ListenModel init")
        #endif
    }
    #if DEBUG
    deinit { NSLog("Hovir diag: ListenModel deinit") }
    #endif

    func load() async {
        guard article == nil, let url else { return }
        do {
            let page = try await PageFetcher().fetch(url)
            let article = try await ArticleExtractor().extract(page)
            self.article = article
            #if DEBUG
            NSLog("Hovir article [%@] %@", article.lang, article.title)
            for (i, p) in article.paragraphs.enumerated() { NSLog("Hovir para %d: %@", i, p) }
            #endif
            // in the page's own language; a language we don't speak is translated into English
            start(article, target: ReadingSession.defaultTarget(forPageIn: article.lang), at: 0, play: true)
            phase = .ready
        } catch {
            phase = .failed((error as? LocalizedError)?.errorDescription ?? "Couldn't load this page.".localized)
        }
    }

    /// Switches the language, carrying on from the same line.
    func setTarget(_ target: String?) {
        guard let article, target != self.target else { return }
        let at = session?.index ?? 0, playing = session?.state == .playing, speed = session?.speed ?? 1
        session?.stop()
        start(article, target: target, at: at, play: playing)
        session?.speed = speed
        self.saved = false   // a different translation: it can be saved again
    }

    /// the article is in History
    @Published private(set) var saved = false
    @Published private(set) var saving = false

    func close() {
        session?.stop()
        BackgroundPlayback.shared.end()
        Speaker.shared.speed = 1   // the speed is Listen's: translations elsewhere speak normally
    }

    /// Saves the article (and, when reading translated, its whole translation) to History.
    func save() async {
        guard let session, let article, !saved, !saving else { return }
        saving = true
        let saved = await session.transcript()
        HistoryStore.shared.add(saved.text, lang: article.lang, duration: 0, translation: saved.translation,
                                source: .web, url: article.url)
        saving = false
        self.saved = true
    }

    private func updateLockScreen() {
        guard let session, BackgroundPlayback.shared.active else { return }
        let title = session.article.title.isEmpty ? (session.lines.first ?? "") : session.article.title
        BackgroundPlayback.shared.show(title: title, site: session.article.url.flatMap(HistoryView.site),
                                       playing: session.state == .playing, progress: session.progress)
    }

    private func start(_ article: Article, target: String?, at line: Int, play: Bool) {
        self.target = target
        let s = ReadingSession(article: article, target: target, voice: SpeakerVoice(), translator: Translator.shared)
        // the view watches the session through this model; the Lock Screen card follows it too
        forward = s.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
            DispatchQueue.main.async { self?.updateLockScreen() }
        }
        session = s
        // keeps reading with the screen locked; the Lock Screen's buttons drive this session
        BackgroundPlayback.shared.begin(.init(
            play: { [weak self] in self?.session?.play() },
            pause: { [weak self] in self?.session?.pause() },
            next: { [weak self] in self?.session?.next() },
            previous: { [weak self] in self?.session?.previous() }))
        s.jump(to: line)
        if play { s.play() }
    }
}

// MARK: the screen

/// Listen & Translate: a shared web page read aloud, paragraph by paragraph, in its language or translated.
struct ListenView: View {
    @StateObject private var model: ListenModel
    @Environment(\.dismiss) private var dismiss
    /// the system's language download sheet (no pack installed yet)
    @State private var download: TranslationSession.Configuration?

    init(url: URL) { _model = StateObject(wrappedValue: ListenModel(url: url)) }

    /// A History entry, read from its saved text.
    init(saved item: Dictation) { _model = StateObject(wrappedValue: ListenModel(saved: Article(saved: item))) }

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .loading:
                    VStack(spacing: 14) {
                        ProgressView().controlSize(.large)
                        Text("Opening the page…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    ContentUnavailableView {
                        Label("Can't Read This Page", systemImage: "doc.text.magnifyingglass")
                    } description: {
                        Text(message)
                    }
                case .ready:
                    if let session = model.session { reader(session) }
                }
            }
            .navigationTitle(model.url.flatMap(HistoryView.site) ?? "Listen".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { model.close(); dismiss() }.fontWeight(.semibold)
                }
                if case .ready = model.phase, let article = model.session?.article {
                    ToolbarItem(placement: .topBarLeading) { languageMenu(article) }
                }
            }
            .tint(.primary)
        }
        .task { await model.load() }
        .onDisappear {
            #if DEBUG
            NSLog("Hovir diag: ListenView disappeared")
            #endif
            model.close()
        }
        .translationTask(download) { session in
            try? await session.prepareTranslation()
            // the pack is in: start the translated reading again from the same line
            let target = model.target
            model.setTarget(nil)
            model.setTarget(target)
        }
    }

    /// Read as written, or translated into the other language.
    private func languageMenu(_ article: Article) -> some View {
        // the original, and a translation into each language we speak (that isn't the page's own)
        let targets = ["en", "uk"].filter { $0 != article.lang }
        return Menu {
            Picker("Read in", selection: Binding(get: { model.target }, set: { model.setTarget($0) })) {
                Text(String(format: "Original (%@)".localized, Bridge.shortName(article.lang))).tag(String?.none)
                ForEach(targets, id: \.self) { code in
                    Text(code == "uk" ? "Ukrainian" : "English").tag(String?.some(code))
                }
            }
        } label: {
            Label(Bridge.shortName(model.target ?? article.lang), systemImage: "translate")
                .labelStyle(.titleAndIcon)
        }
    }

    private func reader(_ session: ReadingSession) -> some View {
        VStack(spacing: 0) {
            if session.voiceFailed {
                // the voice couldn't play a line: stopped there, rather than racing on in silence
                Label("Couldn't play this paragraph. Tap ▶ to try again.", systemImage: "speaker.slash")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 14))
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            if session.translationFailed, let to = model.target {
                // no language pack yet: read as written, and offer the download
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.bubble")
                    Text("Translation isn't downloaded yet, so it's read as written.")
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Download") {
                        download = .init(source: Locale.Language(identifier: session.article.lang),
                                         target: Locale.Language(identifier: to))
                    }
                    .font(.footnote.weight(.semibold))
                    .glassButtonStyle()
                }
                .padding(12)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 14))
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(session.lines.enumerated()), id: \.offset) { i, original in
                            line(session, i, original)
                                .id(i)
                                .onTapGesture { session.jump(to: i); if session.state != .playing { session.play() } }
                        }
                    }
                    .padding(20)
                }
                .onChange(of: session.index) { _, i in withAnimation(.smooth) { proxy.scrollTo(i, anchor: .center) } }
            }
            player(session)
        }
    }

    /// A line: the translation when reading translated (the original small under it), else the original.
    private func line(_ session: ReadingSession, _ i: Int, _ original: String) -> some View {
        let current = i == session.index && session.state != .finished
        let translated = model.target == nil ? nil : session.translations[i]
        return VStack(alignment: .leading, spacing: 6) {
            Text(translated ?? original)
                .font(i == 0 && !session.article.title.isEmpty ? .title2.weight(.bold) : .body)
                .foregroundStyle(current ? Color.primary : Color.secondary)
            if translated != nil {
                Text(original).font(.footnote).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .animation(.smooth, value: current)
    }

    private func player(_ session: ReadingSession) -> some View {
        VStack(spacing: 12) {
            ProgressView(value: session.progress).tint(Color.brand)
            HStack(spacing: 0) {
                // 1× → 1.5× → 2× → 1×
                Button {
                    session.speed = session.speed >= 2 ? 1 : session.speed + 0.5
                } label: {
                    Text(session.speed == 1.5 ? "1.5×" : "\(Int(session.speed))×")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .frame(width: 52, height: 34)
                        .background(Color.primary.opacity(session.speed == 1 ? 0.08 : 0.18), in: .capsule)
                }
                .accessibilityLabel("Speed")
                .accessibilityValue(String(format: "%.1f×", session.speed))
                .sensoryFeedback(.selection, trigger: session.speed)
                Spacer()
                Button { session.previous() } label: { Image(systemName: "backward.fill").font(.title2) }
                    .accessibilityLabel("Previous paragraph")
                    .padding(.trailing, 28)
                Button {
                    session.state == .playing ? session.pause() : session.play()
                } label: {
                    Image(systemName: session.state == .playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 68, height: 68)
                        .foregroundStyle(Color.brand)
                        .background(Circle().fill(Color.white))
                        .glass(in: Circle(), tint: nil, interactive: true)
                }
                .accessibilityLabel(session.state == .playing ? "Pause" : "Play")
                .padding(.trailing, 28)
                Button { session.next() } label: { Image(systemName: "forward.fill").font(.title2) }
                    .accessibilityLabel("Next paragraph")
                Spacer()
                // keep the article (and its translation) in History; from History it's saved already
                if !model.canSave { Color.clear.frame(width: 52, height: 34) } else {
                Button {
                    Task { await model.save() }
                } label: {
                    Group {
                        if model.saving { ProgressView() } else {
                            Image(systemName: model.saved ? "checkmark" : "square.and.arrow.down")
                                .font(.headline)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .frame(width: 52, height: 34)
                    .background(Color.primary.opacity(model.saved ? 0.18 : 0.08), in: .capsule)
                }
                .disabled(model.saved || model.saving)
                .accessibilityLabel(model.saved ? "Saved to History" : "Save to History")
                .sensoryFeedback(.success, trigger: model.saved)
                }
            }
            .buttonStyle(.plain)
            Label("Read on this iPhone. Only the page itself was loaded.", systemImage: "lock.fill")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.bar)
    }
}
