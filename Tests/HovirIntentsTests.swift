import Foundation
import Testing
@testable import Hovir

/// Siri / Shortcuts: which pair "Translate into …" picks, and what "Read with Hovir" reads.
struct HovirIntentsTests {
    private let all = Bridge.allTranslatePairs.map(\.id)

    /// Your language is the app's, else Ukrainian, else English.
    @Test func translatePicksYourLanguage() {
        #expect(TranslateIntent.pair(with: "es", interface: "uk", available: all) == "uk-es")
        #expect(TranslateIntent.pair(with: "es", interface: "en", available: all) == "en-es")
        #expect(TranslateIntent.pair(with: "de", interface: "fr", available: all) == "fr-de")
        #expect(TranslateIntent.pair(with: "en", interface: "en", available: all) == "uk-en")   // English ⇄ … : Ukrainian
        #expect(TranslateIntent.pair(with: "uk", interface: "uk", available: all) == "uk-en")
        #expect(TranslateIntent.pair(with: "it", interface: "ja", available: all) == "uk-it")   // an app language Hovir lacks
    }

    /// Only a pair this iPhone can translate now.
    @Test func translateNeedsTheLanguageHere() {
        #expect(TranslateIntent.pair(with: "es", interface: "en", available: ["uk-en"]) == nil)
        #expect(TranslateIntent.pair(with: "es", interface: "uk", available: ["uk-en", "en-es"]) == "en-es")
    }

    @Test func readTellsLinksFromText() {
        #expect(ReadIntent.source("https://example.com/a") == .page(URL(string: "https://example.com/a")!))
        #expect(ReadIntent.source("  http://example.com  ") == .page(URL(string: "http://example.com")!))
        #expect(ReadIntent.source("see https://example.com") == .text("see https://example.com"))
        #expect(ReadIntent.source("ftp://example.com") == .text("ftp://example.com"))
        #expect(ReadIntent.source("Hello there") == .text("Hello there"))
        #expect(ReadIntent.source("   ") == nil)
    }
}
