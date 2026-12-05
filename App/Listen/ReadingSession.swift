import Foundation
import NaturalLanguage

/// Says one line aloud; returns when it has been said or stopped.
@MainActor
protocol ReadingVoice: AnyObject {
    /// false: it couldn't be spoken (no audio, a voice that failed)
    func say(_ text: String, lang: String) async -> Bool
    /// The same, telling when its sound actually starts (a natural voice may first generate the line for a while:
    /// the clock waits for the sound, not the request)
    func say(_ text: String, lang: String, began: @escaping @MainActor () -> Void) async -> Bool
    func stop()
    /// 1 = normal; applies at once, to the line being said too
    var speed: Float { get set }
    /// Get a line ready ahead of time (generate its audio), so say() of it starts at once.
    func prepare(_ text: String, lang: String)
    /// Which line say() is about to read, of all of them (a recording plays that line's share of its audio).
    func reading(line: Int, of lines: [String])
    /// 0...1: how far into the line being said, when the voice knows (a recording); nil: estimated from the time
    var lineProgress: Double? { get }
}

extension ReadingVoice {
    /// a voice that doesn't tell: its sound counts as started at once
    func say(_ text: String, lang: String, began: @escaping @MainActor () -> Void) async -> Bool {
        began()
        return await say(text, lang: lang)
    }
    func prepare(_ text: String, lang: String) {}
    func reading(line: Int, of lines: [String]) {}
    var lineProgress: Double? { nil }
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
    /// the sentence of the current line reading starts from (0: its start): set by seek, back to 0 at the next line
    @Published private(set) var sentence = 0
    /// when the voice was handed the current line (nil: not reading): the slider estimates its place inside it
    @Published private(set) var lineStarted: Date?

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

    /// What a page starts in: as written (nil) when it's in the app's language, Ukrainian or English; else
    /// translated into the app's language when Hovir has it, otherwise into English.
    nonisolated static func defaultTarget(forPageIn lang: String,
                                         interface: String = Bundle.main.preferredLocalizations.first ?? "en") -> String? {
        let ui = String(interface.prefix(2))
        // read as written: the app's own language, or Ukrainian / English (Hovir's two from the start)
        if lang == ui || ["uk", "en"].contains(lang) { return nil }
        // translated into the app's language when Hovir speaks it, else into English
        return ["uk", "en", "es", "it", "pt", "fr", "de"].contains(ui) ? ui : "en"
    }

    /// 0...1: the share of lines read
    var progress: Double { state == .finished ? 1 : Double(index) / Double(lines.count) }

    /// title + paragraphs
    var lines: [String] { (article.title.isEmpty ? [] : [article.title]) + article.paragraphs }

    // MARK: inside a line (the slider)

    /// A line's sentences (Apple's sentence tokenizer), each with where it starts in the line, in characters.
    nonisolated static func sentences(_ text: String) -> [(text: String, start: Int)] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var out: [(String, Int)] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let s = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { out.append((s, text.distance(from: text.startIndex, to: range.lowerBound))) }
            return true
        }
        return out.isEmpty ? [(text, 0)] : out
    }

    /// about how fast the voices read at 1×, in characters a second: for the slider's place inside a line
    static let charactersPerSecond = 14.0

    private var lengths: [Int] { lines.map(\.count) }

    /// 0...1: where reading is in the whole text, by characters: the lines before, the sentence it started from,
    /// and (while reading) an estimate of how far into the line the voice is.
    func position(at now: Date) -> Double {
        let lengths = self.lengths, total = max(lengths.reduce(0, +), 1)
        if state == .finished { return 1 }
        let i = min(index, lengths.count - 1)
        let before = lengths[..<i].reduce(0, +)
        let starts = Self.sentences(lines[i]).map(\.start)
        var inLine = Double(starts[min(sentence, starts.count - 1)])
        if state == .playing, let heard = voice.lineProgress {
            inLine = heard * Double(lengths[i])   // a recording knows where it is
        } else if state == .playing, let lineStarted {
            inLine += max(0, now.timeIntervalSince(lineStarted)) * Self.charactersPerSecond * Double(speed)
        }
        return (Double(before) + min(inLine, Double(lengths[i]))) / Double(total)
    }

    /// The line at a place in the whole text (0...1).
    func line(at fraction: Double) -> Int {
        let lengths = self.lengths, total = lengths.reduce(0, +)
        var p = Int((min(max(fraction, 0), 1) * Double(total)).rounded(.down)), line = 0
        while line < lengths.count - 1 && p >= lengths[line] { p -= lengths[line]; line += 1 }
        return line
    }

    /// The place at a point of the whole text (0...1): its line, and the sentence of that line it falls in.
    func place(at fraction: Double) -> (line: Int, sentence: Int) {
        let lengths = self.lengths, total = lengths.reduce(0, +)
        guard total > 0 else { return (0, 0) }
        var p = Int((min(max(fraction, 0), 1) * Double(total)).rounded(.down))
        var line = 0
        while line < lengths.count - 1 && p >= lengths[line] { p -= lengths[line]; line += 1 }
        let starts = Self.sentences(lines[line]).map(\.start)
        return (line, starts.lastIndex { $0 <= p } ?? 0)
    }

    /// Moves to a place in the whole text (0...1): the sentence there, in its line. Keeps reading if it was.
    func seek(to fraction: Double) {
        let at = place(at: fraction)
        jump(to: at.line, sentence: at.sentence)
    }

    /// Where a sentence of a line is in the text shown for it (the translation, when reading translated: the
    /// same share of its sentences), as a character range.
    func sentenceRange(_ sentence: Int, inLine line: Int, shown text: String) -> Range<Int>? {
        let own = Self.sentences(text)
        let k = text == lines[line] ? sentence
            : Int((Double(sentence) / Double(Self.sentences(lines[line]).count) * Double(own.count)).rounded())
        guard !own.isEmpty else { return nil }
        let s = own[min(k, own.count - 1)]
        return s.start..<(s.start + s.text.count)
    }

    init(article: Article, target: String?, voice: ReadingVoice, translator: ReadingTranslator) {
        self.article = article
        self.target = target
        self.voice = voice
        self.translator = translator
    }

    func play() {
        guard state != .playing else { return }
        if state == .finished { index = 0; sentence = 0 }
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

    /// Jumps to a line (from one of its sentences); keeps reading from there if it was reading.
    func jump(to line: Int, sentence: Int = 0) {
        let wasPlaying = state == .playing
        halt()
        index = min(max(line, 0), lines.count - 1)
        self.sentence = max(sentence, 0)
        if state == .finished { state = .paused }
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
        lineStarted = nil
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
            // the next line is prepared (its audio generated) while this one is read: no pause between them.
            // Started from a task, so it runs once say() below has already handed this line to the voice
            if i + 1 < lines.count {
                let next = i + 1
                Task { [weak self] in
                    guard let self, self.state == .playing, self.index == i else { return }
                    let t = await self.translation(next)?.value
                    guard self.state == .playing else { return }
                    self.voice.prepare(t ?? self.lines[next], lang: t == nil ? self.article.lang : self.spokenLanguage)
                }
            }
            var text = translated ?? lines[i]
            // started inside the line (the slider): from that sentence; translated, from the same share of its own
            if sentence > 0 {
                let own = Self.sentences(text), originals = Self.sentences(lines[i]).count
                let k = translated == nil ? sentence
                    : Int((Double(sentence) / Double(originals) * Double(own.count)).rounded())
                text = own[min(k, own.count - 1)...].map(\.text).joined(separator: " ")
            }
            // the clock runs from the line's first sound (not while its audio is still being made)
            lineStarted = nil
            voice.reading(line: i, of: lines)
            let spoken = await voice.say(text, lang: translated == nil ? article.lang : spokenLanguage) { [weak self] in
                guard let self, self.state == .playing, self.index == i else { return }
                self.lineStarted = .now
            }
            if Task.isCancelled { return }
            lineStarted = nil
            // never race on in silence: stop on the line that couldn't be said
            guard spoken else {
                voiceFailed = true
                state = .paused
                return
            }
            sentence = 0
            index += 1
        }
        state = .finished
    }
}
