import Combine
import SwiftUI
import Translation

// MARK: adapters: the real voice and translator behind ReadingSession's small protocols

/// The app's voice (the natural voice when installed, else Apple's), one line at a time.
@MainActor
final class SpeakerVoice: ReadingVoice {
    func say(_ text: String, lang: String) async -> Bool { await say(text, lang: lang) {} }

    func say(_ text: String, lang: String, began: @escaping @MainActor () -> Void) async -> Bool {
        let speaker = Speaker.shared
        speaker.speak(text, lang: lang)
        // until it has been read out or stopped (the phase goes back to idle); spoken only if audio actually played.
        // .preparing first while the natural voice makes the audio: the sound starts at .speaking
        var spoken = false
        for await phase in speaker.$phase.values {
            if phase == .speaking && !spoken { spoken = true; began() }
            if phase == .idle { break }
        }
        return spoken
    }

    func stop() { Speaker.shared.stop() }

    /// the next paragraph's audio, generated while this one is read
    func prepare(_ text: String, lang: String) {
        guard ["uk", "en"].contains(lang) else { return }   // Apple's voice for other languages: nothing to generate
        NaturalVoice.shared.prepare(text, lang: lang)
    }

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
    /// a History entry kept with its audio (a voice memo): the recording plays, its text shown, no voice or
    /// translation to choose
    let recording: URL?
    /// when it was recorded (the player's title)
    private(set) var recordedAt: Date?
    /// the recording's length in seconds (0 until it's open)
    var recordingDuration: TimeInterval { recordingVoice?.duration ?? 0 }
    private(set) var recordingVoice: RecordingVoice?
    private var article: Article?
    private var forward: AnyCancellable?

    /// Reads a saved History entry: no page to load, ready at once.
    init(saved article: Article, recording: URL? = nil, recordedAt: Date? = nil) {
        url = article.url
        canSave = false
        self.recording = recording
        self.recordedAt = recordedAt
        self.article = article
        start(article, target: recording == nil ? ReadingSession.defaultTarget(forPageIn: article.lang) : nil, at: 0, play: true)
        phase = .ready
    }

    /// Reads text shared from another app: ready at once, and it can be saved to History.
    init(shared article: Article) {
        url = nil
        canSave = true
        recording = nil
        self.article = article
        start(article, target: ReadingSession.defaultTarget(forPageIn: article.lang), at: 0, play: true)
        phase = .ready
    }

    /// The model for an item of Up Next.
    static func make(for item: ListeningQueue.Item) -> ListenModel {
        switch item.source {
        case .page(let url): ListenModel(url: url)
        case .text(let text): ListenModel(shared: Article(shared: text))
        case .saved(let entry): ListenModel(saved: Article(saved: entry), recording: entry.recording, recordedAt: entry.date)
        }
    }

    init(url: URL) {
        self.url = url
        canSave = true
        recording = nil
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

    /// Switches the language and carries on from the sentence being read when it was switched (not from the
    /// paragraph's start, nor the article's); playing on if it was playing.
    func setTarget(_ target: String?) {
        guard let article, target != self.target else { return }
        let playing = session?.state == .playing, speed = session?.speed ?? 1
        let here = session.map { $0.place(at: $0.position(at: .now)) } ?? (line: 0, sentence: 0)
        session?.stop()
        start(article, target: target, at: here.line, sentence: here.sentence, play: playing)
        session?.speed = speed
        self.saved = false   // a different translation: it can be saved again
    }

    /// the article is in History
    @Published private(set) var saved = false
    @Published private(set) var saving = false

    private var closed = false

    /// Stops reading. keepPlayback: the queue goes on to the next item (also with the screen locked), so the
    /// background audio stays up and the speed carries over; otherwise Listen is over.
    func close(keepPlayback: Bool = false) {
        guard !closed else { return }
        closed = true
        session?.stop()
        if keepPlayback {
            ListeningQueue.shared.speed = session?.speed ?? 1
        } else {
            BackgroundPlayback.shared.end()
            ListeningQueue.shared.speed = 1
            Speaker.shared.speed = 1   // the speed is Listen's: translations elsewhere speak normally
        }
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

    private func start(_ article: Article, target: String?, at line: Int, sentence: Int = 0, play: Bool) {
        self.target = target
        recordingVoice = recording.map { RecordingVoice(url: $0) }
        let voice: ReadingVoice = recordingVoice ?? SpeakerVoice()
        let s = ReadingSession(article: article, target: target, voice: voice, translator: Translator.shared)
        // the view watches the session through this model; the Lock Screen card follows it too
        forward = s.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
            DispatchQueue.main.async { self?.updateLockScreen() }
        }
        session = s
        if s.speed != ListeningQueue.shared.speed { s.speed = ListeningQueue.shared.speed }
        // keeps reading with the screen locked; the Lock Screen's buttons drive this session
        BackgroundPlayback.shared.begin(.init(
            play: { [weak self] in self?.session?.play() },
            pause: { [weak self] in self?.session?.pause() },
            next: { [weak self] in self?.session?.next() },
            previous: { [weak self] in self?.session?.previous() }))
        s.jump(to: line, sentence: sentence)
        if play { s.play() }
    }
}

// MARK: the screen

/// Listen & Translate: a shared web page read aloud, paragraph by paragraph, in its language or translated.
struct ListenView: View {
    /// owned by NowPlaying: it outlives this sheet (swiped down, it keeps reading under the mini player)
    @ObservedObject var model: ListenModel
    @Environment(\.dismiss) private var dismiss
    /// the system's language download sheet (no pack installed yet)
    @State private var download: TranslationSession.Configuration?
    @ObservedObject private var natural = NaturalVoice.shared
    @ObservedObject private var holos = HolosVoice.shared
    @ObservedObject private var kokoro = KokoroVoice.shared
    @ObservedObject private var speaker = Speaker.shared
    @ObservedObject private var queue = ListeningQueue.shared
    @State private var showingUpNext = false
    /// the reading view's scroll position (following a long paragraph's sentences scrolls it by points)
    @State private var scroll = ScrollPosition(idType: Int.self)
    @State private var geo = ReaderGeometry()
    @State private var resumeFollowing: Task<Void, Never>?
    /// the sentence being spoken in the paragraph being read, estimated as the slider estimates it (the voice reads
    /// a paragraph in one go, so the session itself only knows the sentence it started from)
    @State private var spoken = 0
    /// the slider being dragged: where the finger is (0...1)
    @State private var scrubbing: Double?
    /// "Added to Up Next", shown for a moment when something is shared while this reads
    @State private var addedNote: String?
    /// a recording moved by hand (dragged, wound): its tape, whether it was playing, the timers
    @State private var tape: TapeDeck?
    @State private var tapeWasPlaying = false
    @State private var tapeIdle: Task<Void, Never>?
    @State private var winding: Task<Void, Never>?
    @State private var windTimer: Task<Void, Never>?
    @State private var heldWind = false

    init(model: ListenModel) { self.model = model }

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
                    } actions: {
                        if !queue.upNext.isEmpty {
                            Button("Play Next", systemImage: "forward.end.fill") { playNext() }
                                .glassButtonStyle(prominent: true)
                        }
                    }
                case .ready:
                    if let session = model.session { reader(session) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Up Next: what follows, with how many
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingUpNext = true } label: {
                        Label("Queue", systemImage: "list.bullet")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { NowPlaying.shared.stop() }.fontWeight(.semibold)
                }
            }
            .tint(.primary)
            .overlay(alignment: .top) {
                if let addedNote {
                    Label(addedNote, systemImage: "text.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glass(in: .capsule)
                        .padding(.horizontal, 24).padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showingUpNext) {
                UpNextView { item in
                    showingUpNext = false
                    queue.play(item)   // NowPlaying switches over
                }
                .presentationDetents([.medium, .large])
            }
        }
        #if DEBUG
        // HOVIR_QUEUE=6: the queue list opens after that many seconds (simulator screenshots)
        .task {
            guard let s = ProcessInfo.processInfo.environment["HOVIR_QUEUE"].flatMap(Double.init) else { return }
            try? await Task.sleep(for: .seconds(s))
            showingUpNext = true
        }
        #endif
        // shared while this reads: queued, and said so for a moment
        .onChange(of: queue.lastQueued) { _, item in
            guard let item else { return }
            withAnimation(.smooth) { addedNote = String(format: "Added to Up Next: %@".localized, item.title) }
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                withAnimation(.smooth) { addedNote = nil }
            }
        }
        .translationTask(download) { session in
            try? await session.prepareTranslation()
            // the pack is in: start the translated reading again from where it is
            let target = model.target
            model.setTarget(nil)
            model.setTarget(target)
        }
    }

    private func playNext() { NowPlaying.shared.playNext() }

    /// An article with its headline in the text: the headline and its site are on the page (each once), so the bar
    /// and the Now Playing card don't repeat them (the card says Article, its length and place in the queue)
    private var hasHeadline: Bool { model.recording == nil && !(model.session?.article.title.isEmpty ?? true) }

    /// An article with a headline: Listen (its site and title are on the page, the rest on the card); else a page's
    /// site, a recording's date, or Listen.
    private var title: String {
        if hasHeadline { return "Listen".localized }
        if let site = model.url.flatMap(HistoryView.site) { return site }
        if let date = model.recordedAt { return date.formatted(date: .abbreviated, time: .shortened) }
        return (model.recording == nil ? "Listen" : "Recording").localized
    }

    // MARK: a recording (a voice memo): played as it was said

    /// Where a recording is, 0...1: the finger's place while it's moved by hand; back at the start once it has
    /// played to the end (as Voice Memos); else where its player is (or will start from).
    private func recordingPlace(_ session: ReadingSession, at date: Date) -> Double {
        if let scrubbing { return scrubbing }
        if session.state == .finished { return 0 }
        guard let voice = model.recordingVoice, voice.duration > 0 else { return session.position(at: date) }
        return min(max(voice.place / voice.duration, 0), 1)
    }

    /// Moves a recording to an exact place (0...1), not a sentence's start; still playing if it was.
    private func seekRecording(_ session: ReadingSession, to fraction: Double) {
        guard let voice = model.recordingVoice, voice.duration > 0 else { session.seek(to: fraction); return }
        let f = min(max(fraction, 0), 0.999)
        voice.startAt = f * voice.duration
        session.seek(to: f)
    }

    // moving it by hand, like tape: the waveform dragged, ⏪ ⏩ held

    private func tapeBegin(_ session: ReadingSession) {
        guard let url = model.recording else { return }
        if tape == nil { tape = TapeDeck(url: url) }
        let at = recordingPlace(session, at: .now)
        tapeWasPlaying = session.state == .playing
        session.pause()
        scrubbing = at
    }

    /// The finger has taken it to `fraction`, moving at `velocity` (of the whole, a second): heard at that speed,
    /// backwards when going back; held still, silent.
    private func tapeMove(to fraction: Double, velocity: Double) {
        scrubbing = fraction
        guard let tape, tape.duration > 0 else { return }
        let speed = velocity * tape.duration   // seconds of recording a second
        tapeIdle?.cancel()
        guard abs(speed) > 0.08 else { tape.pause(); return }
        tape.run(at: fraction * tape.duration, direction: speed > 0 ? 1 : -1, speed: Float(abs(speed)))
        // the finger stopped (no more moves): the tape stops too
        tapeIdle = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { tape.pause() }
        }
    }

    private func tapeEnd(_ session: ReadingSession) {
        tapeIdle?.cancel()
        winding?.cancel()
        tape?.stop()
        if let at = scrubbing { seekRecording(session, to: at) }
        scrubbing = nil
        if tapeWasPlaying { session.play() }
    }

    /// ⏪ ⏩ held: wound fast (three times, higher, backwards for ⏪) until let go.
    private func windStart(_ session: ReadingSession, direction: Double) {
        tapeBegin(session)
        guard let tape, tape.duration > 0, let at = scrubbing else { return }
        tape.run(at: at * tape.duration, direction: direction, speed: 3)
        winding = Task { @MainActor in
            while !Task.isCancelled {
                let p = tape.position / tape.duration
                scrubbing = p
                if (direction < 0 && p <= 0) || (direction > 0 && p >= 1) { tape.pause(); break }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// ⏪ or ⏩, the same in both players, as a music player's: a tap moves through the queue (⏩ the next item,
    /// dimmed when there's none; ⏪ back to this item's start once it has played a few seconds, else the item before).
    /// Held: a recording winds like tape; an article steps paragraph by paragraph until let go.
    private func trackButton(_ session: ReadingSession, direction: Double) -> some View {
        let ahead = direction > 0
        let recording = model.recording != nil
        return Button {
            if heldWind { heldWind = false; return }
            if ahead {
                if queue.next != nil { NowPlaying.shared.playNext() }
            } else if secondsIn(session) > 3 || queue.previous == nil {
                if recording { seekRecording(session, to: 0) } else { session.jump(to: 0) }
            } else {
                NowPlaying.shared.playPrevious()
            }
        } label: {
            Image(systemName: ahead ? "forward.fill" : "backward.fill").font(.system(size: 26))
                .frame(width: 54, height: 54)
                .contentShape(Circle())   // the whole circle takes the tap
                .opacity(ahead && queue.next == nil ? 0.35 : 1)
        }
        .buttonStyle(HoldButtonStyle { down in
            windTimer?.cancel()
            if down {
                heldWind = false
                windTimer = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.3))
                    guard !Task.isCancelled else { return }
                    heldWind = true
                    if recording { windStart(session, direction: direction); return }
                    while !Task.isCancelled {
                        ahead ? session.next() : session.previous()
                        try? await Task.sleep(for: .seconds(0.6))
                    }
                }
            } else if heldWind, recording {
                tapeEnd(session)
            }
        })
        .sensoryFeedback(.impact(weight: .light), trigger: heldWind) { _, now in now }
        .accessibilityLabel(ahead ? "Next" : "Previous")
        .accessibilityHint(recording ? "Touch and hold to wind" : "Touch and hold to move by paragraph")
    }

    /// How far into the item playing, in seconds (a recording exactly; an article as the slider estimates it).
    private func secondsIn(_ session: ReadingSession) -> TimeInterval {
        model.recording != nil ? recordingPlace(session, at: .now) * model.recordingDuration
            : ListenFacts.duration(model, session) * session.position(at: .now)
    }

    /// "2 of 4 in queue" (nil with one item, or one not in the list)
    private var queuePosition: String? {
        guard queue.items.count > 1, let id = queue.current?.id, let i = queue.items.firstIndex(where: { $0.id == id }) else { return nil }
        return String(format: "%lld of %lld in queue".localized, i + 1, queue.items.count)
    }

    /// Repeat, in the dock: off → the queue → this one → off.
    private var repeatChip: some View {
        Button {
            queue.repeatMode = switch queue.repeatMode { case .off: .all; case .all: .one; case .one: .off }
        } label: {
            PlayerChip(symbol: queue.repeatMode == .one ? "repeat.1" : "repeat", text: nil, on: queue.repeatMode != .off)
        }
        .accessibilityLabel("Repeat")
        .accessibilityValue(Text(queue.repeatMode == .off ? "Off" : queue.repeatMode == .all ? "Queue" : "This One"))
        .sensoryFeedback(.selection, trigger: queue.repeatMode)
    }

    private static func clock(_ t: TimeInterval) -> String {
        Duration.seconds(max(0, t).rounded()).formatted(.time(pattern: .minuteSecond))
    }

    /// The controls for a recording, floating in glass over its text: its waveform (the scrubber), the time
    /// gone and left, back and ahead 15 seconds around play, and the speed.
    private func recordingPlayer(_ session: ReadingSession, _ url: URL) -> some View {
        let length = model.recordingDuration
        return VStack(spacing: 16) {
            // every frame the display draws while it plays: the strip glides (it moved in 0.1 s steps before)
            TimelineView(.animation(paused: session.state != .playing || scrubbing != nil)) { context in
                let at = recordingPlace(session, at: context.date)
                VStack(spacing: 6) {
                    RecordingWaveform(url: url, progress: at, duration: length,
                                      began: { tapeBegin(session) },
                                      moved: { tapeMove(to: $0, velocity: $1) },
                                      ended: { tapeEnd(session) })
                    HStack {
                        Text(verbatim: Self.clock(at * length))
                        Spacer()
                        Label("On this iPhone", systemImage: "lock.fill")
                        Spacer()
                        Text(verbatim: "−" + Self.clock((1 - at) * length))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }

            // as the text player's: plain ⏪ ⏩ (tap: 15 s; hold: wind) around one solid play button
            HStack(spacing: 44) {
                trackButton(session, direction: -1)
                Button {
                    session.state == .playing ? session.pause() : session.play()
                } label: {
                    Image(systemName: session.state == .playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(width: 74, height: 74)
                        .background(Color.primary, in: Circle())
                        .contentShape(Circle())   // the whole circle takes the tap
                }
                .accessibilityLabel(session.state == .playing ? "Pause" : "Play")
                .sensoryFeedback(.impact(weight: .light), trigger: session.state == .playing)
                trackButton(session, direction: 1)
            }
            .foregroundStyle(.primary)

            // the speed, in the same glass dock as the text player's settings
            HStack(spacing: 0) {
                Button {
                    session.speed = session.speed >= 2 ? 1 : session.speed + 0.5
                } label: {
                    PlayerChip(symbol: "gauge.with.dots.needle.67percent",
                               text: session.speed == 1.5 ? "1.5×" : "\(Int(session.speed))×", on: session.speed != 1)
                }
                .accessibilityLabel("Speed")
                .accessibilityValue(String(format: "%.1f×", session.speed))
                .sensoryFeedback(.selection, trigger: session.speed)
                DockDivider()
                repeatChip
            }
            .environment(\.playerChipInDock, true)
            .padding(.horizontal, 6)
            .frame(height: 44)
            .glass(in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    /// Read as written, or translated into the other language (a chip in the player).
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
            PlayerChip(symbol: "translate", text: Bridge.shortName(model.target ?? article.lang), on: model.target != nil)
        }
        .accessibilityLabel("Read in")
    }

    /// What the player reads with: one choice across Holos (Ukrainian), the natural voices and Apple's.
    enum VoicePick: Hashable { case holos(String), kokoro(String), natural(String), apple }

    /// The voice (the same settings as Settings › Voice), as native pickers so every choice gets the system's
    /// checkmark: Holos's two voices inline (Ukrainian only; download it from here too), the ten natural voices in
    /// a submenu that shows the one in use under its title, and Apple's. A change is heard at once.
    private func voiceMenu(_ session: ReadingSession) -> some View {
        let ukrainian = session.spokenLanguage == "uk"
        let english = session.spokenLanguage == "en"
        let useHolos = ukrainian && holos.usable
        let useKokoro = english && kokoro.usable
        let useNatural = natural.status == .installed && natural.enabled
        let current: VoicePick = useHolos ? .holos(holos.voice) : useKokoro ? .kokoro(kokoro.voice)
            : useNatural ? .natural(natural.voice) : .apple
        let name = switch current {
        case .holos(let id): "Holos · " + (HolosVoice.voices.first { $0.id == id }?.name ?? "")
        case .kokoro(let id): "Kokoro · " + (KokoroVoice.voices.first { $0.id == id }?.name ?? "")
        case .natural(let id): NaturalVoice.voices.first { $0.id == id }?.name ?? id
        case .apple: "Apple".localized
        }
        let pick = Binding<VoicePick>(get: { current }, set: { choice in
            switch choice {
            case .holos(let id): holos.enabled = true; holos.voice = id
            case .kokoro(let id): kokoro.enabled = true; kokoro.voice = id
            case .natural(let id):
                if ukrainian { holos.enabled = false }
                if english { kokoro.enabled = false }
                natural.enabled = true; natural.voice = id
            case .apple:
                if ukrainian { holos.enabled = false }
                if english { kokoro.enabled = false }
                natural.enabled = false
            }
            if session.state == .playing { session.jump(to: session.index) }
        })
        return Menu {
            if ukrainian {
                switch holos.status {
                case .installed:
                    // a submenu like the natural voices', showing the one in use under its title
                    Section {
                        Picker(selection: pick) {
                            ForEach(HolosVoice.voices, id: \.id) { Text($0.name).tag(VoicePick.holos($0.id)) }
                        } label: { Label("Holos (Beta)", systemImage: "waveform.badge.mic") }
                        .pickerStyle(.menu)
                    }
                case .downloading(let p):
                    Section("Holos (Beta)") {
                        Text(String(format: "Downloading… %lld%%".localized, Int(p * 100)))
                    }
                case .notInstalled, .failed:
                    Section("Holos (Beta)") {
                        Button("Download (\(HolosVoice.downloadMB) MB)", systemImage: "arrow.down.circle") { holos.download() }
                    }
                }
            }
            if english {
                switch kokoro.status {
                case .installed:
                    Section {
                        Picker(selection: pick) {
                            ForEach(KokoroVoice.voices, id: \.id) { Text($0.name).tag(VoicePick.kokoro($0.id)) }
                        } label: { Label("Kokoro (Beta)", systemImage: "waveform.badge.mic") }
                        .pickerStyle(.menu)
                    }
                case .downloading(let p):
                    Section("Kokoro (Beta)") {
                        Text(String(format: "Downloading… %lld%%".localized, Int(p * 100)))
                    }
                case .notInstalled, .failed:
                    Section("Kokoro (Beta)") {
                        Button("Download (\(KokoroVoice.downloadMB) MB)", systemImage: "arrow.down.circle") { kokoro.download() }
                    }
                }
            }
            Section {
                if natural.status == .installed {
                    Picker(selection: pick) {
                        ForEach(NaturalVoice.voices, id: \.id) { Text($0.name).tag(VoicePick.natural($0.id)) }
                    } label: { Label("Natural Voice", systemImage: "waveform") }
                    .pickerStyle(.menu)
                }
                Picker(selection: pick) {
                    Label("Apple Voice", systemImage: "apple.logo").tag(VoicePick.apple)
                } label: { EmptyView() }
                .pickerStyle(.inline)
            }
        } label: {
            PlayerChip(symbol: "person.wave.2", text: name)
        }
        // opened upwards from the bottom bar, iOS would list it bottom-up (Male 5 first): keep the written order
        .menuOrder(.fixed)
        .accessibilityLabel("Voice")
    }

    private func reader(_ session: ReadingSession) -> some View {
        // a split screen (iPhone Duo: a fold, or the large screen on its side): the text in one pane, the controls
        // in the other; else the controls float over the text's end, as on the phone
        Panes(share: 0.6) { split in readerText(session, split: split) } secondary: {
            controls(session)
                .readableColumn(scroll: false, maxWidth: 520)  // a long slider in a wide pane: kept to a hand's reach
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(alignment: .top) {
            LinearGradient(colors: [Color.brand.opacity(0.22), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5))
                .ignoresSafeArea()
        }
    }

    @ViewBuilder private func controls(_ session: ReadingSession) -> some View {
        if let recording = model.recording { recordingPlayer(session, recording) } else { player(session) }
    }

    private func readerText(_ session: ReadingSession, split: ReadableLayout.Split) -> some View {
        VStack(spacing: 0) {
            Group {
                // Now Playing: what's playing as a card (the site's initial, the title, where in it; a recording: its
                // date and length)
                if model.recording != nil {
                    NowPlayingCard(kind: ListenFacts.kind(model), title: "Recording".localized,
                                   subtitle: [model.recordedAt?.formatted(date: .abbreviated, time: .shortened),
                                              model.recordingDuration > 0 ? Self.clock(model.recordingDuration) : nil, queuePosition]
                                       .compactMap { $0 }.joined(separator: " · "))
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                } else if hasHeadline {
                    // as a recording's card: what it is, how long, where in the queue (the site and title are on the page)
                    NowPlayingCard(kind: ListenFacts.kind(model), title: HistoryView.name(.article),
                                   subtitle: [Self.clock(ListenFacts.duration(model, session)), queuePosition]
                                       .compactMap { $0 }.joined(separator: " · "))
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                } else {
                    NowPlayingCard(kind: ListenFacts.kind(model), title: title,
                                   subtitle: [model.url.flatMap(HistoryView.site), queuePosition].compactMap { $0 }.joined(separator: " · "))
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                }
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
            }
            .readableColumn(scroll: false)  // large screens: over the text's column
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        // while the slider is dragged: the sentence reading will start from, marked in the text
                        let target = scrubbing.map { session.place(at: $0) }
                        ForEach(Array(session.lines.enumerated()), id: \.offset) { i, original in
                            line(session, i, original, mark: target?.line == i ? target?.sentence : nil)
                                .id(i)
                                .onTapGesture { session.jump(to: i); if session.state != .playing { session.play() } }
                                // where the paragraph being read sits (for following its sentences)
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView(axis: .vertical)) } action: { f in
                                    if i == session.index { geo.lineTop = f.minY + geo.offset; geo.lineHeight = f.height }
                                }
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 28)   // clear of the fade at the end (fadingEdges)
                }
                .readableColumn()
                .scrollPosition($scroll)
                .onScrollGeometryChange(for: CGSize.self) { CGSize(width: $0.visibleRect.height, height: $0.contentOffset.y) } action: { _, g in
                    geo.visible = g.width; geo.offset = g.height
                }
                // scrolled by hand: the reading isn't followed for a few seconds, then the view glides back to it
                .onScrollPhaseChange { _, phase in
                    guard model.recording == nil else { return }
                    if phase == .interacting {
                        geo.handScrolledAt = .now
                        resumeFollowing?.cancel()
                    } else if phase == .idle, Date().timeIntervalSince(geo.handScrolledAt) < 1 {
                        resumeFollowing?.cancel()
                        resumeFollowing = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(ReaderGeometry.handPause))
                            guard !Task.isCancelled, session.state == .playing else { return }
                            withAnimation(.smooth(duration: 0.6)) { proxy.scrollTo(session.index, anchor: UnitPoint(x: 0.5, y: 0.08)) }
                            try? await Task.sleep(for: .seconds(0.7))
                            followSentence(session)
                        }
                    }
                }
                // a long paragraph: the sentence being read kept near the top as reading goes down it (checked twice
                // a second, from the same estimate as the slider)
                .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
                    guard model.recording == nil, session.state == .playing else { return }
                    let at = session.place(at: session.position(at: .now))
                    let s = at.line == session.index ? at.sentence : spoken
                    if s != spoken { spoken = s; followSentence(session) }
                }
                // the text runs on under the floating controls, fading out through a gradient as it reaches them
                // (no blur: the system's edge effect only blurred a short way up such tall controls)
                // (on the text alone, before the controls go on: masked after, the controls would fade too)
                // the waveform starts right at the controls' top: the fade ends there, not into them
                .fadingEdges(fade: 44, reach: 0, under: 0.12)
                // Liquid Glass: the controls float on the page as a bar, the faint trace of the text under them
                // softened by the system's edge, so the glass has something to bend
                .bottomBar {
                    if split == .single { controls(session).readableColumn(scroll: false) }
                }
                .softScrollEdge(.bottom)
                // the paragraph being read near the top, large, with what comes next below it (a recording: centred)
                .onChange(of: session.index) { _, i in
                    spoken = session.sentence
                    guard model.recording != nil || !geo.handHolding else { return }
                    withAnimation(.smooth) { proxy.scrollTo(i, anchor: model.recording == nil ? UnitPoint(x: 0.5, y: 0.08) : .center) }
                }
                // dragging the slider: the text follows the finger, paragraph by paragraph
                .onChange(of: scrubbing.map { session.line(at: $0) }) { _, line in
                    if let line { withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(line, anchor: .center) } }
                }
            }
        }
    }

    /// A paragraph taller than the view: the view scrolls to keep the sentence being read near its top (its place
    /// estimated from where the sentence starts in the paragraph's text). Not while the user scrolls by hand or drags
    /// the slider, nor for short paragraphs (they fit) or recordings (their text stays put).
    private func followSentence(_ session: ReadingSession) {
        guard model.recording == nil, scrubbing == nil, !geo.handHolding, geo.visible > 0,
              geo.lineHeight > geo.visible * 0.55, session.lines.indices.contains(session.index) else { return }
        let i = session.index
        let shown = (model.target == nil ? nil : session.translations[i]) ?? session.lines[i]
        guard !shown.isEmpty, let r = session.sentenceRange(spoken, inLine: i, shown: shown) else { return }
        let y = geo.lineTop + geo.lineHeight * Double(r.lowerBound) / Double(shown.count) - geo.visible * 0.12
        withAnimation(.smooth(duration: 0.6)) { scroll.scrollTo(y: max(0, y)) }
    }

    /// A line: the translation when reading translated (the original small under it), else the original.
    private func line(_ session: ReadingSession, _ i: Int, _ original: String, mark: Int? = nil) -> some View {
        let current = i == session.index && session.state != .finished
        // the paragraph playing sits on a soft card (when there are several to tell apart; a recording only while it
        // plays); every paragraph reads clearly in the same type, articles and recordings alike
        let recording = model.recording != nil
        let marked = current && session.lines.count > 1 && (!recording || session.state == .playing)
        let translated = model.target == nil ? nil : session.translations[i]
        let shown = translated ?? original
        let isTitle = i == 0 && !session.article.title.isEmpty
        // the headline: large and rounded, under the site it's from in small violet capitals (History's article colour)
        let font: Font = isTitle ? .system(.title, design: .rounded, weight: .bold) : .body
        let colour: Color = .primary
        // a paragraph longer than a screenful: the sentence being spoken stays in full colour, the rest dimmer,
        // so the place isn't lost on the card
        let reading = current && !recording && mark == nil && shown.count > 400 && ReadingSession.sentences(shown).count > 1
            ? session.sentenceRange(spoken, inLine: i, shown: shown) : nil
        return VStack(alignment: .leading, spacing: 6) {
            if isTitle, let site = session.article.url.flatMap(HistoryView.site) {
                Text(site.uppercased())
                    .font(.caption.weight(.semibold))
                    .kerning(1.2)
                    .foregroundStyle(HistoryView.color(.article))
            }
            Text(reading.map { Self.reading(shown, sentence: $0) }
                 ?? Self.marked(shown, range: mark.flatMap { session.sentenceRange($0, inLine: i, shown: shown) }))
                .font(font)
                .foregroundStyle(colour)
            if translated != nil {
                Text(original).font(.footnote).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // the paragraph being read sits on a soft brand-tinted card, easy to follow at a glance
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.07).opacity(marked ? 1 : 0),
                    in: .rect(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, -12)
        .contentShape(.rect)
        .animation(.smooth, value: marked)
    }


    /// The paragraph being read: the sentence being spoken in full colour, the rest of the paragraph dimmer.
    private static func reading(_ text: String, sentence range: Range<Int>) -> AttributedString {
        var out = AttributedString(text)
        out.foregroundColor = Color.primary.opacity(0.45)
        guard range.lowerBound < text.count else { return out }
        let start = out.index(out.startIndex, offsetByCharacters: range.lowerBound)
        let end = out.index(out.startIndex, offsetByCharacters: min(range.upperBound, text.count))
        out[start..<end].foregroundColor = Color.primary
        return out
    }

    /// The text with one sentence marked (where the slider will start reading): brand-tinted, full colour.
    private static func marked(_ text: String, range: Range<Int>?) -> AttributedString {
        var out = AttributedString(text)
        guard let range, range.lowerBound < text.count else { return out }
        let start = out.index(out.startIndex, offsetByCharacters: range.lowerBound)
        let end = out.index(out.startIndex, offsetByCharacters: min(range.upperBound, text.count))
        out[start..<end].backgroundColor = Color.brand.opacity(0.35)
        out[start..<end].foregroundColor = Color.primary
        return out
    }

    /// "Loading voice…" while a model loads, "Preparing speech…" while a line is generated and nothing plays yet.
    private func voiceStatus(_ session: ReadingSession) -> String? {
        guard session.state == .playing else { return nil }
        if case .loading(let p) = natural.engine, !(session.spokenLanguage == "uk" && holos.usable) {
            return String(format: "Loading voice… %lld%%".localized, Int(p * 100))
        }
        if holos.loading && session.spokenLanguage == "uk" { return "Loading voice…".localized }
        if kokoro.loading && session.spokenLanguage == "en" { return "Loading voice…".localized }
        if speaker.phase == .preparing { return "Preparing speech…".localized }
        return nil
    }

    private func player(_ session: ReadingSession) -> some View {
        VStack(spacing: 16) {
            // where we are: the bar, the time gone and the time left (estimated from the words and the speed)
            VStack(spacing: 6) {
                ReadingScrubber(session: session, scrubbing: $scrubbing)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let total = ListenFacts.duration(model, session)
                    let gone = total * min(max(scrubbing ?? session.position(at: context.date), 0), 1)
                    HStack {
                        Text(ListenFacts.clock(gone))
                        Spacer()
                        // what the voice is doing when nothing is heard yet: loading its model, or generating speech
                        if let busy = voiceStatus(session) {
                            HStack(spacing: 5) { ProgressView().controlSize(.mini); Text(busy) }
                                .transition(.opacity)
                        } else {
                            Label("On this iPhone", systemImage: "lock.fill")
                        }
                        Spacer()
                        Text("-" + ListenFacts.clock(total - gone))
                    }
                }
                .animation(.smooth, value: voiceStatus(session))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            // the transport, as Apple's players: plain previous/next, one solid play button between them
            HStack(spacing: 44) {
                trackButton(session, direction: -1)
                Button {
                    session.state == .playing ? session.pause() : session.play()
                } label: {
                    Image(systemName: session.state == .playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(width: 74, height: 74)
                        .background(Color.primary, in: Circle())
                        .contentShape(Circle())
                }
                .accessibilityLabel(session.state == .playing ? "Pause" : "Play")
                .sensoryFeedback(.impact(weight: .light), trigger: session.state == .playing)
                trackButton(session, direction: 1)
            }
            .foregroundStyle(.primary)

            // the reading's settings in one glass dock: speed, voice, language, save
            HStack(spacing: 0) {
                // 1× → 1.5× → 2× → 1×
                Button {
                    session.speed = session.speed >= 2 ? 1 : session.speed + 0.5
                } label: {
                    PlayerChip(symbol: "gauge.with.dots.needle.67percent",
                               text: session.speed == 1.5 ? "1.5×" : "\(Int(session.speed))×", on: session.speed != 1)
                }
                .accessibilityLabel("Speed")
                .accessibilityValue(String(format: "%.1f×", session.speed))
                .sensoryFeedback(.selection, trigger: session.speed)
                DockDivider()
                repeatChip
                // a recording is heard as it was said: no voice to pick, nothing to translate
                if model.recording == nil {
                    DockDivider()
                    voiceMenu(session)
                    DockDivider()
                    languageMenu(session.article)
                }
                if model.canSave {
                    DockDivider()
                    Button {
                        Task { await model.save() }
                    } label: {
                        if model.saving {
                            ProgressView().frame(width: 44, height: 40)
                        } else {
                            PlayerChip(symbol: model.saved ? "checkmark" : "square.and.arrow.down", text: nil, on: model.saved)
                        }
                    }
                    .disabled(model.saved || model.saving)
                    // never squeezed by a long voice name beside it: the voice chip shortens its text instead
                    .fixedSize()
                    .layoutPriority(1)
                    .accessibilityLabel(model.saved ? "Saved to History" : "Save to History")
                    .sensoryFeedback(.success, trigger: model.saved)
                }
            }
            .environment(\.playerChipInDock, true)
            .padding(.horizontal, 6)
            .frame(height: 44)
            .glass(in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }
}

/// The player's card: what's playing, as a podcast app shows an episode.
private struct NowPlayingCard: View {
    let kind: Dictation.Kind
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            ListenTile(kind: kind)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).lineLimit(2)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A thin line between the dock's settings.
private struct DockDivider: View {
    var body: some View { Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 18) }
}

private struct PlayerChipInDockKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// inside the player's glass dock: chips without glass of their own
    var playerChipInDock: Bool {
        get { self[PlayerChipInDockKey.self] }
        set { self[PlayerChipInDockKey.self] = newValue }
    }
}

/// A small glass capsule in the player: a symbol and an optional value, tinted when it's not the default.
private struct PlayerChip: View {
    let symbol: String
    let text: String?
    var on = false
    @Environment(\.playerChipInDock) private var inDock

    var body: some View {
        HStack(spacing: 5) {
            // an icon on its own is a little bigger, so it reads as a button of its own size
            Image(systemName: symbol).font(text == nil ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
            if let text {
                Text(text).font(.footnote.weight(.semibold)).lineLimit(1)
            }
        }
        .padding(.horizontal, text == nil ? 0 : 12)
        .frame(minWidth: text == nil ? (inDock ? 44 : 52) : 44)
        .frame(height: inDock ? 40 : 32)
        // in the dock: plain, its text blue when changed from the default; else its own glass, tinted then
        .foregroundStyle(inDock && on ? Color.brand : Color(uiColor: .label))
        .modifier(ChipGlass(inDock: inDock, on: on))
        .contentShape(.capsule)
    }
}

private struct ChipGlass: ViewModifier {
    let inDock: Bool
    let on: Bool
    func body(content: Content) -> some View {
        if inDock { content } else { content.glass(in: Capsule(), tint: on ? Color.brand.opacity(0.35) : nil, interactive: true) }
    }
}

/// How far through the article: a thick rounded bar, white in dark mode (black in light) on a faint track.
/// The player's slider over the whole text: it moves on smoothly inside a paragraph while reading (estimated),
/// and dragging it (or tapping) moves reading to the sentence there. Thicker while dragged, like the Music app's.
private struct ReadingScrubber: View {
    @ObservedObject var session: ReadingSession
    @Binding var scrubbing: Double?

    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 0.25, paused: session.state != .playing || scrubbing != nil)) { context in
                let value = scrubbing ?? session.position(at: context.date)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.15))
                    Capsule().fill(Color.primary)
                        .frame(width: max(scrubbing == nil ? 5 : 10, g.size.width * min(max(value, 0), 1)))
                }
                .frame(height: scrubbing == nil ? 5 : 10)
                .frame(maxHeight: .infinity)
                .animation(.smooth(duration: 0.2), value: scrubbing == nil)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { scrubbing = min(max($0.location.x / max(g.size.width, 1), 0), 1) }
                .onEnded { _ in
                    if let at = scrubbing { session.seek(to: at) }
                    scrubbing = nil
                })
        }
        .frame(height: 24)   // a finger-sized strip around the thin bar
        .padding(.vertical, -9)
        .sensoryFeedback(.selection, trigger: scrubbing.map { session.line(at: $0) })
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(Text(session.position(at: .now), format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: session.next()
            case .decrement: session.previous()
            @unknown default: break
            }
        }
    }
}


/// The reading view's geometry, kept out of SwiftUI's state: it changes with every scrolled frame, and storing it
/// as state would redraw the whole player each time.
private final class ReaderGeometry {
    /// the paragraph being read: its top in the scrolled content and its height
    var lineTop: CGFloat = 0
    var lineHeight: CGFloat = 0
    /// how far the view is scrolled, and how tall what it shows is
    var offset: CGFloat = 0
    var visible: CGFloat = 0
    /// when the user last scrolled by hand: the reading isn't followed for a few seconds after
    var handScrolledAt = Date.distantPast
    static let handPause: TimeInterval = 4
    var handHolding: Bool { Date().timeIntervalSince(handScrolledAt) < Self.handPause }
}
