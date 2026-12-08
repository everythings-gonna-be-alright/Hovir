import Foundation
import Testing
@testable import Hovir

/// What the Ukrainian voice reads besides Ukrainian words: English words in Ukrainian letters (EnglishInUkrainian)
/// and the user's own readings (Pronunciations).
struct UkrainianReadingTests {
    static let acute = "\u{301}"

    // MARK: English words

    @Test(arguments: [
        ("ɪntˈɛliəs", "Intellias", "Інте\u{301}ліас"),
        ("lˈʌndən", "London", "Ло\u{301}ндон"),            // schwa and ʌ as spelled
        ("kəmpjˈuTəɹ", "computer", "комп'ю\u{301}тер"),     // an apostrophe before ю
        ("θˈɪŋkɪŋ", "thinking", "ті\u{301}нкінг"),          // ŋk: нк
        ("wˈɑʃɪŋtən", "Washington", "Ва\u{301}шінгтон"),
        ("ˈIfˌOn", "iPhone", "а\u{301}йфон"),               // a diphthong stressed on its first letter
        ("hɛlˈO", "hello", "гело\u{301}"),                  // h: г, the stress on the right syllable
        ("jˈɛs", "yes", "є\u{301}с"),                       // j and a vowel: one letter
    ])
    func englishPhonemesInUkrainianLetters(_ phonemes: String, _ spelling: String, _ expected: String) {
        #expect(EnglishInUkrainian.cyrillic(phonemes: phonemes, spelling: spelling) == expected)
    }

    @Test func abbreviationsLetterByLetterStressedOnTheLast() {
        #expect(EnglishInUkrainian.letters("IT") == "айті\u{301}")
        #expect(EnglishInUkrainian.letters("BBC") == "бібісі\u{301}")
        #expect(EnglishInUkrainian.isAbbreviation("IT"))
        #expect(EnglishInUkrainian.isAbbreviation("HTML"))     // no vowel
        #expect(!EnglishInUkrainian.isAbbreviation("NASA"))    // a word
        #expect(!EnglishInUkrainian.isAbbreviation("Intellias"))
        #expect(!EnglishInUkrainian.isAbbreviation("iPhone"))
    }

    @Test func onlyEnglishWordsChange() {
        let said = ["Intellias": "ɪntˈɛliəs"]
        let out = EnglishInUkrainian.apply("Один з аутсорсерів Intellias, а IT теж.") { said[$0] ?? "" }
        #expect(out == "Один з аутсорсерів Інте\u{301}ліас, а айті\u{301} теж.")
        #expect(EnglishInUkrainian.apply("Без англійських слів.") { _ in "x" } == "Без англійських слів.")
    }

    /// With misaki itself (the English voice's pronunciation, in the app): a word it knows and one it doesn't
    @Test func withTheEnglishPronunciation() throws {
        let g2p = try EnglishG2P(british: false, dir: KokoroTTS.misakiDir)
        let say = { (w: String) in g2p.phonemize(text: w).0 }
        #expect(EnglishInUkrainian.ukrainian("London", phonemes: say) == "Ло\u{301}ндон")
        let intellias = EnglishInUkrainian.ukrainian("Intellias", phonemes: say)
        #expect(intellias == "Інте\u{301}ліас", "\(intellias)")
        #expect(EnglishInUkrainian.ukrainian("Thompson", phonemes: say) == "То\u{301}мпсон")
        #expect(EnglishInUkrainian.ukrainian("NASA", phonemes: say) == "наса")
        // nothing Latin is left for the Ukrainian voice
        let out = EnglishInUkrainian.apply("Intellias, Google і Microsoft", phonemes: say)
        #expect(!out.contains { $0.isASCII && $0.isLetter }, "\(out)")
    }

    // MARK: the user's own readings

    @Test func ownReadingsReplaceWholeWordsAnyCapitals() {
        let list = [WordReplacement(from: "аутсорсерів", to: "аутсо\u{301}рсерів")]
        #expect(Pronunciations.apply("Аутсорсерів і аутсорсерів, не аутсорсерівський.", list)
                == "аутсо\u{301}рсерів і аутсо\u{301}рсерів, не аутсорсерівський.")
        #expect(Pronunciations.apply("нічого", []) == "нічого")
    }

    @Test func theStressInAReading() {
        #expect(Pronunciations.stressIndex("аутсо\u{301}рсерів") == 4)
        #expect(Pronunciations.stressIndex("аутсорсерів") == nil)
        #expect(Pronunciations.stressed("аутсорсерів", at: 4) == "аутсо\u{301}рсерів")
        #expect(Pronunciations.stressed("аутсо\u{301}рсерів", at: 0) == "а\u{301}утсорсерів")   // moved
        #expect(Pronunciations.stressed("аутсорсерів", at: 2) == "аутсорсерів")             // т: not a vowel
        #expect(Pronunciations.stressed("аутсо\u{301}рсерів", at: nil) == "аутсорсерів")
        #expect(Pronunciations.plain("аутсо\u{301}рсерів") == "аутсорсерів")
    }

    /// The reading's stress reaches the voice: the stress step keeps it, and it's what the phonemes stress
    @Test func aReadingsStressIsWhatTheVoiceSays() throws {
        let stress = try UkrainianPhonemesTests.makeStress()
        let list = [WordReplacement(from: "аутсорсерів", to: "аутсо\u{301}рсерів")]
        let ipa = UkrainianIPA.transcribe(stress.apply(Pronunciations.apply("аутсорсерів", list)))
        // the first vowel after the stress mark is о's
        let afterMark = ipa.split(separator: "ˈ", maxSplits: 1).last ?? ""
        #expect(ipa.contains("ˈ") && afterMark.first { "aɐɛeiɪuʊɔo".contains($0) } == "ɔ", "\(ipa)")
    }

    @Test func audioMadeAheadIsRemadeWhenAReadingChanges() {
        let a = Pronunciations.stamp([WordReplacement(from: "a", to: "b")])
        #expect(a != Pronunciations.stamp([WordReplacement(from: "a", to: "c")]))
        #expect(Pronunciations.stamp([]) == "")
    }
}
