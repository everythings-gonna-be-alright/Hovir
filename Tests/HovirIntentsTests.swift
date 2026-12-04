import AppIntents
import Foundation
import Testing
import UIKit
@testable import Hovir

/// Siri / Shortcuts: which actions exist, where they run, which pair "Translate into …" picks, and what "Read with
/// Hovir" reads.
@MainActor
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

    /// Siri and Shortcuts offer five: Dictate, Translate, Read Aloud, Start Hovir, Stop Hovir.
    @Test func fiveShortcuts() {
        #expect(HovirShortcuts.appShortcuts.count == 5)
    }

    /// Start and Stop work without opening Hovir; the others bring it forward (the mic and the player are in it).
    @Test func whichActionsOpenTheApp() {
        #expect(!StartSessionIntent.openAppWhenRun)
        #expect(!StopSessionIntent.openAppWhenRun)
        #expect(DictateIntent.openAppWhenRun)
        #expect(TranslateIntent.openAppWhenRun)
        #expect(ReadIntent.openAppWhenRun)
    }

    /// Start and Stop are compiled into the widget extension too, whose copies do nothing (Start) or only signal
    /// the app (Stop). As Live Activity intents iOS runs them in the app; without that, Start Hovir did nothing.
    @Test func startAndStopRunInTheApp() {
        #expect((StartSessionIntent() as Any) is any LiveActivityIntent)
        #expect((StopSessionIntent() as Any) is any LiveActivityIntent)
        // starting the mic from the background is allowed only to an audio recording intent
        #expect((StartSessionIntent() as Any) is any AudioRecordingIntent)
    }

    /// "Read with Hovir" by voice with an empty clipboard: says there's nothing to read, opens no player.
    @Test func readWithNothingToRead() async {
        let pasteboard = UIPasteboard.general
        let saved = pasteboard.items
        defer { pasteboard.items = saved }
        pasteboard.items = []
        let intent = ReadIntent()
        intent.input = "   "
        await #expect(throws: HovirIntentError.self) { try await intent.perform() }
    }

    /// "Translate into …" a language this iPhone can't translate yet: asks to download it, starts nothing.
    @Test func translateWithoutTheLanguage() async {
        guard let missing = HovirLanguage.allCases.first(where: { TranslateIntent.pair(with: $0.rawValue) == nil }) else { return }
        let intent = TranslateIntent()
        intent.language = missing
        await #expect(throws: HovirIntentError.self) { try await intent.perform() }
        #expect(DictationService.shared.state == .off || DictationService.shared.state == .idle)
    }
}
