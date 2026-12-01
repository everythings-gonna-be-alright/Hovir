import Foundation

/// Says one line aloud; returns when it has been said or stopped.
@MainActor
protocol ReadingVoice: AnyObject {
    /// false: it couldn't be spoken (no audio, a voice that failed)
    func say(_ text: String, lang: String) async -> Bool
    func stop()
    /// 1 = normal; applies at once, to the line being said too
    var speed: Float { get set }
}

@MainActor
protocol ReadingTranslator: AnyObject {
    func translate(_ text: String, from: String, to: String) async throws -> String
}

/// Reads an article aloud: the title, then each paragraph in turn.
@MainActor
final class ReadingSession: ObservableObject {
    enum State: Equatable { case idle, playing, paused, finished }

    @Published private(set) var state: State = .idle
    /// the line being read (0: the title, when there is one)
    @Published private(set) var index = 0
    /// translated lines by index, as they arrive (shown under the originals)
    @Published private(set) var translations: [Int: String] = [:]
    /// some line couldn't be translated (no language pack, an error) and was read as written
    @Published private(set) var translationFailed = false
    /// the voice couldn't speak a line: reading stopped there (play() tries that line again)
    @Published private(set) var voiceFailed = false
    /// 1×, 1.5×, 2×
    @Published var speed: Float = 1 { didSet { voice.speed = speed } }

    let article: Article
    private let voice: ReadingVoice
    private let translator: ReadingTranslator
    private var target: String?
    private var reading: Task<Void, Never>?
    /// translations on their way, by line
    private var pending: [Int: Task<String?, Never>] = [:]

    /// the language it's read in
    var spokenLanguage: String { translating ? target! : article.lang }
    private var translating: Bool { target != nil && target != article.lang }

    /// The languages Hovir reads in (its voices and translation pairs).
    static let spokenLanguages: Set<String> = ["uk", "en"]

    /// What a page starts in: its own language when we speak it (nil: no translation), else English.
    nonisolated static func defaultTarget(forPageIn lang: String) -> String? {
        ["uk", "en"].contains(lang) ? nil : "en"
    }

    /// 0...1: the share of lines read
    var progress: Double { state == .finished ? 1 : Double(index) / Double(lines.count) }

    /// title + paragraphs
    var lines: [String] { (article.title.isEmpty ? [] : [article.title]) + article.paragraphs }

    init(article: Article, target: String?, voice: ReadingVoice, translator: ReadingTranslator) {
        self.article = article
        self.target = target
        self.voice = voice
        self.translator = translator
    }

    func play() {
        guard state != .playing else { return }
        if state == .finished { index = 0 }
        voiceFailed = false
        state = .playing
        reading = Task { [weak self] in await self?.readOn() }
    }

    /// Stops mid-line; play() reads that line again from its start.
    func pause() {
        guard state == .playing else { return }
        halt()
        state = .paused
    }

    func next() { jump(to: index + 1) }

    func previous() { jump(to: index - 1) }

    /// Jumps to a line; keeps reading from there if it was reading.
    func jump(to line: Int) {
        let wasPlaying = state == .playing
        halt()
        index = min(max(line, 0), lines.count - 1)
        if wasPlaying {
            state = .paused
            play()
        }
    }

    /// Stops for good (the screen closed).
    func stop() {
        halt()
        pending.values.forEach { $0.cancel() }
        state = .idle
    }

    private func halt() {
        reading?.cancel()
        reading = nil
        voice.stop()
    }

    /// The article as text, and its translation when reading translated (every line translated, including
    /// those not reached yet; a line that can't be translated stays as written). For saving to History.
    func transcript() async -> (text: String, translation: String?) {
        let text = lines.joined(separator: "\n\n")
        guard translating else { return (text, nil) }
        var out: [String] = []
        for i in lines.indices {
            out.append(await translation(i)?.value ?? lines[i])
        }
        return (text, out.joined(separator: "\n\n"))
    }

    /// Resolves when the last line has been read.
    func untilFinished() async {
        await reading?.value
    }

    /// The translation of line i, started once and shared; nil task when not translating.
    private func translation(_ i: Int) -> Task<String?, Never>? {
        guard translating, let to = target else { return nil }
        if let task = pending[i] { return task }
        let text = lines[i], from = article.lang
        let task = Task { [weak self] () -> String? in
            guard let self else { return nil }
            let out = try? await self.translator.translate(text, from: from, to: to)
            if let out { self.translations[i] = out } else if !Task.isCancelled { self.translationFailed = true }
            return out
        }
        pending[i] = task
        return task
    }

    private func readOn() async {
        while index < lines.count {
            let i = index
            // the next line is translated while this one is read, so there's no gap between them
            if i + 1 < lines.count { _ = translation(i + 1) }
            let translated = await translation(i)?.value
            if Task.isCancelled { return }
            // a line that couldn't be translated is read as it is, in its own language
            let spoken = await voice.say(translated ?? lines[i], lang: translated == nil ? article.lang : spokenLanguage)
            if Task.isCancelled { return }
            // never race on in silence: stop on the line that couldn't be said
            guard spoken else {
                voiceFailed = true
                state = .paused
                return
            }
            index += 1
        }
        state = .finished
    }
}
