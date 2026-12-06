import Foundation
import Testing
@testable import Hovir

/// Reading an article aloud, paragraph by paragraph, optionally translated.
@MainActor
struct ReadingSessionTests {
    let article = Article(title: "Trees", paragraphs: ["One.", "Two.", "Three."], lang: "en",
                          url: URL(string: "https://example.com")!)

    /// Switching the language mid-article carries on from the sentence being read: the place worked out from where
    /// reading is lands back on that paragraph and sentence (not the paragraph's start, not the article's).
    @Test func whereReadingIsLandsOnItsSentence() {
        let long = Article(title: "", paragraphs: ["First one. Second one.", "Alpha here. Beta here. Gamma here."],
                           lang: "en", url: URL(string: "https://example.com")!)
        let session = ReadingSession(article: long, target: nil, voice: FakeVoice(autoFinish: false), translator: FakeTranslator())
        session.jump(to: 1, sentence: 2)
        let here = session.place(at: session.position(at: .now))
        #expect(here.line == 1)
        #expect(here.sentence == 2)
        session.jump(to: 0, sentence: 1)
        #expect(session.place(at: session.position(at: .now)) == (line: 0, sentence: 1))
    }

    @Test func readsTitleThenParagraphsInOrder() async {
        let voice = FakeVoice(autoFinish: true)
        let session = ReadingSession(article: article, target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await session.untilFinished()
        #expect(voice.spoken == [.init(text: "Trees", lang: "en"), .init(text: "One.", lang: "en"),
                                 .init(text: "Two.", lang: "en"), .init(text: "Three.", lang: "en")])
        #expect(session.state == .finished)
    }

    @Test func readsTranslationsInTheTargetLanguage() async {
        let voice = FakeVoice(autoFinish: true)
        let session = ReadingSession(article: article, target: "uk", voice: voice, translator: FakeTranslator())
        session.play()
        await session.untilFinished()
        #expect(voice.spoken.map(\.text) == ["[uk] Trees", "[uk] One.", "[uk] Two.", "[uk] Three."])
        #expect(voice.spoken.allSatisfy { $0.lang == "uk" })
    }

    @Test func sameLanguageIsNotTranslated() async {
        let translator = FakeTranslator()
        let session = ReadingSession(article: article, target: "en", voice: FakeVoice(autoFinish: true), translator: translator)
        session.play()
        await session.untilFinished()
        #expect(translator.calls == 0)
    }

    /// No language pack (or any translation error): the line is read as written, and the screen can say so.
    @Test func untranslatableLinesAreReadAsWrittenAndFlagged() async {
        let voice = FakeVoice(autoFinish: true)
        let session = ReadingSession(article: article, target: "uk", voice: voice, translator: FailingTranslator())
        #expect(session.translationFailed == false)
        session.play()
        await session.untilFinished()
        #expect(voice.spoken.first == .init(text: "Trees", lang: "en"))
        #expect(session.translationFailed)
    }

    @Test func pauseStopsAndPlayResumesTheSameParagraph() async {
        let voice = FakeVoice(autoFinish: false)
        let session = ReadingSession(article: article, target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await voice.waitForLine(1)        // the title…
        voice.finishLine()
        await voice.waitForLine(2)        // …read; now on "One."
        session.pause()
        #expect(session.state == .paused)
        #expect(voice.stops == 1)
        #expect(session.index == 1)
        session.play()
        await voice.waitForLine(3)
        #expect(voice.spoken.last?.text == "One.")   // "One." again, from its start
    }

    @Test func progressRunsFromZeroToOne() async {
        let voice = FakeVoice(autoFinish: false)
        let session = ReadingSession(article: article, target: nil, voice: voice, translator: FakeTranslator())
        #expect(session.progress == 0)
        session.play()
        await voice.waitForLine(1)
        voice.finishLine()
        await voice.waitForLine(2)
        #expect(session.progress == 0.25)   // 1 of 4 lines done
        session.jump(to: 3)
        await voice.waitForLine(3)          // now on the last line
        voice.finishLine()
        await session.untilFinished()
        #expect(session.progress == 1)
    }

    /// 1×, 1.5×, 2×: the voice speeds up at once, and stays that fast for the following lines.
    @Test func speedGoesToTheVoice() async {
        let voice = FakeVoice(autoFinish: true)
        let session = ReadingSession(article: article, target: nil, voice: voice, translator: FakeTranslator())
        #expect(session.speed == 1)
        session.speed = 2
        #expect(voice.speed == 2)
    }

    /// Save to History: the whole article, and when reading translated, the whole translation (lines not
    /// reached yet are translated for it), title first, paragraphs separated by blank lines.
    @Test func transcriptHoldsTheWholeArticleAndItsTranslation() async {
        let session = ReadingSession(article: article, target: "uk", voice: FakeVoice(autoFinish: false), translator: FakeTranslator())
        let saved = await session.transcript()
        #expect(saved.text == "Trees\n\nOne.\n\nTwo.\n\nThree.")
        #expect(saved.translation == "[uk] Trees\n\n[uk] One.\n\n[uk] Two.\n\n[uk] Three.")
        let plain = ReadingSession(article: article, target: nil, voice: FakeVoice(autoFinish: true), translator: FakeTranslator())
        #expect(await plain.transcript().translation == nil)
    }

    /// A page is read in its own language when it's the app's (interface) language, or Ukrainian or English;
    /// anything else is translated into the interface language when Hovir has it, else into English.
    @Test(arguments: [("uk", "en", nil), ("en", "uk", nil), ("de", "en", "en"), ("pl", "en", "en"), ("fr", "uk", "uk"),
                      ("es", "es", nil), ("fr", "fr", nil), ("pl", "de", "de"), ("it", "es", "es"), ("pl", "ja", "en"),
                      ("en", "de", nil)] as [(String, String, String?)])
    func startsInThePagesLanguageElseTheInterfaces(_ page: String, _ interface: String, _ target: String?) {
        #expect(ReadingSession.defaultTarget(forPageIn: page, interface: interface) == target)
    }

    /// The voice couldn't speak a line (no audio in the background, a failed model): the reader stops on that
    /// line instead of racing through the rest of the article in silence.
    @Test func aLineTheVoiceCouldNotSpeakPausesThereInsteadOfSkipping() async {
        let voice = FakeVoice(autoFinish: true)
        voice.failFrom = 2        // the title and "One." are spoken, then the voice fails
        let session = ReadingSession(article: article, target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await session.untilFinished()
        #expect(session.state == .paused)
        #expect(session.index == 2)               // still on "Two.", not at the end
        #expect(session.voiceFailed)
    }

    /// While a line is read, the next one is already being prepared (in the reading language), so there's no
    /// pause between paragraphs while the voice generates it.
    @Test func theNextLineIsPreparedWhileThisOneIsRead() async {
        let voice = FakeVoice(autoFinish: false)
        let session = ReadingSession(article: article, target: "uk", voice: voice, translator: FakeTranslator())
        session.play()
        await voice.waitForLine(1)                       // reading the title…
        await voice.waitForPrepared(1)
        #expect(voice.prepared.first == .init(text: "[uk] One.", lang: "uk"))   // …"One." is being prepared
        voice.finishLine()
        await voice.waitForLine(2)
        await voice.waitForPrepared(2)
        #expect(voice.prepared.last == .init(text: "[uk] Two.", lang: "uk"))
    }

    // MARK: inside a paragraph (the player's slider)

    let long = Article(title: "", paragraphs: ["First one. Second one. Third one. Fourth one.", "Next paragraph."],
                       lang: "en", url: nil)

    /// Dragged to the middle of a paragraph: reading starts at the sentence there, then goes on as usual.
    @Test func seekStartsInsideAParagraph() async {
        let voice = FakeVoice(autoFinish: false)
        let session = ReadingSession(article: long, target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await voice.waitForLine(1)
        // "First one. Second one. Third one. Fourth one." is 45 of 60 characters: 0.45 (27) lands in "Third one."
        session.seek(to: 0.45)
        await voice.waitForLine(2)
        #expect(voice.spoken.last?.text == "Third one. Fourth one.")
        #expect(session.index == 0)
        voice.finishLine()
        await voice.waitForLine(3)
        #expect(voice.spoken.last?.text == "Next paragraph.")   // the next one from its start
    }

    /// Paused, a seek only moves the place; play reads from there.
    @Test func seekWhilePausedWaitsForPlay() async {
        let voice = FakeVoice(autoFinish: false)
        let session = ReadingSession(article: long, target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await voice.waitForLine(1)
        session.pause()
        session.seek(to: 0.2)   // in "Second one."
        #expect(session.state == .paused)
        #expect(voice.spoken.count == 1)
        session.play()
        await voice.waitForLine(2)
        #expect(voice.spoken.last?.text == "Second one. Third one. Fourth one.")
    }

    /// Where the slider stands: the start of the sentence reading starts from, as a share of the whole text.
    @Test func positionFollowsTheSeek() async {
        let voice = FakeVoice(autoFinish: false)
        let session = ReadingSession(article: long, target: nil, voice: voice, translator: FakeTranslator())
        #expect(session.position(at: .now) == 0)
        session.seek(to: 0.45)
        // "Third one." starts at character 23 of 60
        #expect(abs(session.position(at: .now) - 23.0 / 60.0) < 0.001)
        session.seek(to: 0.9)
        #expect(session.index == 1)
        #expect(abs(session.position(at: .now) - 45.0 / 60.0) < 0.001)
    }

    /// The clock waits for the sound: while the voice still prepares a line ("Preparing speech…") the position
    /// stands still; it moves once audio actually plays.
    @Test func positionWaitsForTheSound() async {
        let voice = FakeVoice(autoFinish: false)
        voice.holdsSound = true
        let session = ReadingSession(article: long, target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await voice.waitForLine(1)
        let later = Date.now.addingTimeInterval(2)
        #expect(session.position(at: later) == 0, "preparing: no time has passed for the listener")
        voice.soundStarts()
        #expect(session.position(at: Date.now.addingTimeInterval(2)) > 0)
        session.pause()
    }

    /// The sentence the slider points at, and where it is in the text shown (original or translation).
    @Test func theSliderPointsAtASentence() {
        let session = ReadingSession(article: long, target: nil, voice: FakeVoice(autoFinish: true), translator: FakeTranslator())
        let at = session.place(at: 0.45)
        #expect(at.line == 0 && at.sentence == 2)
        let text = long.paragraphs[0]
        #expect(session.sentenceRange(2, inLine: 0, shown: text) == 23..<33)   // "Third one."
        let translated = "[uk] " + text
        #expect(session.sentenceRange(2, inLine: 0, shown: translated) == 28..<38)
    }

    /// Translated: the same share of the translation's sentences is read.
    @Test func seekInsideATranslatedParagraph() async {
        let voice = FakeVoice(autoFinish: false)
        let session = ReadingSession(article: long, target: "uk", voice: voice, translator: FakeTranslator())
        session.seek(to: 0.45)
        session.play()
        await voice.waitForLine(1)
        #expect(voice.spoken.last?.text == "Third one. Fourth one.")
    }

    @Test func nextAndPreviousMoveBetweenParagraphs() async {
        let voice = FakeVoice(autoFinish: false)
        let session = ReadingSession(article: article, target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await voice.waitForLine(1)        // the title
        session.next()
        await voice.waitForLine(2)
        #expect(voice.spoken.last?.text == "One.")
        session.next()
        await voice.waitForLine(3)
        #expect(voice.spoken.last?.text == "Two.")
        session.previous()
        await voice.waitForLine(4)
        #expect(voice.spoken.last?.text == "One.")
        #expect(session.state == .playing)
    }
}

/// The voice: records what it was asked to say. autoFinish: each line ends at once; else when the test says.
@MainActor
final class FakeVoice: ReadingVoice {
    struct Line: Equatable { var text: String; var lang: String }
    private(set) var spoken: [Line] = []
    private(set) var stops = 0
    var speed: Float = 1
    let autoFinish: Bool
    private var current: CheckedContinuation<Void, Never>?

    init(autoFinish: Bool) { self.autoFinish = autoFinish }

    /// from this line on (0-based count of lines asked for), saying fails
    var failFrom = Int.max

    /// holdsSound: say() hasn't made a sound yet (a natural voice still generating) until soundStarts()
    var holdsSound = false
    private var pendingSound: (() -> Void)?
    func say(_ text: String, lang: String, began: @escaping @MainActor () -> Void) async -> Bool {
        if holdsSound { pendingSound = began } else { began() }
        return await say(text, lang: lang)
    }
    func soundStarts() { pendingSound?(); pendingSound = nil }

    func say(_ text: String, lang: String) async -> Bool {
        spoken.append(Line(text: text, lang: lang))
        if spoken.count > failFrom { return false }
        if autoFinish { return true }
        await withCheckedContinuation { current = $0 }
        return true
    }

    func stop() {
        stops += 1
        current?.resume(); current = nil
    }

    /// the line being said ends by itself
    func finishLine() { current?.resume(); current = nil }

    private(set) var prepared: [Line] = []
    func prepare(_ text: String, lang: String) { prepared.append(Line(text: text, lang: lang)) }

    func waitForPrepared(_ n: Int) async {
        while prepared.count < n { await Task.yield() }
    }

    /// Waits until n lines have been started.
    func waitForLine(_ n: Int) async {
        while spoken.count < n { await Task.yield() }
    }
}

/// Translation: "[uk] One." style, counting calls.
@MainActor
final class FakeTranslator: ReadingTranslator {
    private(set) var calls = 0
    func translate(_ text: String, from: String, to: String) async throws -> String {
        calls += 1
        return "[\(to)] \(text)"
    }
}

@MainActor
final class FailingTranslator: ReadingTranslator {
    struct NoPack: Error {}
    func translate(_ text: String, from: String, to: String) async throws -> String { throw NoPack() }
}
