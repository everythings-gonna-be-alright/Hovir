import AVFoundation

/// Reads translations aloud with Apple's on-device voices: the best installed voice per language
/// (premium > enhanced > default; better ones are downloaded in iOS Settings › Accessibility ›
/// Spoken Content › Voices). Used by the app and the keyboard. Speaks only after the mic is closed,
/// so the voice is never transcribed back.
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()
    /// A better engine (the app's natural voice) gets first go; returns false to fall back to Apple's.
    var engine: ((_ text: String, _ lang: String) -> Bool)?
    var engineStop: (() -> Void)?

    private init() {
        // own audio session: the app's mic session may be torn down right after an utterance
        synth.usesApplicationAudioSession = false
    }

    /// lang: "uk" / "en"; nil = guessed from the script (Cyrillic -> Ukrainian).
    func speak(_ text: String, lang: String? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        let code = lang ?? (text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } ? "uk" : "en")
        if engine?(text, code) == true { return }
        speakSystem(text, lang: code)
    }

    /// Apple's voice only (also the natural voice's fallback when its model can't run).
    func speakSystem(_ text: String, lang code: String) {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        let u = AVSpeechUtterance(string: text)
        u.voice = Self.voice(for: code)
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        synth.speak(u)
    }

    func stop() {
        engineStop?()
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    var isSpeaking: Bool { synth.isSpeaking }

    private static func voice(for code: String) -> AVSpeechSynthesisVoice? {
        let prefix = code == "uk" ? "uk" : "en"
        let preferred = code == "uk" ? "uk-UA" : "en-US"
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(prefix) }
        return voices.max { a, b in
            (a.quality.rawValue, a.language == preferred ? 1 : 0) < (b.quality.rawValue, b.language == preferred ? 1 : 0)
        } ?? AVSpeechSynthesisVoice(language: preferred)
    }
}

extension Bridge {
    private static var speakURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)!.appendingPathComponent("speak-off")
    }

    /// Read translations aloud (app and keyboard). On unless turned off.
    static var speakTranslation: Bool {
        get { !FileManager.default.fileExists(atPath: speakURL.path) }
        set {
            if newValue { try? FileManager.default.removeItem(at: speakURL) }
            else { FileManager.default.createFile(atPath: speakURL.path, contents: Data()) }
        }
    }
}
