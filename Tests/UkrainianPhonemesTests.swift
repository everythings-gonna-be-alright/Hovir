import Foundation
import Testing
@testable import Hovir

/// Ukrainian text -> phonemes for HolosTTS. The IPA port is checked against the reference Python tool (ipa-uk) on
/// 220 real sentences (Tests/Fixtures/uk-phonemes-golden.json); stress: the dictionary where it has one answer, then
/// tinyAccent, which reads each word in its sentence (Tools/tts-bench/stress_bench.py measures it on stressed
/// audiobook text).
struct UkrainianPhonemesTests {
    struct Golden: Decodable {
        let text: String
        let stressed: String       // the full Python stressifier's output (ukrainian-word-stress, grammar parser)
        let ipa: String            // ipa-uk of that
    }

    /// tinyAccent alone, as before the dictionary is downloaded
    static func makeStress() throws -> UkrainianStress { try UkrainianStress(dictionary: nil) }
    /// with the test dictionary (this corpus's words and a few more: uk-stress-mini.trie)
    static func withDictionary() throws -> UkrainianStress { try UkrainianStress(dictionary: Fixture.url("uk-stress-mini.trie")) }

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

    /// Stress adds marks and changes nothing else: letters, case, apostrophes, punctuation.
    @Test func onlyStressMarksAreAdded() throws {
        let stress = try Self.makeStress()
        for g in Self.golden where !g.text.unicodeScalars.contains("\u{301}") {
            let out = stress.apply(g.text)
            #expect(out.replacingOccurrences(of: "\u{301}", with: "") == g.text)
        }
        #expect(stress.apply("") == "")
        #expect(stress.apply("п’ять м'ячів, Мар'яна!") .replacingOccurrences(of: "\u{301}", with: "") == "п’ять м'ячів, Мар'яна!")
    }

    /// Against the full Python stressifier (its dictionary and a grammar parser) on the 220 sentences: words of two
    /// or more vowels stressed on the same vowel. Not all: the reference is wrong in places too (йо́го, бу́ла,
    /// two stresses in зокре́ма́), and tinyAccent alone misses words the dictionary knows (Яро́слав).
    @Test(arguments: [(false, 0.92), (true, 0.95)])  // measured: 93.2%, 95.4%
    func mostlyAgreesWithTheReference(dictionary: Bool, share: Double) throws {
        let stress = try dictionary ? Self.withDictionary() : Self.makeStress()
        var same = 0, all = 0
        for g in Self.golden where !g.text.unicodeScalars.contains("\u{301}") {
            let want = g.stressed.split(separator: " "), got = stress.apply(g.text).split(separator: " ")
            guard want.count == got.count else { continue }
            for (w, o) in zip(want, got) where w.unicodeScalars.filter({ "аеєиіїоуюяАЕЄИІЇОУЮЯ".unicodeScalars.contains($0) }).count > 1 {
                all += 1; same += w == o ? 1 : 0
            }
        }
        #expect(all > 1500)
        #expect(Double(same) / Double(all) > share, "\(same) of \(all)")
    }

    /// The dictionary's one answer wins over tinyAccent's; marks already there stay; the rest is tinyAccent's.
    @Test func dictionaryFirst() throws {
        let stress = try Self.withDictionary()
        #expect(stress.hasDictionary)
        let out = stress.apply("Ярослав опікується аутсорсерів.")
        #expect(out == "Яросла\u{301}в опіку\u{301}ється аутсо\u{301}рсерів.", "\(out)")
    }

    /// A word the author already stressed keeps that stress, once; a word of one vowel is stressed on it, as
    /// in the text HolosTTS learned from.
    @Test func authorsStressIsKept() throws {
        let stress = try Self.makeStress()
        #expect(stress.apply("Со\u{301}няшник і то\u{301}чка") == "Со\u{301}няшник і\u{301} то\u{301}чка")
    }

    /// Words the old dictionary and accent model got wrong: loanwords (-ер), pronouns missing from the dictionary.
    @Test(arguments: [("аутсорсерів", "аутсо\u{301}рсерів"), ("менеджерів", "ме\u{301}неджерів"), ("бургер", "бу\u{301}ргер"),
                      ("йому", "йому\u{301}"), ("кого", "кого\u{301}"), ("грошей", "гро\u{301}шей")])
    func wordsOnceStressedWrong(_ word: String, _ stressed: String) throws {
        #expect(try Self.makeStress().apply("Він сказав: \(word).") == "Ві\u{301}н сказа\u{301}в: \(stressed).")
    }

    /// Names and surnames, and the user's example sentence.
    @Test(arguments: [("Шевченко", "Шевче\u{301}нко"), ("Ковальчук", "Ковальчу\u{301}к"), ("Зеленський", "Зеле\u{301}нський")])
    func surnamesAreStressed(_ word: String, _ stressed: String) throws {
        #expect(try Self.makeStress().apply(word) == stressed)
    }

    @Test func aSentence() throws {
        #expect(try Self.makeStress().apply("ШІ змінює бізнес-модель одного з найбільших аутсорсерів України.")
                .contains("найбі\u{301}льших аутсо\u{301}рсерів Украї\u{301}ни"))
    }

    /// The same spelling read by its sentence: гори (mountains) and гори (of the mountain).
    @Test func contextPicksTheReading() throws {
        let stress = try Self.makeStress()
        #expect(stress.apply("Високі гори вкриті снігом.").contains("го\u{301}ри"))
        #expect(stress.apply("З вершини гори видно все місто.").contains("гори\u{301}"))
    }

    /// One stress per word: a voice can't stress a word twice.
    @Test func aWordGetsOneStress() throws {
        let out = try Self.makeStress().apply("Військової служби військових частин.")
        for word in out.split(separator: " ") where !word.contains("-") {
            #expect(word.unicodeScalars.filter { $0 == "\u{301}" }.count <= 1, "\(word)")
        }
    }

    /// Both voices share one loaded model while either holds it.
    @Test func oneModelIsShared() throws {
        let a = try #require(TinyAccentModel.shared()), b = try #require(TinyAccentModel.shared())
        #expect(a === b)
    }
}
