import Foundation
import Testing
@testable import Hovir

/// The Voice Only keyboard's language tag: a tap goes MULTI → each language this iPhone dictates → MULTI.
struct VoiceLanguageCycleTests {
    let offered = ["uk", "en", "es"]

    @Test func fromMultiToTheFirstLanguage() {
        #expect(Bridge.nextKeyboardLanguage(after: Bridge.multiSlot, offered: offered) == "uk")
    }

    @Test func throughTheLanguagesInOrder() {
        #expect(Bridge.nextKeyboardLanguage(after: "uk", offered: offered) == "en")
        #expect(Bridge.nextKeyboardLanguage(after: "en", offered: offered) == "es")
    }

    @Test func afterTheLastBackToMulti() {
        #expect(Bridge.nextKeyboardLanguage(after: "es", offered: offered) == Bridge.multiSlot)
    }

    /// a language no longer here (its model deleted): back to the start
    @Test func aLanguageGoneStartsOver() {
        #expect(Bridge.nextKeyboardLanguage(after: "fr", offered: offered) == "uk")
    }

    @Test func goesRoundEveryChoiceOnce() {
        var seen: [String] = []
        var l = Bridge.multiSlot
        for _ in 0..<4 { l = Bridge.nextKeyboardLanguage(after: l, offered: offered); seen.append(l) }
        #expect(seen == ["uk", "en", "es", Bridge.multiSlot])
    }
}
