import Foundation
import Testing
@testable import Hovir

/// The main screen's big line: "Say something." for someone new, then a different invitation at each opening
/// ("Talk to me.", "How was your day?" in the evening…).
struct HomePromptsTests {
    @Test func someoneNewIsToldPlainly() {
        for turn in 0..<20 {
            for part in DayPart.allCases {
                #expect(HomePrompts.pick(turn: turn, dayPart: part, hasHistory: false) == HomePrompts.plain)
            }
        }
    }

    @Test func neverTheSameTwiceInARow() {
        // the day part may change between two openings too
        for part in DayPart.allCases {
            for next in DayPart.allCases {
                for turn in 0..<40 {
                    let a = HomePrompts.pick(turn: turn, dayPart: part, hasHistory: true)
                    let b = HomePrompts.pick(turn: turn + 1, dayPart: next, hasHistory: true)
                    #expect(a != b, "turn \(turn): \(part) → \(next)")
                }
            }
        }
    }

    @Test func everyPromptComesRoundAndTheTimeOfDayHasItsOwn() {
        for part in DayPart.allCases {
            let seen = Set((0..<HomePrompts.pool(part).count).map { HomePrompts.pick(turn: $0, dayPart: part, hasHistory: true) })
            #expect(seen == Set(HomePrompts.pool(part)))
            #expect(seen.isSuperset(of: HomePrompts.general))
        }
        #expect(HomePrompts.pool(.evening).contains("How was your day?"))
        #expect(!HomePrompts.pool(.morning).contains("How was your day?"))
    }

    /// Each one has every language the app speaks (the Ukrainian checked word for word).
    @Test func translated() throws {
        let all = Set(DayPart.allCases.flatMap(HomePrompts.pool))
        for lang in ["uk", "es", "it", "pt-BR", "pt", "fr", "de"] {
            guard let path = Bundle.main.path(forResource: lang, ofType: "lproj") else {
                Issue.record("no \(lang).lproj"); continue
            }
            let bundle = try #require(Bundle(path: path))
            for key in all {
                let text = bundle.localizedString(forKey: key, value: "∅", table: nil)
                #expect(text != "∅" && text != key, "\(lang): \(key)")
            }
        }
        let uk = try #require(Bundle.main.path(forResource: "uk", ofType: "lproj").flatMap(Bundle.init(path:)))
        #expect(uk.localizedString(forKey: "Talk to me.", value: nil, table: nil) == "Поговоріть зі мною.")
    }
}
