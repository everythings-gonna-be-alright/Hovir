import Foundation
import Testing
@testable import Hovir

/// What the multilingual keyboard types when nothing was chosen: English and the iPhone's language.
struct KeyboardLanguagesTests {
    private let base = ["uk", "en"]                       // with the app
    private let all = ["uk", "en", "es", "it", "pt", "fr", "de"]

    @Test func englishAndTheLocalLanguage() {
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["uk-UA"], offered: base) == ["uk", "en"])
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["es-ES", "en"], offered: all) == ["es", "en"])
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["de-DE"], offered: all) == ["de", "en"])
    }

    /// An English iPhone: English only.
    @Test func englishAlone() {
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["en-US", "uk"], offered: all) == ["en"])
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["en-GB"], offered: base) == ["en"])
    }

    /// A Russian iPhone: Ukrainian (as the app's own language).
    @Test func russianMeansUkrainian() {
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["ru-UA"], offered: base) == ["uk", "en"])
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["ru"], offered: all) == ["uk", "en"])
    }

    /// The local language not here yet (its model not downloaded), or one Hovir doesn't type: English only.
    @Test func localNotHereYet() {
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["fr-FR"], offered: base) == ["en"])
        #expect(Bridge.defaultKeyboardLanguages(preferred: ["ja-JP"], offered: all) == ["en"])
        #expect(Bridge.defaultKeyboardLanguages(preferred: [], offered: all) == ["en"])
    }

    /// The welcome tour offers the iPhone's own language when it's one to download (Spanish, Italian, Portuguese,
    /// French, German); never Ukrainian or English (with the app), Russian (Ukrainian), or one Hovir doesn't speak.
    @Test func whoseLanguageIsOfferedOnTheWelcomePage() {
        #expect(Bridge.downloadableLocalLanguage(preferred: ["fr-FR", "en"]) == "fr")
        #expect(Bridge.downloadableLocalLanguage(preferred: ["pt-BR"]) == "pt")
        #expect(Bridge.downloadableLocalLanguage(preferred: ["es-419"]) == "es")
        #expect(Bridge.downloadableLocalLanguage(preferred: ["en-US", "fr"]) == nil)
        #expect(Bridge.downloadableLocalLanguage(preferred: ["uk-UA"]) == nil)
        #expect(Bridge.downloadableLocalLanguage(preferred: ["ru"]) == nil)
        #expect(Bridge.downloadableLocalLanguage(preferred: ["ja-JP"]) == nil)
    }

    /// The tour's Ukrainian voice (Holos) only for someone in Ukraine or with Ukrainian among the iPhone's languages.
    @Test func whoIsOfferedTheUkrainianVoice() {
        #expect(Bridge.offersUkrainianVoice(region: "UA", preferred: ["en-US"]))
        #expect(Bridge.offersUkrainianVoice(region: "PL", preferred: ["uk-PL"]))
        #expect(Bridge.offersUkrainianVoice(region: "DE", preferred: ["de-DE", "uk"]))
        #expect(!Bridge.offersUkrainianVoice(region: "US", preferred: ["en-US"]))
        #expect(!Bridge.offersUkrainianVoice(region: "FR", preferred: ["fr-FR", "en"]))
        #expect(!Bridge.offersUkrainianVoice(region: nil, preferred: []))
    }

    /// The tour's enhanced voices: Ukrainian (HolosTTS) as above, English (Kokoro, American voices) in the US; both
    /// for a Ukrainian speaker there; none elsewhere (the page is skipped, Settings › Voice has them all).
    @Test func whichEnhancedVoicesTheTourOffers() {
        #expect(Bridge.enhancedVoicesOffered(region: "UA", preferred: ["uk-UA"]) == ["uk"])
        #expect(Bridge.enhancedVoicesOffered(region: "US", preferred: ["en-US"]) == ["en"])
        #expect(Bridge.enhancedVoicesOffered(region: "US", preferred: ["uk-US", "en-US"]) == ["uk", "en"])
        #expect(Bridge.enhancedVoicesOffered(region: "GB", preferred: ["en-GB"]) == [])
        #expect(Bridge.enhancedVoicesOffered(region: "FR", preferred: ["fr-FR"]) == [])
        #expect(Bridge.enhancedVoicesOffered(region: nil, preferred: []) == [])
    }

    /// A download's languages don't all join the keyboard: only the iPhone's own (with English), when nothing
    /// was chosen yet. A Spanish iPhone getting Spanish, Italian, Portuguese: Spanish and English.
    @Test func aDownloadAddsOnlyTheLocalLanguage() {
        #expect(Bridge.keyboardLanguagesAfterDownload(chosen: nil, preferred: ["es-ES"], offered: ["uk", "en"],
                                                      downloaded: ["en", "es", "it", "pt"]) == ["es", "en"])
        // an English iPhone: English only, as before
        #expect(Bridge.keyboardLanguagesAfterDownload(chosen: nil, preferred: ["en-US"], offered: ["uk", "en"],
                                                      downloaded: ["fr", "de"]) == ["en"])
        // chosen by hand already: left as it is
        #expect(Bridge.keyboardLanguagesAfterDownload(chosen: ["uk", "en"], preferred: ["fr-FR"], offered: ["uk", "en"],
                                                      downloaded: ["fr", "de"]) == ["uk", "en"])
    }
}
