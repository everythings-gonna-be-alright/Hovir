import Foundation
import Testing
@testable import Hovir

/// The speech models: which one covers a language, pinned downloads, and unpacking them.
struct SpeechModelTests {
    @Test func modelForEachLanguage() {
        #expect(SpeechModel.model(for: "uk") == .enRuUk)
        #expect(SpeechModel.model(for: "en") == .enRuUk)       // English alone: the model inside the app
        #expect(SpeechModel.model(for: "es") == .enEsItPt)
        #expect(SpeechModel.model(for: "it") == .enEsItPt)
        #expect(SpeechModel.model(for: "pt") == .enEsItPt)
        #expect(SpeechModel.model(for: "fr") == .frDe)
        #expect(SpeechModel.model(for: "de") == .frDe)
    }

    /// A pair is recognized by the one model that has both languages.
    @Test func modelForPairs() {
        #expect(SpeechModel.model(forAll: ["uk", "en"]) == .enRuUk)
        #expect(SpeechModel.model(forAll: ["en", "es"]) == .enEsItPt)
        #expect(SpeechModel.model(forAll: ["fr", "de"]) == .frDe)
        #expect(SpeechModel.model(forAll: ["uk", "es"]) == nil)
    }

    @Test func downloadsArePinned() {
        for m in SpeechModel.allCases where !m.bundled {
            #expect(m.remote.absoluteString.contains(SpeechModel.commit))
            #expect(m.remote.host() == "raw.githubusercontent.com")
            #expect(m.sha256.count == 64)
            #expect(NetworkPolicy.allows(m.remote, for: .modelDownload))
        }
        #expect(SpeechModel.enRuUk.bundled)
    }

    /// gzip as tinyasr ships its models: header (with the file's name) + DEFLATE, unpacked by streaming.
    @Test func gunzip() throws {
        let gz = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/gz-sample.txt.gz")
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("gz-\(UUID().uuidString).txt")
        try Gunzip.file(gz, to: out)
        let text = try String(contentsOf: out, encoding: .utf8)
        #expect(text.count == 200 * "Hovir speech model test: Привіт, light.\n".count)
        #expect(text.hasPrefix("Hovir speech model test: Привіт, light.\n"))
        #expect(try DownloadIntegrity.sha256(of: out) == "4b061747fafc69c32d0b3e12c7b68ae076fb0a2832ae3f75cd9b52bc9dd1a29b")
    }

    @Test func notGzipIsRefused() {
        let bad = FileManager.default.temporaryDirectory.appendingPathComponent("not-\(UUID().uuidString).gz")
        try? Data("plain".utf8).write(to: bad)
        #expect(throws: Gunzip.Failure.self) {
            try Gunzip.file(bad, to: bad.appendingPathExtension("out"))
        }
    }

    /// Every pair can be heard: one model with both languages, or (across two models) each side's own.
    @Test func everyPairCanBeHeard() {
        for p in Bridge.allTranslatePairs {
            let l = Bridge.pairLangs(p.id)
            #expect(l.count == 2)
            #expect(SpeechModel.model(forAll: l) != nil || LanguageDetection.isCrossModel(p.id), "\(p.id)")
        }
        // Ukrainian pairs: direction by the alphabet
        #expect(Bridge.direction(text: "Привіт", detected: "pt", pair: "uk-pt")! == ("uk", "pt"))
        #expect(Bridge.direction(text: "Olá", detected: "uk", pair: "uk-pt")! == ("pt", "uk"))
        #expect(Bridge.translatePairs.contains { $0.id == "uk-en" })  // inside the app: always offered
    }

    /// The downloads come from the same tinyasr commit the library is built from (bump both together).
    @Test func commitMatchesTheBuildScript() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let script = try String(contentsOf: root.appendingPathComponent("scripts/build-tinyasr.sh"), encoding: .utf8)
        #expect(script.contains("commit=\(SpeechModel.commit)"))
        #expect(script.contains("model_sha256=\(SpeechModel.enRuUk.sha256)"))
    }

    /// A phrase's language: Cyrillic is Ukrainian, Latin the pair's other side (or the recognizer's, two Latin ones).
    @MainActor @Test func phraseLanguageByLetters() {
        #expect(PhraseFeed.lang(of: "Olá, tudo bem?", pair: "uk-pt") == "pt")
        #expect(PhraseFeed.lang(of: "Привіт", pair: "uk-pt") == "uk")
        #expect(PhraseFeed.lang(of: "Hello", pair: "uk-en") == "en")
        #expect(PhraseFeed.lang(of: "Hola", detected: "es", pair: "en-es") == "es")
        #expect(PhraseFeed.lang(of: "123", pair: "uk-pt") == nil)
    }
}
