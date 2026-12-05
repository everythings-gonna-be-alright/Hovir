import Testing
@testable import Hovir

/// Automatic (Ukrainian and English, one speech model): tinylid, not tinyasr's own guess, picks the language of each
/// sentence. tinyasr compared the two decodings' confidence and sometimes typed a Ukrainian sentence as English
/// nonsense; tinylid told them apart in every sample from 2 s (Tools/asr-bench quality.sh, Dec 2026).
struct LanguageWatchTests {
    private func audio(_ seconds: Double) -> [Float] { Array(repeating: 0.1, count: Int(seconds * 16_000)) }

    // MARK: the verdict, two languages of one model

    @Test func ukrainianIncludesItsLookalikes() {
        // tinylid often hears Ukrainian as Russian or Belarusian: neither is offered, both count for Ukrainian
        let v = LanguageDetection.verdict(probs: ["uk": 0.4, "ru": 0.35, "be": 0.1, "en": 0.05], among: ["uk", "en"])
        #expect(v?.side == "uk")
        #expect((v?.share ?? 0) > 0.9)
    }

    @Test func englishWins() {
        let v = LanguageDetection.verdict(probs: ["en": 0.9, "uk": 0.03, "ru": 0.02], among: ["uk", "en"])
        #expect(v?.side == "en")
        #expect((v?.share ?? 0) > 0.9)
    }

    @Test func neitherLanguageIsUnsure() {
        #expect(LanguageDetection.verdict(probs: ["de": 0.9, "uk": 0.05, "en": 0.05], among: ["uk", "en"]) == nil)
    }

    // MARK: the watch

    @Test func startsInTheGivenLanguageAndWaitsForASecond() {
        var w = LanguageWatch(langs: ["uk", "en"], start: "uk")
        #expect(w.lang == "uk")
        w.heard(audio(0.5))
        #expect(w.due() == nil)
        w.heard(audio(0.6))
        let check = w.due()
        #expect(check?.clip.count == Int(1.1 * 16_000))
        #expect(check?.minShare == 0.85)
        #expect(w.due() == nil)   // asked once per checkpoint
    }

    @Test func sameLanguageSettles() {
        var w = LanguageWatch(langs: ["uk", "en"], start: "uk")
        w.heard(audio(1))
        let check = w.due()!
        #expect(w.answer(["uk": 0.9, "en": 0.05], minShare: check.minShare) == nil)
        w.heard(audio(5))
        #expect(w.due() == nil)   // settled until the next sentence
    }

    @Test func otherLanguageSwitchesWithTheSentenceSoFar() {
        var w = LanguageWatch(langs: ["uk", "en"], start: "uk")
        w.heard(audio(1.2))
        let check = w.due()!
        let replay = w.answer(["en": 0.95, "uk": 0.02], minShare: check.minShare)
        #expect(replay?.lang == "en")
        #expect(replay?.audio.count == Int(1.2 * 16_000))   // decoded again in English
        #expect(w.lang == "en")
        #expect(w.due() == nil)
    }

    /// A switch isn't final: the next checkpoint hears more and can switch back. tinylid heard the first second of
    /// a Ukrainian sentence (Lesya, «Сім'я з п'ятьма…») as 91 % English and 2 s of it as 100 % Ukrainian.
    @Test func aSwitchIsCheckedAgain() {
        var w = LanguageWatch(langs: ["uk", "en"], start: "uk")
        w.heard(audio(1))
        #expect(w.answer(["en": 0.91, "uk": 0.09], minShare: w.due()!.minShare)?.lang == "en")
        w.heard(audio(1))
        let back = w.answer(["uk": 0.6, "ru": 0.4], minShare: w.due()!.minShare)
        #expect(back?.lang == "uk")
        #expect(back?.audio.count == 2 * 16_000)   // the whole sentence again
        #expect(w.lang == "uk")
        w.heard(audio(3))
        #expect(w.due() != nil)                    // that switch is checked again too, at 5 s
    }

    @Test func notSureEnoughWaitsForMore() {
        var w = LanguageWatch(langs: ["uk", "en"], start: "uk")
        w.heard(audio(1))
        let first = w.due()!
        #expect(w.answer(["en": 0.6, "uk": 0.4], minShare: first.minShare) == nil)   // 60% < 85% at 1 s
        #expect(w.lang == "uk")
        w.heard(audio(1))
        let second = w.due()!
        #expect(second.minShare == 0.75)
        #expect(w.answer(["en": 0.9, "uk": 0.05], minShare: second.minShare)?.lang == "en")
    }

    /// A committed sentence starts a new check, on the speech after its last word (its end, in the session's time).
    @Test func eachSentenceIsCheckedOnItsOwn() {
        var w = LanguageWatch(langs: ["uk", "en"], start: "uk")
        w.heard(audio(1))
        let check = w.due()!
        _ = w.answer(["uk": 0.95], minShare: check.minShare)
        w.heard(audio(3))
        w.committed(endingAt: 3.5)            // the sentence ended 3.5 s in; 0.5 s of the next one heard since
        #expect(w.due() == nil)
        w.heard(audio(0.7))
        let next = w.due()!
        #expect(next.clip.count == Int(1.2 * 16_000))
        let replay = w.answer(["en": 0.95], minShare: next.minShare)
        #expect(replay?.audio.count == Int(1.2 * 16_000))
        // the new session starts where that sentence did: its commit times count from there
        w.heard(audio(2))
        w.committed(endingAt: 2.0)
        w.heard(audio(1))
        #expect(w.due()?.clip.count == Int(2.2 * 16_000))
    }

    /// Once settled, only a few seconds are kept (enough for the next sentence's start), not the whole monologue.
    @Test func keepsLittleWhenSettled() {
        var w = LanguageWatch(langs: ["uk", "en"], start: "uk")
        w.heard(audio(1))
        _ = w.answer(["uk": 0.95], minShare: w.due()!.minShare)
        for _ in 0..<60 { w.heard(audio(1)) }
        #expect(w.kept <= Int(LanguageWatch.keepWhenSettled * 16_000))
        w.committed(endingAt: 60.5)           // half a second before the end
        w.heard(audio(0.5))
        #expect(w.due()?.clip.count == 16_000)
    }
}
