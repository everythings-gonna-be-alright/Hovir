import Foundation
import Testing
@testable import Hovir

/// The tour's voices page offers every voice (Ukrainian, English, the Natural Voice for the other languages); the
/// ones for this iPhone come ticked.
struct TourVoicesTests {
    let natural: Set<String> = ["en", "es", "fr", "de", "uk", "ja"]

    func ticked(_ region: String?, _ preferred: [String]) -> Set<String> {
        Bridge.tourVoicesTicked(region: region, preferred: preferred, natural: natural)
    }

    @Test func ukrainianInUkraine() { #expect(ticked("UA", ["uk-UA"]) == ["uk"]) }

    @Test func englishInTheUS() { #expect(ticked("US", ["en-US"]) == ["en"]) }

    @Test func aUkrainianInTheUSGetsBoth() { #expect(ticked("US", ["uk-US", "en-US"]) == ["uk", "en"]) }

    /// the iPhone in a language only the Natural Voice reads: that one
    @Test func otherLanguagesTheNaturalVoice() {
        #expect(ticked("FR", ["fr-FR"]) == ["natural"])
        #expect(ticked("JP", ["ja-JP", "en-US"]) == ["natural"])
    }

    /// living in France with a Ukrainian iPhone: Ukrainian, and the Natural Voice for French
    @Test func theCountrysLanguageToo() {
        #expect(ticked("FR", ["uk-FR"]) == ["uk", "natural"])
    }

    /// English outside the US (Kokoro's voices are American): offered, not ticked
    @Test func britishEnglishNothingTicked() { #expect(ticked("GB", ["en-GB"]).isEmpty) }

    /// a language no voice reads: nothing ticked, all still offered
    @Test func noVoiceForItNothingTicked() { #expect(ticked("TH", ["th-TH"]).isEmpty) }
}

/// Keyboard recordings are kept as History entries: Record From › Main Screen and Keyboard needs Input History
/// (and History) on, and Input History off stops the keyboard's recordings.
struct KeyboardRecordingsTests {
    @Test func keyboardRecordingsNeedInputHistory() {
        #expect(Bridge.recordingNeedsHistory(.everywhere, history: true, inputHistory: false))
        #expect(Bridge.recordingNeedsHistory(.everywhere, history: false, inputHistory: true))
        #expect(!Bridge.recordingNeedsHistory(.everywhere, history: true, inputHistory: true))
    }

    @Test func mainScreenAloneDoesnt() {
        #expect(!Bridge.recordingNeedsHistory(.app, history: true, inputHistory: false))
        #expect(!Bridge.recordingNeedsHistory(.off, history: false, inputHistory: false))
    }

    /// Input History off: the keyboard's recordings stop, the main screen's go on
    @Test func inputHistoryOffKeepsTheMainScreen() {
        #expect(Bridge.recordingsWithoutInputHistory(.everywhere) == .app)
        #expect(Bridge.recordingsWithoutInputHistory(.app) == .app)
        #expect(Bridge.recordingsWithoutInputHistory(.off) == .off)
    }
}

/// The tour's voices in order: the voice for the country the iPhone is in first, then the other ticked ones, then
/// the rest (Ukrainian, English, other languages).
struct TourVoiceOrderTests {
    let natural: Set<String> = ["en", "es", "fr", "de", "uk", "ja"]

    func order(_ region: String?, ticked: Set<String>) -> [String] {
        Bridge.tourVoiceOrder(region: region, ticked: ticked, natural: natural)
    }

    @Test func ukraineUkrainianFirst() { #expect(order("UA", ticked: ["uk"]) == ["uk", "en", "natural"]) }

    /// a Ukrainian iPhone in the US: English first, where they live
    @Test func usEnglishFirst() { #expect(order("US", ticked: ["uk", "en"]) == ["en", "uk", "natural"]) }

    @Test func englishCountryEnglishFirst() { #expect(order("GB", ticked: []) == ["en", "uk", "natural"]) }

    /// France, Japan: the Natural Voice (it reads their language) first
    @Test func otherCountryNaturalFirst() {
        #expect(order("FR", ticked: ["natural"]) == ["natural", "uk", "en"])
        #expect(order("JP", ticked: ["uk"]) == ["natural", "uk", "en"])
    }

    /// a country whose language no voice reads, or none known: ticked first, then as listed
    @Test func unknownCountryTickedFirst() {
        #expect(order("TH", ticked: ["en"]) == ["en", "uk", "natural"])
        #expect(order(nil, ticked: []) == ["uk", "en", "natural"])
    }
}

/// The Natural Voice's row names the country's language first ("French, Spanish…" in France).
struct TourNaturalLanguagesTests {
    let natural: Set<String> = ["en", "es", "fr", "de", "uk", "ja", "pl"]

    @Test func theCountrysLanguageFirst() {
        #expect(Bridge.tourNaturalLanguages(region: "FR", natural: natural) == ["fr", "es"])
        #expect(Bridge.tourNaturalLanguages(region: "PL", natural: natural) == ["pl", "es"])
        #expect(Bridge.tourNaturalLanguages(region: "ES", natural: natural) == ["es", "fr"])
    }

    @Test func elsewhereSpanishAndFrench() {
        #expect(Bridge.tourNaturalLanguages(region: "UA", natural: natural) == ["es", "fr"])
        #expect(Bridge.tourNaturalLanguages(region: nil, natural: natural) == ["es", "fr"])
    }
}
