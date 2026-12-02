import Foundation
import Testing
@testable import Hovir

/// Ukrainian text -> phonemes for HolosTTS, checked against the reference Python tools (ipa-uk,
/// ukrainian-word-stress) on 220 real sentences: Tests/Fixtures/uk-phonemes-golden.json.
struct UkrainianPhonemesTests {
    struct Golden: Decodable {
        let text: String
        let stressed: String       // the full Python stressifier's output
        let ipa: String            // ipa-uk of that
        let dictStressed: String   // the on-device policy: dictionary, majority, one-vowel words
        let dictIpa: String
    }

    /// the test dictionary (this corpus's words) and the app's bundled neural accent model
    static func makeStress() throws -> UkrainianStress {
        try UkrainianStress(dictionary: Fixture.url("uk-stress-mini.trie"), accentor: try UkrainianAccentor.bundled())
    }

    static let golden: [Golden] = {
        let data = try! Data(contentsOf: Fixture.url("uk-phonemes-golden.json"))
        return try! JSONDecoder().decode([Golden].self, from: data)
    }()

    /// The IPA port matches ipa-uk character for character.
    @Test func ipaMatchesTheReference() {
        var wrong: [(String, String, String)] = []
        for g in Self.golden {
            let out = UkrainianIPA.transcribe(g.stressed)
            if out != g.ipa { wrong.append((g.stressed, g.ipa, out)) }
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(Self.golden.count) differ; first: \(wrong.prefix(3).map { "\n\($0.0)\n want \($0.1)\n got  \($0.2)" }.joined())")
    }

    /// Stress from the dictionary (the on-device policy: majority option, one-vowel words stressed) matches
    /// the reference exactly. The test dictionary holds just this corpus's words (uk-stress-mini.trie).
    @Test func stressMatchesTheReference() throws {
        let stress = try Self.makeStress()
        var wrong: [(String, String)] = []
        // sentences the author already stressed (Wikipedia: Со́няшник) are left out: Python's word pattern
        // splits a word at a combining accent and stresses the pieces again (Со́́няшник); see the test below
        for g in Self.golden where !g.text.unicodeScalars.contains("\u{301}") && stress.apply(g.text) != g.dictStressed {
            wrong.append((g.dictStressed, stress.apply(g.text)))
        }
        #expect(wrong.isEmpty, "\(wrong.count) differ; first: \(wrong.prefix(2).map { "\n want \($0.0)\n got  \($0.1)" }.joined())")
    }

    /// Text to phonemes, end to end, as the voice gets them.
    @Test func textBecomesTheReferencePhonemes() throws {
        let stress = try Self.makeStress()
        let wrong = Self.golden.filter { !$0.text.unicodeScalars.contains("\u{301}") && UkrainianIPA.transcribe(stress.apply($0.text)) != $0.dictIpa }
        #expect(wrong.isEmpty, "\(wrong.count) of \(Self.golden.count) differ")
    }

    /// A word the author already stressed keeps that stress, once.
    @Test func authorsStressIsKept() throws {
        let stress = try Self.makeStress()
        #expect(stress.apply("Со\u{301}няшник і то\u{301}чка") == "Со\u{301}няшник і\u{301} то\u{301}чка")
    }

    /// Words the dictionary doesn't have (surnames, names, new words) get their stress from the neural accent
    /// model (ukrainian-accentor), as on a computer: without it they were read unstressed and mispronounced.
    @Test(arguments: [("Безугла", "Безу\u{301}гла"), ("Шевченко", "Шевче\u{301}нко"), ("Ковальчук", "Ковальчу\u{301}к"),
                      ("Зеленський", "Зеле\u{301}нський"), ("Укрінформ", "Укрінфо\u{301}рм")])
    func unknownWordsAndSurnamesAreStressed(_ word: String, _ stressed: String) throws {
        #expect(try Self.makeStress().apply(word) == stressed)
    }

    /// A word the dictionary gives two accepted stresses (військо́вої / військово́ї) is read with one of them,
    /// the one the accent model finds likelier; a voice can't stress a word twice.
    @Test func aWordGetsOneStress() throws {
        let out = try Self.makeStress().apply("Військової служби військових частин.")
        for word in out.split(separator: " ") where !word.contains("-") {
            #expect(word.unicodeScalars.filter { $0 == "\u{301}" }.count <= 1, "\(word)")
        }
    }
}
