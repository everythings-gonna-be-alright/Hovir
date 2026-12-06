import AVFoundation

/// Reads translations aloud with Apple's on-device voices: the best installed voice per language
/// (premium > enhanced > default; better ones are downloaded in iOS Settings › Accessibility ›
/// Spoken Content › Voices). Used by the app and the keyboard. Speaks only after the mic is closed,
/// so the voice is never transcribed back.
@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()

    enum Phase: Equatable { case idle, preparing, speaking }
    /// What is being read aloud right now (the text as passed to speak), and how far along: a speak button
    /// shows "preparing" while the natural voice is generating, "speaking" while audio plays.
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var current: String?
    /// A better engine (the app's natural voice) gets first go; returns false to fall back to Apple's.
    var engine: ((_ text: String, _ lang: String) -> Bool)?
    var engineStop: (() -> Void)?
    /// tells the better engine the new speed
    var engineSpeed: ((Float) -> Void)?

    /// 1 = normal, up to 2 (Listen & Translate's speed control). The natural voice follows at once; Apple's
    /// voice from its next line.
    var speed: Float = 1 {
        didSet { engineSpeed?(speed) }
    }

    private override init() {
        super.init()
        // own audio session: the app's mic session may be torn down right after an utterance
        synth.usesApplicationAudioSession = false
        synth.delegate = self
    }

    /// this text is the one being prepared or read
    func isActive(_ text: String) -> Bool {
        phase != .idle && current == text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// the natural voice's first audio started playing
    func didStartSpeaking() { if phase == .preparing { phase = .speaking } }

    /// the natural voice played its last sentence
    func didFinishSpeaking() { phase = .idle; current = nil }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        Task { @MainActor in self.phase = .speaking }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in if !self.synth.isSpeaking { self.phase = .idle; self.current = nil } }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in if !self.synth.isSpeaking && self.phase == .speaking && !self.naturalPlaying { self.phase = .idle; self.current = nil } }
    }
    /// the natural voice owns the current phase (Apple's synthesizer callbacks don't end it)
    private var naturalPlaying = false

    /// lang: "uk" / "en"; nil = guessed from the script (Cyrillic -> Ukrainian).
    func speak(_ text: String, lang: String? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        let code = lang ?? (text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } ? "uk" : "en")
        current = text
        phase = .preparing
        // the app's voices first (an enhanced one for Ukrainian / English, else the natural voice, in any of its
        // languages); Apple's voice only when none of them can (the engine says false; none in the extensions)
        if engine?(text, code) == true { naturalPlaying = true; return }
        speakSystem(text, lang: code)
    }

    /// Apple's voice only (also the natural voice's fallback when its model can't run).
    func speakSystem(_ text: String, lang code: String) {
        naturalPlaying = false
        if current == nil { current = text }
        if phase == .idle { phase = .preparing }
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        let u = AVSpeechUtterance(string: text)
        u.voice = Self.voice(for: code)
        // Apple's rate scale isn't linear: 0.5 is normal, ~0.62 sounds like 1.5×, ~0.7 like 2×
        u.rate = min(AVSpeechUtteranceDefaultSpeechRate + (speed - 1) * 0.2, AVSpeechUtteranceMaximumSpeechRate)
        synth.speak(u)
    }

    /// Listen & Translate: Apple's voice plays through the app's own audio session (kept active, and allowed to
    /// play in the background) instead of a separate one, which iOS doesn't start for an app in the background.
    func useAppAudioSession(_ on: Bool) { synth.usesApplicationAudioSession = on }

    func stop() {
        engineStop?()
        naturalPlaying = false
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        phase = .idle
        current = nil
    }

    var isSpeaking: Bool { synth.isSpeaking }

    private static func voice(for code: String) -> AVSpeechSynthesisVoice? {
        let prefix = code
        let preferred = code == "uk" ? "uk-UA" : code == "en" ? "en-US" : code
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
