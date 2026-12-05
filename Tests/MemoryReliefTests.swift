import Foundation
import Testing
@testable import Hovir

/// What the app lets go when iOS warns about memory, or when it goes to the background (a suspended app that holds
/// less is killed later). Each part reloads by itself on next use; nothing in use is dropped.
struct MemoryReliefTests {
    private func parts(_ reason: MemoryRelief.Reason, session: DictationService.State = .off,
                       speaking: Bool = false) -> Set<MemoryRelief.Part> {
        MemoryRelief.parts(for: reason, session: session, speaking: speaking)
    }

    @Test func idleAppFreesEverything() {
        #expect(parts(.warning) == [.recognizer, .voices, .languageID])
        #expect(parts(.background) == [.recognizer, .voices, .languageID])
    }

    @Test func dictatingKeepsTheRecognizerAndLanguageID() {
        #expect(parts(.warning, session: .listening) == [.voices])
        #expect(parts(.warning, session: .finishing) == [.voices])
        #expect(parts(.background, session: .listening) == [.voices])
    }

    /// An open session between recordings: on a warning the recognizer goes (the next press loads it again); in the
    /// background it stays, the keyboard may be dictating through the app.
    @Test func anOpenSessionKeepsItsRecognizerInTheBackground() {
        #expect(parts(.warning, session: .idle) == [.recognizer, .voices, .languageID])
        #expect(parts(.background, session: .idle) == [.voices])
    }

    @Test func readingAloudKeepsTheVoices() {
        #expect(parts(.warning, speaking: true) == [.recognizer, .languageID])
        #expect(parts(.background, speaking: true) == [.recognizer, .languageID])   // an article read with the screen off
    }
}

/// tinylid's web view (its own process, ~10 MB plus WebKit's) let go when idle, built again on the next request.
@MainActor
struct LanguageIDReleaseTests {
    @Test func releasedWhenIdleAndBuiltAgain() async {
        let lid = LanguageID()
        #expect(await lid.predict([Float](repeating: 0.01, count: 16_000)) != nil)
        #expect(lid.release())
        #expect(lid.processID == nil)
        #expect(await lid.predict([Float](repeating: 0.01, count: 16_000)) != nil)
        #expect(lid.builds == 2)
    }

    @Test func keptWhileARequestWaits() async {
        let lid = LanguageID(page: LanguageIDTests.silent, timeout: .seconds(30))
        async let waiting = lid.predict([Float](repeating: 0.01, count: 16_000))
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!lid.release())
        #expect(lid.builds == 1)
        lid.contentProcessEnded()
        _ = await waiting
    }
}
