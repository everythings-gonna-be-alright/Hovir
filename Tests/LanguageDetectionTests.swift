import Testing
@testable import Hovir

/// Which side of a translation pair is speaking, from tinylid's probabilities, when the two languages are in
/// different speech models (Ukrainian ⇄ Portuguese): each side scores what its model recognizes.
struct LanguageDetectionTests {
    @Test func crossModelPairs() {
        #expect(LanguageDetection.isCrossModel("uk-pt"))
        #expect(LanguageDetection.isCrossModel("en-fr"))
        #expect(!LanguageDetection.isCrossModel("uk-en"))
        #expect(!LanguageDetection.isCrossModel("en-es"))
    }

    @Test func ukrainianSideIncludesRussianLookalikes() {
        let v = LanguageDetection.verdict(probs: ["uk": 0.55, "ru": 0.3, "pt": 0.05, "es": 0.02], pair: "uk-pt")
        #expect(v?.side == "uk")
        #expect((v?.share ?? 0) > 0.9)
    }

    @Test func portugueseSideIncludesItsModelsNeighbours() {
        let v = LanguageDetection.verdict(probs: ["pt": 0.5, "es": 0.25, "gl": 0.1, "uk": 0.05], pair: "uk-pt")
        #expect(v?.side == "pt")
    }

    /// English is in both models: it says nothing about which side speaks Ukrainian or Portuguese.
    @Test func sharedLanguagesDontCount() {
        let v = LanguageDetection.verdict(probs: ["en": 0.9, "uk": 0.04, "pt": 0.04], pair: "uk-pt")
        #expect(v == nil)  // too little left to judge by
    }

    @Test func englishCountsWhenItIsASide() {
        let v = LanguageDetection.verdict(probs: ["en": 0.8, "fr": 0.1], pair: "en-fr")
        #expect(v?.side == "en")
    }

    /// Sure enough to switch: very sure after 1 s, less after 2 s and 5 s (tinyasr's own web thresholds).
    @Test func checkpoints() {
        #expect(LanguageDetection.checkpoint(after: 0.8) == nil)
        #expect(LanguageDetection.checkpoint(after: 1.0)?.minShare == 0.85)
        #expect(LanguageDetection.checkpoint(after: 2.5)?.minShare == 0.75)
        #expect(LanguageDetection.checkpoint(after: 6)?.minShare == 0.6)
    }
}
