import Foundation
import Testing
@testable import Hovir

/// tinylid runs in a hidden web view, which iOS may kill (memory) and which may fail to load or stop answering. Each
/// request must still come back (nil: no answer), and the next one must get a working tinylid again: before, a dead
/// web view left every later check waiting forever (Automatic stopped switching language until the app restarted;
/// a file's transcription waited at each sentence).
@MainActor
struct LanguageIDTests {
    /// a page that loads but never answers
    static let silent = """
    <!doctype html><script>
    const lid = { predict(id, b64) {} };
    webkit.messageHandlers.lid.postMessage({ type: "ready", langs: ["uk", "en"] });
    </script>
    """
    /// a page whose model doesn't load
    static let broken = """
    <!doctype html><script>webkit.messageHandlers.lid.postMessage({ type: "error", text: "no model" });</script>
    """

    private func speech(_ seconds: Double) -> [Float] {
        (0..<Int(seconds * 16_000)).map { i in Float(sin(Double(i) * 0.07) * 0.2) }
    }

    @Test func answersWithTheBundledModel() async {
        let lid = LanguageID()
        let probs = await lid.predict(speech(1))
        #expect(probs?.count == 60)
        #expect(probs?["uk"] != nil)
    }

    @Test func noAnswerInTimeIsNil() async {
        let lid = LanguageID(page: Self.silent, timeout: .milliseconds(300))
        let start = Date()
        #expect(await lid.predict(speech(1)) == nil)
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test func aPageThatFailsToLoadIsNilAtOnce() async {
        let lid = LanguageID(page: Self.broken, timeout: .seconds(30))
        let start = Date()
        #expect(await lid.predict(speech(1)) == nil)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    /// The web view's process ended mid-request: that request is nil now, and the next builds a new web view.
    @Test func aKilledWebViewIsRebuilt() async {
        let lid = LanguageID(page: Self.silent, timeout: .seconds(30))
        async let first = lid.predict(speech(1))
        try? await Task.sleep(for: .milliseconds(500))
        let start = Date()
        lid.contentProcessEnded()
        #expect(await first == nil)
        #expect(Date().timeIntervalSince(start) < 1)
        #expect(lid.builds == 1)
        lid.prepare()
        #expect(lid.builds == 2)
    }

    /// The web view's process really killed (the simulator's processes are the Mac's): tinylid answers again within
    /// a request or two. WebKit's notice usually rebuilds it at once; when it comes late (seen in a few runs), the
    /// next request runs out of time and the one after builds a new web view.
    @Test func aReallyKilledWebViewRecovers() async throws {
        let lid = LanguageID(timeout: .seconds(2))
        #expect(await lid.predict(speech(1)) != nil)
        let pid = try #require(lid.processID)
        #expect(kill(pid, SIGKILL) == 0)
        var answer: [String: Float]?
        for _ in 0..<3 where answer == nil {
            let start = Date()
            answer = await lid.predict(speech(1))
            #expect(Date().timeIntervalSince(start) < 3.5)   // never longer than the time limit
        }
        #expect(answer?.count == 60)
        #expect(lid.builds >= 2)
    }

    /// After a few failures in a row it rests: no web view rebuilt for every phrase while it can't work.
    @Test func restsAfterRepeatedFailures() async {
        let lid = LanguageID(page: Self.broken, timeout: .seconds(30), rest: 60)
        for _ in 0..<LanguageID.maxFailures { #expect(await lid.predict(speech(1)) == nil) }
        #expect(lid.builds == LanguageID.maxFailures)
        #expect(await lid.predict(speech(1)) == nil)
        #expect(lid.builds == LanguageID.maxFailures)   // resting: nothing built
    }
}
