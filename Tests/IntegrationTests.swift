import Foundation
import Testing
import UIKit
@testable import Hovir

/// Whole paths through the app, with its real parts working together (only the network, the voice and Apple's
/// translation stood in for): a voice message to text through the decoder and the speech model, a shared page
/// to an article read aloud, the share sheet and the keyboard handing over to the app, a Siri shortcut opening
/// the player. One at a time: they share the app's singletons (the dictation service, the queue, History).
@Suite(.serialized)
@MainActor
struct IntegrationTests {
    /// Runs `body` with dictation set to Automatic (Ukrainian and English), as on a fresh install, and puts back
    /// what was chosen.
    private func automatic<T>(_ body: () async throws -> T) async rethrows -> T {
        let saved = Bridge.langs
        Bridge.langs = ""
        defer { Bridge.langs = saved }
        return try await body()
    }

    // MARK: voice messages

    /// A Telegram / WhatsApp-style voice message (Opus in OGG, 48 kHz): decoded, resampled to 16 kHz, through the
    /// real en-ru-uk model; the words come out, and the language is told apart without being chosen.
    @Test func englishVoiceMessageBecomesText() async throws {
        let result = try await automatic {
            try await DictationService.shared.transcribeFile(Fixture.url("voice-en.ogg")) { _ in }
        }
        let text = result.text.lowercased()
        #expect(text.contains("weather"), "\(result.text)")
        #expect(text.contains("meeting"), "\(result.text)")
        #expect(result.lang == "en")
        #expect(result.duration > 2 && result.duration < 10)
    }

    /// A Voice Memos-style recording (AAC in M4A, 44.1 kHz), in Ukrainian, with progress reported to the end.
    @Test func ukrainianRecordingBecomesText() async throws {
        var progress: [Double] = []
        let result = try await automatic {
            try await DictationService.shared.transcribeFile(Fixture.url("voice-uk.m4a")) { progress.append($0) }
        }
        let text = result.text.lowercased()
        #expect(text.contains("погод"), "\(result.text)")
        #expect(text.contains("зустріч"), "\(result.text)")
        #expect(result.lang == "uk")
        #expect(!progress.isEmpty)
        #expect(progress == progress.sorted(), "progress only goes forward")
    }

    /// Not audio at all: a clear failure, not an empty transcript, and the service free for the next file.
    @Test func notAudioFailsCleanly() async throws {
        await #expect(throws: (any Error).self) {
            try await DictationService.shared.transcribeFile(Fixture.url("notmedia.txt")) { _ in }
        }
        let next = try await automatic {
            try await DictationService.shared.transcribeFile(Fixture.url("voice-en.ogg")) { _ in }
        }
        #expect(!next.text.isEmpty)
    }

    /// Memory short (MemoryRelief): the speech model let go between two files, the second loads it again and reads
    /// the same words.
    @Test func recognizerLetGoLoadsAgain() async throws {
        let first = try await automatic {
            try await DictationService.shared.transcribeFile(Fixture.url("voice-en.ogg")) { _ in }
        }
        DictationService.shared.releaseRecognizer()
        let second = try await automatic {
            try await DictationService.shared.transcribeFile(Fixture.url("voice-en.ogg")) { _ in }
        }
        #expect(!first.text.isEmpty)
        #expect(second.text == first.text)
    }

    // MARK: a shared page, read aloud

    /// A link shared from Safari: fetched (through the network policy's checks), its article found among the
    /// page's clutter, then read title first, paragraph by paragraph, to the end.
    @Test func sharedPageIsFetchedAndReadAloud() async throws {
        let url = URL(string: "https://news.example.com/story")!
        StubServer.serve(url, .init(headers: ["Content-Type": "text/html; charset=utf-8"],
                                    body: try Data(contentsOf: Fixture.url("article-en.html"))))
        let page = try await PageFetcher(session: StubServer.session).fetch(url)
        let article = try await ArticleExtractor().extract(page)
        #expect(!article.title.isEmpty)
        #expect(article.paragraphs.count >= 2)

        let voice = FakeVoice(autoFinish: true)
        let session = ReadingSession(article: article, target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await session.untilFinished()
        #expect(voice.spoken.map(\.text) == [article.title] + article.paragraphs)
        #expect(session.state == .finished)
    }

    /// The same page in a language the app's interface isn't in: read in translation, every line, in order.
    @Test func foreignPageIsReadTranslated() async throws {
        let article = Article(title: "Bäume", paragraphs: ["Eins.", "Zwei."], lang: "de", url: URL(string: "https://example.de")!)
        let target = ReadingSession.defaultTarget(forPageIn: article.lang, interface: "en")
        #expect(target == "en")
        let voice = FakeVoice(autoFinish: true)
        let session = ReadingSession(article: article, target: target, voice: voice, translator: FakeTranslator())
        session.play()
        await session.untilFinished()
        #expect(voice.spoken.map(\.text) == ["[en] Bäume", "[en] Eins.", "[en] Zwei."])
        #expect(voice.spoken.allSatisfy { $0.lang == "en" })
    }

    // MARK: handed over from the extensions

    /// Text shared from another app: the Share extension leaves it in the App Group inbox, the app takes it when
    /// it comes forward and it's playing in Listen, the full player up.
    @Test func sharedTextLandsInListen() throws {
        guard let inbox = SharedInbox.shared else { Issue.record("no App Group"); return }
        _ = inbox.take()  // anything left from before
        NowPlaying.shared.stop()
        let text = "Integration check \(UUID().uuidString.prefix(6)): a shared paragraph to listen to."
        try inbox.put(text: text)

        Incoming.shared.takeInbox()

        let queue = ListeningQueue.shared
        let landed = [queue.current].compactMap { $0 } + queue.upNext
        #expect(landed.contains { $0.source == .text(text) })
        #expect(NowPlaying.shared.expanded)
        #expect(inbox.take().isEmpty, "taken once")
        NowPlaying.shared.stop()
        if let i = queue.items.firstIndex(where: { $0.source == .text(text) }) { queue.remove(at: IndexSet(integer: i)) }
    }

    /// A phrase the keyboard dictated in another app while the app was closed: queued in the App Group, imported
    /// into History on the app's next look, marked as the keyboard's, imported only once.
    @Test func keyboardDictationLandsInHistory() {
        let history = HistoryStore.shared
        let text = "Keyboard integration \(UUID().uuidString.prefix(6))"
        Bridge.queueHistory(QueuedDictation(text: text, translation: nil, lang: "en", date: Date(), duration: 2))

        history.importFromKeyboard()
        let found = history.items.filter { $0.text == text }
        #expect(found.count == 1)
        #expect(found.first?.source == .keyboard)

        history.importFromKeyboard()
        #expect(history.items.filter { $0.text == text }.count == 1, "the queue is cleared once imported")
        found.forEach(history.delete)
    }

    // MARK: voice memos

    /// A memo: its recording kept in Documents/Memos, listed in History as a memo, transcribed on device into the
    /// same entry; deleting it deletes the recording too.
    @Test func voiceMemoKeepsAudioAndText() async throws {
        try FileManager.default.createDirectory(at: VoiceMemos.dir, withIntermediateDirectories: true)
        let name = "memo-test-\(UUID().uuidString.prefix(6)).ogg"
        try FileManager.default.copyItem(at: Fixture.url("voice-en.ogg"), to: VoiceMemos.url(name))
        let history = HistoryStore.shared

        let saved = Bridge.langs
        Bridge.langs = ""
        defer { Bridge.langs = saved }
        let id = try #require(await MemoRecorder.keep(name, duration: 4))

        let memo = try #require(history.items.first { $0.id == id })
        #expect(memo.kind == .voiceNote && memo.recording != nil)
        #expect(memo.audio == name)
        #expect(memo.text.lowercased().contains("weather"), "\(memo.text)")
        #expect(memo.lang == "en")
        #expect(FileManager.default.fileExists(atPath: VoiceMemos.url(name).path))

        history.delete(memo)
        #expect(!FileManager.default.fileExists(atPath: VoiceMemos.url(name).path), "the recording goes with it")
        #expect(!history.items.contains { $0.id == id })
    }

    /// A memo told in three parts with a pause between them (Ukrainian, macOS's Lesya voice) is saved in three
    /// paragraphs, each one part, every word as heard.
    @Test func voiceMemoIsSavedInParagraphs() async throws {
        try FileManager.default.createDirectory(at: VoiceMemos.dir, withIntermediateDirectories: true)
        let name = "memo-test-\(UUID().uuidString.prefix(6)).m4a"
        try FileManager.default.copyItem(at: Fixture.url("memo-three-topics-uk.m4a"), to: VoiceMemos.url(name))
        let history = HistoryStore.shared
        let saved = Bridge.langs
        Bridge.langs = ""
        defer { Bridge.langs = saved }
        let id = try #require(await MemoRecorder.keep(name, duration: 30))
        let memo = try #require(history.items.first { $0.id == id })
        defer { history.delete(memo) }

        let paragraphs = memo.text.components(separatedBy: "\n\n")
        #expect(paragraphs.count == 3, "\(memo.text)")
        #expect(paragraphs.first?.lowercased().contains("ринок") == true, "\(memo.text)")
        #expect(paragraphs.last?.lowercased().contains("книжк") == true, "\(memo.text)")
    }

    // MARK: Siri and Shortcuts

    /// "Read the clipboard with Hovir": the copied text plays in the player.
    @Test func readShortcutPlaysTheClipboard() async throws {
        NowPlaying.shared.stop()
        let text = "Shortcut integration \(UUID().uuidString.prefix(6)): read me aloud."
        var intent = ReadIntent()
        intent.input = text
        _ = try await intent.perform()
        #expect(ListeningQueue.shared.current?.source == .text(text))
        #expect(NowPlaying.shared.expanded)
        NowPlaying.shared.stop()
        let queue = ListeningQueue.shared
        if let i = queue.items.firstIndex(where: { $0.source == .text(text) }) { queue.remove(at: IndexSet(integer: i)) }
    }

    /// Nothing to read: Siri says so, nothing is opened.
    @Test func readShortcutWithNothingFails() async {
        NowPlaying.shared.stop()
        var intent = ReadIntent()
        intent.input = "   "
        let clip = UIPasteboardStash()
        defer { clip.restore() }
        await #expect(throws: HovirIntentError.self) { _ = try await intent.perform() }
        #expect(ListeningQueue.shared.current == nil)
    }
}

/// Empties the general pasteboard for a test and puts back what was there.
@MainActor
private struct UIPasteboardStash {
    private let items: [[String: Any]]
    init() {
        items = UIPasteboard.general.items
        UIPasteboard.general.items = []
    }
    func restore() { UIPasteboard.general.items = items }
}
