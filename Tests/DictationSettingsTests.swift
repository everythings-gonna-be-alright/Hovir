import Foundation
import Testing
@testable import Hovir

/// Settings › Dictation: word replacements and stopping after silence.
struct DictationSettingsTests {
    @Test func replacesWholeWordsWhateverTheirCapitals() {
        let list = [WordReplacement(from: "hover", to: "Hovir"), WordReplacement(from: "ховір", to: "Hovir")]
        #expect(Bridge.applyReplacements("I use hover and Hover daily", list) == "I use Hovir and Hovir daily")
        #expect(Bridge.applyReplacements("Пишу в ховір щодня", list) == "Пишу в Hovir щодня")
        // not inside a longer word
        #expect(Bridge.applyReplacements("hovercraft", list) == "hovercraft")
    }

    @Test func replacesPhrasesAndLeavesSpecialCharactersAlone() {
        let list = [WordReplacement(from: "c plus plus", to: "C++"), WordReplacement(from: "five dollars", to: "$5")]
        #expect(Bridge.applyReplacements("I write c plus plus", list) == "I write C++")
        #expect(Bridge.applyReplacements("it costs five dollars", list) == "it costs $5")
        #expect(Bridge.applyReplacements("nothing here", []) == "nothing here")
    }

    @Test func stopsAfterTheQuietLastsTheLimit() {
        var s = SilenceStop(limit: 3)
        do { let stop = s.feed(rms: 0.1, seconds: 1); #expect(!stop) }     // speech
        do { let stop = s.feed(rms: 0.001, seconds: 2); #expect(!stop) }   // 2 s quiet
        do { let stop = s.feed(rms: 0.1, seconds: 0.1); #expect(!stop) }   // speech again: starts over
        do { let stop = s.feed(rms: 0.001, seconds: 2.9); #expect(!stop) }
        do { let stop = s.feed(rms: 0.001, seconds: 0.1); #expect(stop) }  // 3 s
    }

    @Test func offNeverStops() {
        var s = SilenceStop(limit: 0)
        do { let stop = s.feed(rms: 0, seconds: 600); #expect(!stop) }
    }
}
