import Foundation
import Testing
@testable import Hovir

/// Reading a History entry aloud: its saved text, no network.
@MainActor
struct SavedReadingTests {
    /// A saved article: its first block is the headline, the rest its paragraphs (as Save to History wrote it).
    @Test func savedArticleSplitsIntoTitleAndParagraphs() {
        let item = Dictation(text: "Trees\n\nOne.\n\nTwo.", date: Date(), lang: "en", duration: 0,
                             source: .web, url: URL(string: "https://example.com/trees"))
        let article = Article(saved: item)
        #expect(article.title == "Trees")
        #expect(article.paragraphs == ["One.", "Two."])
        #expect(article.lang == "en")
    }

    /// A dictation has no headline: all of it is read, nothing invented in front.
    @Test func dictationIsReadWithoutATitle() async {
        let item = Dictation(text: "Buy bread and milk.\n\nCall mum.", date: Date(), lang: "en", duration: 3)
        let voice = FakeVoice(autoFinish: true)
        let session = ReadingSession(article: Article(saved: item), target: nil, voice: voice, translator: FakeTranslator())
        session.play()
        await session.untilFinished()
        #expect(voice.spoken.map(\.text) == ["Buy bread and milk.", "Call mum."])
    }
}
