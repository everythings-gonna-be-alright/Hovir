import Foundation
import NaturalLanguage
import Testing
@testable import Hovir

/// The English voice's text side against Python's misaki (Fixtures/kokoro.json: Tools/tts-bench/kokoro_fixture.py):
/// the fallback network word for word, whole sentences as misaki reads them (Apple's tagger standing in for spaCy's),
/// and how phonemes are cut for the model.
struct KokoroTests {
    private final class Marker {}

    private struct Reference: Decodable {
        let words: [String: String]
        let sentences: [String: String]
    }

    private static let reference: Reference = {
        let url = Bundle(for: Marker.self).url(forResource: "Fixtures/kokoro", withExtension: "json")!
        return try! JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }()

    private static let g2p = try! EnglishG2P(british: false, dir: KokoroTTS.misakiDir)

    @Test func fallbackSpellsWordsAsTheReference() throws {
        let net = try MisakiFallback(dir: KokoroTTS.misakiDir)
        for (word, phonemes) in Self.reference.words.sorted(by: { $0.key < $1.key }) {
            #expect(net.spell(word) == phonemes, "\(word)")
        }
    }

    /// Apple's tagger has its model here (not in the simulator, where every word is "other")
    static let taggerWorks: Bool = {
        let s = "She read the book."
        let t = NLTagger(tagSchemes: [.lexicalClass]); t.string = s
        return t.tag(at: s.startIndex, unit: .word, scheme: .lexicalClass).0 == .pronoun
    }()

    @Test(.enabled(if: taggerWorks)) func readsSentencesAsMisakiDoes() {
        var same = 0, diffs = ""
        for (text, phonemes) in Self.reference.sentences.sorted(by: { $0.key < $1.key }) {
            let ours = Self.g2p.phonemize(text: text).0
            if ours == phonemes { same += 1 } else { diffs += " | \(text) misaki: \(phonemes) ours: \(ours)" }
        }
        // one differs on purpose: misaki garbles "7:30" (KokoroText.normalize says it first; not used here)
        #expect(same >= Self.reference.sentences.count - 1, "\(same) of \(Self.reference.sentences.count) the same\(diffs)")
    }

    @Test func smallWordsStayUnstressedWithoutTheTaggersModel() {
        let p = Self.g2p.phonemize(text: "Tomorrow at nine I have a meeting in the city.").0
        #expect(p == "təmˈɑɹO æt nˈIn ˌI hæv ɐ mˈiTɪŋ ɪn ðə sˈɪTi.", "\(p)")
    }

    @Test(.enabled(if: taggerWorks)) func homographsFollowTheirUse() {
        let p = Self.g2p.phonemize(text: "Please record the record in the log.").0
        #expect(p.contains("ɹəkˈɔɹd"), "\(p)")   // the verb
        #expect(p.contains("ɹˈɛkəɹd"))   // the noun
        // "read": the tense from its neighbours (the tagger gives none)
        #expect(Self.g2p.phonemize(text: "She read the book that I had read last year.").0 == "ʃˌi ɹˈɛd ðə bˈʊk ðæt ˌI hæd ɹˈɛd lˈæst jˈɪɹ.")
        #expect(Self.g2p.phonemize(text: "I read every day.").0 == "ˌI ɹˈid ˈɛvəɹi dˈA.")
        #expect(Self.g2p.phonemize(text: "Hello there.").0 == "həlˈO ðˈɛɹ.")
    }

    @Test func readsNumbersMoneyAndTimes() {
        // misaki's own readings (Python), where the port lost words
        #expect(Self.g2p.phonemize(text: "beyond 2027.").0 == "bijˈɑnd twˈɛnti twˈɛnti sˈɛvən.")
        #expect(Self.g2p.phonemize(text: "It costs $4.50, or more.").0 == "ˌɪt kˈɔsts fˈɔɹ dˈɑləɹz ænd fˈɪfti sˈɛnts, ɔɹ mˈɔɹ.")
        #expect(Self.g2p.phonemize(text: "the 21st.").0 == "ðə twˈɛnti fˈɜɹst.")
        #expect(Self.g2p.phonemize(text: "12%").0 == "twˈɛlv pəɹsˈɛnt")
        #expect(Self.g2p.phonemize(text: "It is 3.5 now").0 == "ˌɪt ɪz θɹˈi pYnt fˈIv nˈW")
        #expect(Self.g2p.phonemize(text: "2,500,000").0 == "tˈu mˈɪljᵊn fˈIv hˈʌndɹəd θˈWzᵊnd")
        #expect(Self.g2p.phonemize(text: "U.S. troops").0 == "jˌuˈɛs tɹˈups")
        #expect(Self.g2p.phonemize(text: "\"Yes,\" he said.").0.hasPrefix("\u{201C}"))
    }

    @Test func timesAreSaidInWords() {
        #expect(KokoroText.normalize("at 7:30 a.m.") == "at 7 30 a.m.")
        #expect(KokoroText.normalize("7:05 or 19:00") == "7 oh 5 or 19")
        #expect(KokoroText.normalize("ratio 3:2, score 10:1") == "ratio 3:2, score 10:1")
    }

    @Test func firstSentenceIsVoicedAlone() {
        let text = "First one. Second one is here. Third one too."
        #expect(KokoroText.textPieces(text) == ["First one.", "Second one is here. Third one too."])
        #expect(KokoroText.textPieces("Only one.") == ["Only one."])
        #expect(KokoroText.textPieces("  ") == [])
        let long = String(repeating: "A sentence of a fair length goes here. ", count: 30)
        #expect(KokoroText.textPieces(long).allSatisfy { $0.count <= 300 })
    }

    /// The voice itself, where it's installed (the simulator after a download): a sentence comes out as speech.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: KokoroVoice.dir.appendingPathComponent(KokoroTTS.model).path)))
    func speaksASentence() throws {
        let tts = try KokoroTTS(dir: KokoroVoice.dir)
        let audio = try tts.synthesize("The meeting moved to three o'clock on Tuesday.", voice: "af_heart")
        let seconds = Double(audio.count) / Double(tts.sampleRate)
        #expect(seconds > 1.5 && seconds < 5, "\(seconds) s")
        let loud = audio.reduce(0) { max($0, abs($1)) }
        #expect(loud > 0.05 && loud <= 1.5, "peak \(loud)")
        try? Self.wav(audio, rate: tts.sampleRate).write(to: FileManager.default.temporaryDirectory.appendingPathComponent("kokoro-test.wav"))
    }

    /// Every voice says Settings' preview out loud (the fp16 model gave NaN, silence, after "Hi!" in three of them).
    @Test(.enabled(if: FileManager.default.fileExists(atPath: KokoroVoice.dir.appendingPathComponent(KokoroTTS.model).path)))
    func everyVoiceSpeaksThePreview() throws {
        let tts = try KokoroTTS(dir: KokoroVoice.dir)
        for piece in KokoroText.textPieces("Hi! This is the new English voice. The meeting moved to three o'clock.") {
            for voice in KokoroVoice.voices {
                let audio = try tts.synthesize(piece, voice: voice.id)
                #expect(audio.reduce(0) { max($0, abs($1)) } > 0.05, "\(voice.name): \(piece)")
            }
        }
    }

    private static func wav(_ s: [Float], rate: Int) -> Data {
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + s.count * 2); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(s.count * 2)
        for x in s { withUnsafeBytes(of: Int16(max(-1, min(1, x)) * 32767).littleEndian) { d.append(contentsOf: $0) } }
        return d
    }

    @Test func paddingIsTrimmedToANaturalPause() {
        // 0.4 s of silence, 1 s of sound, 0.6 s of silence at 100 samples a second
        let audio = [Float](repeating: 0, count: 40) + [Float](repeating: 0.5, count: 100) + [Float](repeating: 0.001, count: 60)
        let out = KokoroText.trimSilence(audio, rate: 100)
        #expect(out.count == 10 + 100 + 25)
        #expect(out.first == 0 && out[10] == 0.5)
        #expect(KokoroText.trimSilence([0, 0.001, 0], rate: 100) == [0, 0.001, 0])  // nothing to go by
    }

    @Test func phonemesBecomeIDs() throws {
        let vocab: [Character: Int] = ["h": 50, "ə": 83, "l": 54, "ˈ": 156, "O": 31]
        #expect(KokoroText.ids("həlˈO❓", vocab: vocab) == [50, 83, 54, 156, 31])
    }

    @Test func shortPhonemesStayWhole() {
        #expect(KokoroText.pieces("həlˈO ðˈɛɹ.") == ["həlˈO ðˈɛɹ."])
        #expect(KokoroText.pieces("  ") == [])
    }

    @Test func longPhonemesAreCutAtTheBestMark() {
        // a sentence's end inside the limit wins over a later comma
        #expect(KokoroText.pieces("aaa bbb. ccc, ddd eee", limit: 15) == ["aaa bbb.", "ccc, ddd eee"])
        // no sentence end: a comma
        #expect(KokoroText.pieces("aaa, bbb ccc ddd", limit: 12) == ["aaa,", "bbb ccc ddd"])
        // only spaces
        #expect(KokoroText.pieces("aaaa bbbb cccc", limit: 10) == ["aaaa bbbb", "cccc"])
        // nothing to cut at: cut at the limit
        #expect(KokoroText.pieces("abcdefghij", limit: 4) == ["abcd", "efgh", "ij"])
        // every piece fits
        let long = String(repeating: "ðə kwˈɪk bɹˈWn fˈɑks, ", count: 60)
        #expect(KokoroText.pieces(long).allSatisfy { $0.count <= KokoroText.maxIDs })
    }
}
