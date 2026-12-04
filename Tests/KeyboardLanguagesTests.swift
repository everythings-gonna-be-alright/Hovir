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
}
