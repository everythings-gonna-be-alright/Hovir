import AVFoundation
import Foundation
import UIKit

/// The app side of dictation. A "session" keeps the mic engine running (in the background too, via the
/// `audio` background mode) so the keyboard can start/stop utterances without bringing the app forward:
/// iOS only lets an app *start* recording while it is in the foreground.
final class DictationService: ObservableObject {
    static let shared = DictationService()

    enum State: String { case off, idle, listening, finishing }

    @Published private(set) var state: State = .off
    /// Record was pressed and the audio session is still opening (off the main thread): the button shows
    /// recording at once instead of waiting for it.
    @Published private(set) var starting = false
    /// this utterance is a voice memo (the main button held): its audio is kept, whatever Keep Recordings says
    @Published private(set) var memoMode = false
    /// the next utterance is to be one (set by startMemo, taken when it starts)
    private var memoNext = false
    /// What changes with every bit of audio (the level, ~12 times a second; the words so far): an object of its own,
    /// observed only by the views that show it. Published here, each change redrew everything observing the service
    /// (the app's root, the tab view, Settings, the main screen): the main thread stalled 20–60 ms several times a
    /// second while recording, on every tab.
    let live = LiveMic()
    private(set) var committed: String { get { live.committed } set { live.committed = newValue } }
    private(set) var partial: String { get { live.partial } set { live.partial = newValue } }
    private(set) var level: Float { get { live.level } set { live.level = newValue } }
    /// recent levels for the waveform, newest last
    private(set) var levels: [Float] { get { live.levels } set { live.levels = newValue } }
    @Published private(set) var language = ""
    @Published private(set) var lastError: String?
    /// Shared with the keyboard (App Group file): either side can change it.
    @Published var langs: String {
        didSet { if Bridge.langs != langs { Bridge.langs = langs } }
    }

    /// Two-way translation pair, shared with the keyboard: "" = off.
    @Published var translatePair: String {
        didSet { if Bridge.translatePair != translatePair { Bridge.translatePair = translatePair } }
    }

    /// Called on main when an utterance with text finishes: (text, language, seconds, utterance number,
    /// from the keyboard). Keyboard utterances are typed as said: no translation, no speech.
    /// text, language, duration, utterance, from the keyboard, its recording's file name (Keep Recordings)
    /// text, language, duration, utterance, from the keyboard, the kept recording's file, the pauses (for paragraphs)
    var onFinished: ((String, String, TimeInterval, Int, Bool, String?, [Paragraphs.Pause]) -> Void)?
    /// the current utterance was started by the keyboard (Darwin note / URL / intent), not the app's mic button
    private(set) var fromKeyboard = false
    private var nextFromApp = false


    private var utteranceStarted = Date()
    private var lastMeter: TimeInterval = 0  // audio thread only

    private let audio = AudioCapture()
    /// Opening the audio session and starting the engine take a few hundred ms: never on the main thread.
    private let audioQueue = DispatchQueue(label: "hovir.audio", qos: .userInteractive)
    private var opening = false
    /// The audio session is configured and active (not recording) while the app is in front: a press then
    /// only starts the engine instead of opening the whole session (~0.5-1 s). Touched on audioQueue only.
    private var sessionWarm = false
    /// main-thread copy: the play-and-record session is active, so playback (the natural voice) uses it as is
    /// instead of switching to a playback-only session (which turned the mic off for the next press)
    private(set) var micSessionActive = false
    /// when record was pressed (DEBUG timing log)
    private var pressedAt = Date()
    private let queue = DispatchQueue(label: "hovir.asr", qos: .userInitiated)
    private var recognizer: Recognizer?  // queue only
    private var recording = false        // queue only
    private var fromKeyboardOnQueue = false  // queue only
    private var utterance: Int
    private var listenWhenReady = false
    /// false: opened by the app's own mic button, so the mic is released once that utterance ends
    /// (other audio isn't held up). true: opened from outside (keyboard URL, Action Button, Control Center, Siri),
    /// which may open the session first and start recording a moment later: kept open until it's used. Either way,
    /// in the background an idle session ends after backgroundGrace (tick).
    private var keepSession = true
    private var heartbeat: Timer?
    /// Settings › Keyboard › Keep Music Playing: minutes an idle session stays open in the background for the
    /// keyboard (0: off, 5 s for a quick follow-up). See KeyboardSession.
    private(set) var keyboardMinutes = Bridge.keyboardSessionMinutes
    private var lastActivity = Date()
    private let darwin = DarwinObserver()

    private init() {
        langs = Bridge.langs
        translatePair = Bridge.translatePair
        utterance = Bridge.load().utterance
        darwin.observe(.start) { [weak self] in self?.startListening() }
        darwin.observe(.stop) { [weak self] in self?.stopListening() }
        darwin.observe(.end) { [weak self] in self?.endSession("Stop in the Live Activity / Control Center") }
        audio.onSamples = { [weak self] pcm in
            guard let self else { return }
            #if DEBUG
            if self.playingTestFile { return }  // HOVIR_TEST_WAV is the mic: the real one is ignored meanwhile
            #endif
            self.queue.async { self.feed(pcm) }
            self.meter(pcm)
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            // a call or Siri takes the mic: the engine is dead, end cleanly
            if (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue {
                self?.endSession("audio interruption (call, Siri, another app's recording)")
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.mediaServicesWereReset() }
        publish()
    }

    // MARK: session

    func startSession(listen: Bool = false, keep: Bool = true) {
        if keep { keepSession = true }
        listenWhenReady = listenWhenReady || listen
        guard state == .off else {
            if listenWhenReady { listenWhenReady = false; startListening() }
            return
        }
        if listenWhenReady {
            starting = true
            // the button shows recording from the press: no waveform or level left over from the last one
            levels = []
            level = 0
        }
        if AVAudioApplication.shared.recordPermission == .granted { return openSession() }
        AVAudioApplication.requestRecordPermission { granted in
            DispatchQueue.main.async {
                if granted { self.openSession() } else {
                    self.starting = false
                    self.listenWhenReady = false
                    self.fail("Microphone access is off: Settings > Hovir > Microphone".localized)
                }
            }
        }
    }

    /// StartSessionIntent path: may run with the app in the background. The Live Activity goes up first,
    /// because iOS only allows background recording from an AudioRecordingIntent while one is showing.
    func startSessionFromIntent() async throws {
        SessionActivity.shared.syncNow("idle")
        keepSession = true
        guard state == .off else { return }
        // can't prompt from the background: permission comes from onboarding
        guard await AVAudioApplication.requestRecordPermission() else {
            SessionActivity.shared.syncNow("off")
            throw SessionError(message: "Open Hovir once and allow the microphone.".localized)
        }
        await withCheckedContinuation { done in DispatchQueue.main.async { self.openSession { done.resume() } } }
        if state == .off { throw SessionError(message: lastError ?? "Couldn't start the microphone.".localized) }
    }

    struct SessionError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Configures and activates the audio session (on audioQueue). Category is set every time (another part
    /// of the app may have switched it to playback, e.g. the natural voice); activation only when cold.
    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        // mixWithOthers: don't stop the user's music just because a session is open.
        // allowBluetoothA2DP without allowBluetooth: headphones keep high-quality playback and the
        // phone's own mic records; HFP would drop AirPods to call-quality mono for the whole session.
        // defaultToSpeaker: playAndRecord would otherwise send other apps' audio to the earpiece.
        if session.category != .playAndRecord {
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            sessionWarm = false
        }
        // a record-capable session mutes the app's haptics unless allowed (the warm session is active the whole
        // time the app is in front, so without this no vibration played anywhere in the app)
        if !session.allowHapticsAndSystemSoundsDuringRecording {
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        }
        if !sessionWarm {
            try? session.setPreferredInput(session.availableInputs?.first { $0.portType == .builtInMic })
            try session.setActive(true)
            sessionWarm = true
        }
        DispatchQueue.main.async { self.micSessionActive = true }
    }

    /// App in front: get the session and engine ready (nothing is recorded, no mic indicator).
    /// Listen & Translate is reading (with the screen locked too): it owns the audio session, so the mic session
    /// is neither warmed up (that would switch it to play-and-record) nor released (that would cut the voice off).
    /// Main thread.
    nonisolated(unsafe) static var playbackHold = false

    /// Keep Music Playing: the session open (idle: the mic running, nothing recorded) whenever the app is in front,
    /// so it's there for the keyboard after the app is left. Main thread.
    func holdForKeyboard() {
        keyboardMinutes = Bridge.keyboardSessionMinutes
        guard keyboardMinutes > 0, state == .off, !opening, !starting, !Self.playbackHold,
              UIApplication.shared.applicationState == .active,
              AVAudioApplication.shared.recordPermission == .granted else { return }
        #if DEBUG
        if ProcessInfo.processInfo.environment["HOVIR_SESSION_TEST"] != nil { return }
        #endif
        startSession(listen: false, keep: true)
    }

    func prewarm() {
        guard state == .off, !opening, !Self.playbackHold, AVAudioApplication.shared.recordPermission == .granted else { return }
        #if DEBUG
        // SessionMusicTest opens the session itself, its own ways
        if ProcessInfo.processInfo.environment["HOVIR_SESSION_TEST"] != nil { return }
        #endif
        let audio = self.audio
        audioQueue.async {
            guard (try? self.activateSession()) != nil else { return }
            audio.prepare()
        }
        // tinylid's web view (which language is spoken: Automatic, or a pair across two models), made while nothing
        // moves: made at the press, its ~65 ms on the main thread was a hitch in the button's light
        let codes = Bridge.recognizerLangs(langs).split(separator: ",")
        guard codes.count > 1 || LanguageDetection.isCrossModel(Bridge.translatePair) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard self.state == .off, UIApplication.shared.applicationState == .active else { return }
            MainActor.assumeIsolated { LanguageID.shared.prepare() }
        }
    }

    /// iOS's audio service restarted (rare: after a crash elsewhere, a Bluetooth fault). Every audio object the app
    /// had is gone, the session's settings too: a recording would go on "listening" to nothing. The session ends (the
    /// words heard so far stay), the dead mic queue is let go, and the session is set up afresh: now if the app is in
    /// front, else on the next press. Main thread.
    func mediaServicesWereReset() {
        NSLog("Hovir audio: media services were reset (dictation %@)", state.rawValue)
        if state != .off { endSession("audio services were reset") }
        let audio = self.audio
        audioQueue.async {
            audio.shutdown()
            self.sessionWarm = false
            DispatchQueue.main.async {
                self.micSessionActive = false
                if UIApplication.shared.applicationState == .active { self.prewarm() }
            }
        }
    }

    /// App in the background: let the session go (other apps get the audio hardware back).
    func coolDown() {
        guard state == .off, !Self.playbackHold else { return }
        let audio = self.audio
        audioQueue.async {
            audio.shutdown()
            if self.sessionWarm {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                self.sessionWarm = false
            }
            DispatchQueue.main.async { self.micSessionActive = false }
        }
    }

    private func openSession(done: (() -> Void)? = nil) {
        guard state == .off, !opening else { done?(); return }
        opening = true
        let audio = self.audio
        audioQueue.async {
            var step = ""
            var failure: Error?
            let t0 = Date()
            #if DEBUG
            let warm = self.sessionWarm
            #endif
            var sessionMs = 0
            do {
                step = "session"
                try self.activateSession()
                sessionMs = Int(Date().timeIntervalSince(t0) * 1000)
                step = "engine"
                try audio.start()
            } catch {
                failure = error
            }
            #if DEBUG
            self.logTiming("\(warm ? "warm" : "cold") press→mic \(Int(Date().timeIntervalSince(self.pressedAt) * 1000)) ms | session \(sessionMs) ms | engine \(audio.lastStart) | category \(AVAudioSession.sharedInstance().category.rawValue)\(failure.map { " | FAILED \($0)" } ?? "")")
            #endif

            DispatchQueue.main.async {
                self.opening = false
                if let failure { self.sessionFailed(failure, at: step) } else { self.sessionOpened() }
                done?()
            }
        }
    }

    private func sessionFailed(_ error: Error, at step: String) {
        starting = false
        listenWhenReady = false
        let ns = error as NSError
        let line = String(format: "%@ audio session failed at %@: %@ %ld (%@) app state %ld activity %@\n",
                          Date().description, step, ns.domain, ns.code, ns.localizedDescription,
                          UIApplication.shared.applicationState.rawValue,
                          SessionActivity.shared.isRunning ? "on" : "off")
        NSLog("Hovir %@", line)
        // kept in Documents/audio-errors.log, to read off the device
        if let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("audio-errors.log") {
            let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try? (old + line).suffix(8000).write(to: url, atomically: true, encoding: .utf8)
        }
        fail(String(format: "Audio: %@".localized, error.localizedDescription))
    }

    /// Memory is short (MemoryRelief): the speech model goes unless it's recording or transcribing (a file holds the
    /// queue until it's done). The next recording or file loads it again (startListening, loadRecognizer).
    func releaseRecognizer() {
        queue.async {
            guard !self.recording, self.recognizer != nil else { return }
            self.recognizer = nil
        }
    }

    private func sessionOpened() {
        queue.async {
            guard self.recognizer == nil else { return }
            do {
                self.recognizer = try Recognizer()
            } catch {
                DispatchQueue.main.async {
                    self.fail(error.localizedDescription)
                    self.endSession("speech model failed to load")
                }
            }
        }
        state = .idle
        lastError = nil
        lastActivity = Date()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        publish()
        if listenWhenReady {
            listenWhenReady = false
            startListening()
        } else if !keepSession {
            endSession("one-off start cancelled", keepWarm: true)
        }
        starting = false
    }

    /// keepWarm: the app is in front and only a one-off dictation ended: stop recording but keep the session
    /// active and the engine prepared, so the next press is instant.
    func endSession(_ reason: String = "", keepWarm: Bool = false) {
        if state == .listening { stopListening() }
        heartbeat?.invalidate()
        heartbeat = nil
        let audio = self.audio
        let warm = keepWarm && UIApplication.shared.applicationState == .active
        audioQueue.async {
            if warm {
                audio.shutdown()  // fully off between recordings: no mic in use, no indicator
            } else {
                audio.shutdown()
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                self.sessionWarm = false
                DispatchQueue.main.async { self.micSessionActive = false }
            }
        }
        state = .off
        publish()
    }

    // MARK: utterances

    func startListening() {
        // .finishing: the previous utterance's last words are still on their way; don't mix them in
        // (and an audio file being transcribed has the recognizer to itself)
        guard state == .idle, !fileBusy else { return }
        // the player (an article, a voice memo, also in the background) pauses for dictation, before anything else
        // stops its voice: stopped first, its reading would take that as a paragraph done and go on to the next
        Task { @MainActor in
            NowPlaying.shared.model?.session?.pause()
            Speaker.shared.stop()
        }
        #if DEBUG
        if !testingFile, let wav = ProcessInfo.processInfo.environment["HOVIR_TEST_WAV"] {
            queue.async { DispatchQueue.main.async { self.runFileTest(wav) } }  // after the model loads
            return
        }
        #endif
        utterance += 1
        fromKeyboard = !nextFromApp
        let memo = memoNext && nextFromApp
        memoNext = false
        if memoMode != memo { memoMode = memo }
        nextFromApp = false
        committed = ""
        partial = ""
        levels = []
        state = .listening
        lastActivity = Date()
        utteranceStarted = Date()
        let number = utterance, keyboard = fromKeyboard
        onMain { PhraseFeed.shared.begin(utterance: number, translate: !keyboard) }
        // the keyboard may have changed the language since; it applies from this utterance on
        if langs != Bridge.langs { langs = Bridge.langs }
        // from the keyboard: its UA/EN key decides (full layout), else the language chosen here
        let keyboardLang = keyboard ? Bridge.keyboardDictationLang : ""
        let langs = keyboardLang.isEmpty ? self.langs : keyboardLang, keyboardUtterance = fromKeyboard
        let silenceLimit = Self.stopAfterSilence
        queue.async {
            self.fromKeyboardOnQueue = keyboardUtterance
            let codes = Bridge.recognizerLangs(langs, translating: !self.fromKeyboardOnQueue)
            do {
                try self.loadRecognizer(for: codes)
            } catch {
                DispatchQueue.main.async { self.fail(error.localizedDescription); self.stopListening() }
                return
            }
            self.recognizer?.begin(langs: codes)
            // a pair across two speech models (Ukrainian ⇄ Portuguese): tinylid tells which side speaks, per phrase
            let pair = keyboardUtterance ? "" : Bridge.translatePair
            self.lidPair = LanguageDetection.isCrossModel(pair) ? pair : nil
            self.sideLang = Bridge.pairLangs(pair).first(where: { self.recognizer?.model.languages.contains($0) == true }) ?? ""
            if self.lidPair != nil { self.recognizer?.begin(langs: self.sideLang) }
            // Automatic, or a pair inside one model (Ukrainian and English): one language at a time, tinylid picks it
            let several = codes.split(separator: ",").map(String.init)
            self.watch = nil
            self.watchToken &+= 1
            // a check from the last recording may still be out: this one doesn't wait for it (its late answer is
            // dropped by the token)
            self.watchBusy = false
            self.lidBusy = false
            if self.lidPair == nil, several.count > 1, let r = self.recognizer, several.allSatisfy(r.model.languages.contains) {
                let w = LanguageWatch(langs: several, start: UserDefaults.standard.string(forKey: Self.lastAutoLangKey) ?? "")
                self.watch = w
                r.begin(langs: w.lang)
                DispatchQueue.main.async { LanguageID.shared.prepare() }
            }
            self.silentFor = 0
            #if DEBUG
            NSLog("Hovir LID: recording, pair %@, side %@", self.lidPair ?? "-", self.sideLang)
            #endif
            self.resetPhrase()
            // Settings › History › Keep Recordings: the main button's audio is kept with its text
            // (Settings › Voice Memos › Keep Recordings: the main button, or the keyboard too when it uses the app)
            let scope = Bridge.recordings
            self.keepingAudio = memo || (keyboardUtterance ? scope == .everywhere : scope != .off)
            self.keptAudio = []
            self.pauseListener = Paragraphs.Listener()
            self.leveller = Leveller()
            // the main screen's dictation stops by itself after the quiet chosen (the keyboard's never: it's held
            // or tapped there)
            self.silence = SilenceStop(limit: keyboardUtterance ? 0 : silenceLimit)
            self.silenceStopped = false
            self.recording = true
        }
        if !keyboard, LanguageDetection.isCrossModel(Bridge.translatePair) { MainActor.assumeIsolated { LanguageID.shared.prepare() } }
        publish()
    }

    // MARK: which language, inside one model (Automatic)

    /// queue: tinylid's watch over the current sentence's language (nil: one language, or a cross-model pair), a
    /// check is out, and a token bumped by each commit and recording so a late answer is ignored
    private var watch: LanguageWatch?
    private var watchBusy = false
    private var watchToken = 0
    /// the language Automatic last switched to: the next recording starts in it
    static let lastAutoLangKey = "autoLastLanguage"

    /// queue: after each chunk, with the events it gave.
    private func watchLanguage(_ events: [Recognizer.Event]) {
        guard var w = watch, let r = recognizer else { return }
        if events.contains(where: { if case .commit(let words) = $0 { !words.isEmpty } else { false } }) {
            w.committed(endingAt: r.committedUntil)
            watchToken &+= 1
        }
        defer { watch = w }
        guard !watchBusy, let check = w.due() else { return }
        watchBusy = true
        let token = watchToken
        Task { @MainActor in
            let probs = await LanguageID.shared.predict(check.clip)
            #if DEBUG
            let top = (probs ?? [:]).sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) \(Int($0.value * 100))%" }
            NSLog("Hovir LID auto @%.1fs: %@", Double(check.clip.count) / 16_000, top.joined(separator: ", "))
            #endif
            self.queue.async {
                self.watchBusy = false
                guard token == self.watchToken, self.recording, let probs, var w = self.watch else { return }
                let replay = w.answer(probs, minShare: check.minShare)
                self.watch = w
                if let replay { self.switchLanguage(to: replay.lang, replaying: replay.audio) }
            }
        }
    }

    /// queue: the sentence so far is in the other language: the session starts over in it, on that speech.
    private func switchLanguage(to lang: String, replaying audio: [Float]) {
        guard let r = recognizer else { return }
        UserDefaults.standard.set(lang, forKey: Self.lastAutoLangKey)
        r.begin(langs: lang)
        var events: [Recognizer.Event] = []
        for i in stride(from: 0, to: audio.count, by: 1600) {
            events += r.push(Array(audio[i..<min(i + 1600, audio.count)]))
        }
        if events.contains(where: { if case .commit = $0 { true } else { false } }), var w = watch {
            w.committed(endingAt: r.committedUntil)
            watch = w
            watchToken &+= 1
        }
        noteCommits(events)
        DispatchQueue.main.async {
            self.language = lang
            self.apply(events)
            self.publish()
        }
    }

    // MARK: which side speaks (pairs across two speech models)

    /// queue only: the pair, the phrase's audio so far, the next checkpoint, whether a check is out, whether the
    /// phrase's side is settled, and a token so a late answer about an earlier phrase is ignored
    private var lidPair: String?
    /// queue: Stop After Silence for this utterance (limit 0: off), and whether it has fired
    private var silence = SilenceStop(limit: 0)
    private var silenceStopped = false
    /// Settings › Dictation › Stop After Silence, in seconds (0: off)
    static var stopAfterSilence: Double {
        get { UserDefaults.standard.double(forKey: "stopAfterSilence") }
        set { UserDefaults.standard.set(newValue, forKey: "stopAfterSilence") }
    }
    /// queue: this utterance's audio, kept (Keep Recordings) to be saved with its text
    private var keepingAudio = false
    /// queue: the utterance's loudness and commits, for the pauses between its sentences (paragraphs)
    private var pauseListener = Paragraphs.Listener()
    /// what the recognizer and language detection hear, brought to a steady level (the recording, pauses and
    /// Stop After Silence keep the mic's own)
    private var leveller = Leveller()

    /// queue: each committed stretch of words, as the pause listener counts them
    private func noteCommits(_ events: [Recognizer.Event]) {
        for case .commit(let words) in events where !words.isEmpty { pauseListener.committed(words.joined(separator: " ")) }
    }
    private var keptAudio: [Float] = []
    private var phraseAudio: [Float] = []
    private var lidNext = 0
    private var lidBusy = false
    private var lidSettled = false
    private var phraseToken = 0
    /// silence so far after speech (seconds), and whether the phrase has had any speech yet
    private var silentFor = 0.0
    private var phraseSpoke = false
    /// the language the current side's session hears
    private var sideLang = ""
    /// the other side's recognizer, kept loaded once used (switching back and forth is then instant)
    private var spare: [SpeechModel: Recognizer] = [:]

    /// queue: a new phrase (start, or the last one ended): detection starts over
    /// queue: the speaker paused (0.7 s of quiet after speech): the phrase is finished in its model (its last
    /// words committed) and the next one starts in a fresh session, so a reply in the other language is
    /// detected on its own. Loudness-based: tinyasr's end-of-turn can come seconds later, inside the next phrase.
    private func pauseCheck(_ pcm: [Float]) -> [Recognizer.Event] {
        guard let r = recognizer, !pcm.isEmpty else { return [] }
        let rms = (pcm.reduce(Float(0)) { $0 + $1 * $1 } / Float(pcm.count)).squareRoot()
        let seconds = Double(pcm.count) / 16_000
        if rms < 0.008 {
            silentFor += seconds
            return []
        }
        defer { silentFor = 0; phraseSpoke = true }
        guard phraseSpoke, silentFor >= 0.7 else { return [] }
        // speech again after a pause: close the last phrase, a new one starts with this chunk
        #if DEBUG
        NSLog("Hovir LID: pause of %.1fs, new phrase", silentFor)
        #endif
        var events = r.finish()
        r.begin(langs: sideLang)
        resetPhrase()
        return events
    }

    private func resetPhrase() {
        #if DEBUG
        if !phraseAudio.isEmpty { NSLog("Hovir LID: phrase ended after %.1fs", Double(phraseAudio.count) / 16_000) }
        #endif
        phraseAudio = []
        phraseSpoke = false
        lidNext = 0
        lidSettled = false
        phraseToken &+= 1
    }

    /// queue: after each chunk. At the next checkpoint (1, 2, 5, 10 s of the phrase) tinylid hears the phrase so
    /// far; a sure enough answer for the side whose model isn't loaded switches to it (switchSide).
    private func checkLanguage() {
        guard let pair = lidPair, !lidSettled, !lidBusy, lidNext < LanguageDetection.checkpoints.count else { return }
        let checkpoint = LanguageDetection.checkpoints[lidNext]
        guard Double(phraseAudio.count) / 16_000 >= checkpoint.seconds else { return }
        lidBusy = true
        lidNext += 1
        let clip = phraseAudio, token = phraseToken
        Task { @MainActor in
            let probs = await LanguageID.shared.predict(clip)
            #if DEBUG
            let top = (probs ?? [:]).sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) \(Int($0.value * 100))%" }
            let v = probs.flatMap { LanguageDetection.verdict(probs: $0, pair: pair) }
            NSLog("Hovir LID @%.1fs: %@ -> %@ (need %.0f%%)", Double(clip.count) / 16_000, top.joined(separator: ", "),
                  v.map { "\($0.side) \(Int($0.share * 100))%" } ?? "unsure", checkpoint.minShare * 100)
            #endif
            self.queue.async {
                self.lidBusy = false
                guard token == self.phraseToken, self.recording, let probs,
                      let v = LanguageDetection.verdict(probs: probs, pair: pair), v.share >= checkpoint.minShare else { return }
                self.switchSide(to: v.side)
            }
        }
    }

    /// queue: the phrase is in this language. Already its model: settled. Else that side's recognizer hears the
    /// phrase again from its start (the words so far were the other model's guesses; its partial replaces them).
    private func switchSide(to lang: String) {
        lidSettled = true
        let model = SpeechModel.model(for: lang)
        guard let current = recognizer, current.model != model else { return }
        let next: Recognizer
        do {
            next = try spare[model] ?? Recognizer(model: model)
        } catch {
            NSLog("Hovir: no model for %@: %@", lang, error.localizedDescription)
            return
        }
        current.end()
        spare[current.model] = current
        spare[model] = nil
        recognizer = next
        next.begin(langs: lang)
        sideLang = lang
        var events: [Recognizer.Event] = []
        for i in stride(from: 0, to: phraseAudio.count, by: 1600) {
            events += next.push(Array(phraseAudio[i..<min(i + 1600, phraseAudio.count)]))
        }
        noteCommits(events)
        DispatchQueue.main.async {
            self.language = lang
            self.apply(events)
            self.publish()
        }
    }

    func stopListening() {
        guard state == .listening else { return }
        state = .finishing
        publish()
        queue.async {
            self.recording = false
            let events = self.recognizer?.finish() ?? []
            self.noteCommits(events)
            let pauses = self.pauseListener.pauses
            // the kept audio is compressed after the screen has moved on (not before: it held up the stop)
            let kept = self.keepingAudio && !self.keptAudio.isEmpty ? self.keptAudio : nil
            self.keepingAudio = false
            self.keptAudio = []
            DispatchQueue.main.async {
                self.apply(events)
                self.partial = ""
                MainActor.assumeIsolated { PhraseFeed.shared.partial("") }  // main: inside main.async
                self.level = 0
                // endSession() may have run meanwhile: stay off, or the session (and Live Activity) comes back
                if self.state == .finishing { self.state = .idle }
                if self.memoMode { self.memoMode = false }
                self.lastActivity = Date()
                self.publish()
                // no words but a recording kept (a voice memo, Keep Recordings): still kept, with no text (History
                // calls it a voice memo); under a second it's a slip of the finger, dropped
                let keptWithoutWords = self.committed.isEmpty && (kept?.count ?? 0) >= VoiceMemos.minimumSamples
                if !self.committed.isEmpty || keptWithoutWords {
                    let text = self.committed, lang = self.language, utterance = self.utterance, keyboard = self.fromKeyboard
                    let duration = Date().timeIntervalSince(self.utteranceStarted)
                    if let kept {
                        DispatchQueue.global(qos: .utility).async {
                            let audio = try? VoiceMemos.write(kept)
                            DispatchQueue.main.async { self.onFinished?(text, lang, duration, utterance, keyboard, audio, pauses) }
                        }
                    } else {
                        self.onFinished?(text, lang, duration, utterance, keyboard, nil, pauses)
                    }
                }   // no words and no recording: nothing to keep
                if !self.keepSession && self.state == .idle { self.endSession("one-off dictation finished", keepWarm: true) }
            }
        }
    }

    /// Picks up a language chosen in the keyboard while the app was in the background.
    func reloadLangs() {
        if langs != Bridge.langs { langs = Bridge.langs }
        if translatePair != Bridge.translatePair { translatePair = Bridge.translatePair }
    }

    /// Clears the on-screen transcript (not history). Only between utterances.
    func clearTranscript() {
        guard state == .idle || state == .off else { return }
        committed = ""
        partial = ""
    }

    /// The main button held: a voice memo, a dictation that keeps its recording.
    func startMemo() {
        guard state == .off || state == .idle, !starting else { return }
        memoNext = true
        toggleListening()
    }

    func toggleListening() {
        switch state {
        case .off where starting:
            // pressed again while the session is still opening: don't record after all
            starting = false
            memoNext = false
            listenWhenReady = false
        case .off:
            pressedAt = Date()
            nextFromApp = true
            startSession(listen: true, keep: false)
            keepSession = keyboardMinutes > 0  // Keep Music Playing: the session stays for the keyboard
        case .idle:
            nextFromApp = true
            startListening()
        case .listening: stopListening()
        case .finishing: break
        }
    }

    #if DEBUG
    private var testingFile = false
    /// a test file plays in as the mic (the simulator's own mic would mix its silence in)
    private var playingTestFile = false
    /// Test hook: plays a 16 kHz float WAV through the same push/finish path as the mic
    /// (simulator mics are unreliable). Run with env HOVIR_TEST_WAV=/path/to.wav.
    func runFileTest(_ path: String) {
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buf)) != nil, let ch = buf.floatChannelData else { return fail("test wav unreadable") }
        let pcm = Array(UnsafeBufferPointer(start: ch[0], count: Int(buf.frameLength)))
        testingFile = true
        startListening()
        testingFile = false
        // at the speed of speech (0.1 s chunks every 0.1 s), as a mic would: language checks then land mid-phrase
        let chunks = stride(from: 0, to: pcm.count, by: 1600).map { Array(pcm[$0..<min($0 + 1600, pcm.count)]) }
        playingTestFile = true
        for (n, chunk) in chunks.enumerated() {
            queue.asyncAfter(deadline: .now() + Double(n) * 0.1) { self.feed(chunk) }
        }
        queue.asyncAfter(deadline: .now() + Double(chunks.count) * 0.1 + 0.3) {
            DispatchQueue.main.async { self.playingTestFile = false; self.stopListening() }
        }
    }
    #endif

    // MARK: audio files

    /// An audio file is being transcribed (main thread): live dictation waits until it's done.
    @Published private(set) var fileBusy = false

    struct FileTranscript {
        var text: String
        var lang: String
        var duration: TimeInterval
        /// how long the speaker paused after each committed stretch of text (for its paragraphs)
        var pauses: [Paragraphs.Pause] = []
    }

    /// A voice message, recording or video (anything MediaReader opens) through the same on-device recognizer
    /// as the mic, as fast as it runs. progress: 0...1, on the main thread.
    @MainActor
    func transcribeFile(_ url: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FileTranscript {
        guard state != .listening && state != .finishing else {
            throw Recognizer.Failure(message: "Stop dictating first, then try again.".localized)
        }
        fileBusy = true
        defer { fileBusy = false }
        // automatic (Ukrainian or English: a voice message can be in either, whatever the mic is set to), unless a
        // downloaded language is chosen: then that one
        let chosen = Bridge.langs
        let langs = ["", "uk", "en"].contains(chosen) ? Bridge.autoLangs : chosen
        let media = try await MediaReader.open(url)
        return try await withCheckedThrowingContinuation { cont in
            queue.async {
                do {
                    cont.resume(returning: try self.transcribeOnQueue(media, langs: langs) { p in
                        DispatchQueue.main.async { MainActor.assumeIsolated { progress(p) } }
                    })
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// On `queue`: the recognizer with the speech model these languages need ("uk,en", "es"), swapped in when the
    /// one loaded is another language group's.
    private func loadRecognizer(for codes: String) throws {
        let list = codes.split(separator: ",").map(String.init)
        let needed = SpeechModel.model(forAll: list) ?? SpeechModel.model(for: list.first ?? "en")
        if recognizer?.model != needed { recognizer = try Recognizer(model: needed) }
    }

    /// On `queue`.
    private func transcribeOnQueue(_ media: MediaReader, langs: String, progress: @escaping (Double) -> Void) throws -> FileTranscript {
        try loadRecognizer(for: langs)
        guard let r = recognizer else { throw Recognizer.Failure(message: "speech model unavailable") }
        var text = ""
        // the file's loudness in 100 ms frames, and where in it each stretch of text was committed: the pauses
        var listener = Paragraphs.Listener()
        var leveller = Leveller()   // as when dictating: the recognizer hears it levelled, the pauses as it is
        func take(_ events: [Recognizer.Event]) {
            for e in events {
                if case .commit(let words) = e, !words.isEmpty {
                    text = Self.join(text, words.joined(separator: " "))
                    listener.committed(words.joined(separator: " "))
                }
            }
        }
        // Automatic (Ukrainian and English): one language at a time, tinylid picks it per sentence, as when dictating
        let several = langs.split(separator: ",").map(String.init)
        var watch = several.count > 1 && several.allSatisfy(r.model.languages.contains)
            ? LanguageWatch(langs: several, start: several[0]) : nil
        r.begin(langs: watch?.lang ?? langs)
        defer { r.end() }
        func pushed(_ events: [Recognizer.Event]) {
            take(events)
            if Self.commits(events) { watch?.committed(endingAt: r.committedUntil) }
        }
        func push(_ raw: [Float]) {
            listener.heard(raw)
            let pcm = leveller.process(raw)
            watch?.heard(pcm)
            pushed(r.push(pcm))
            guard var w = watch, let check = w.due() else { return }
            let probs = Self.predictWaiting(check.clip)
            let replay = probs.flatMap { w.answer($0, minShare: check.minShare) }
            watch = w
            guard let replay else { return }
            // the sentence so far is in the other language: decoded again in it
            r.begin(langs: replay.lang)
            for i in stride(from: 0, to: replay.audio.count, by: 1600) {
                pushed(r.push(Array(replay.audio[i..<min(i + 1600, replay.audio.count)])))
            }
        }
        var lastReport = -1.0
        try media.forEachChunk { chunk, p in
            for i in stride(from: 0, to: chunk.count, by: 1600) { push(Array(chunk[i..<min(i + 1600, chunk.count)])) }
            if p - lastReport >= 0.01 { lastReport = p; progress(min(p, 0.99)) }
        }
        take(r.finish())
        progress(1)
        // one language asked for (a downloaded one): that one. Else by its letters: mostly Cyrillic is Ukrainian,
        // else English (the recognizer's current language is just the last pass it ran, with both languages on)
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        let cyrillic = letters.filter { (0x0400...0x04FF).contains($0.value) }.count
        let lang = letters.isEmpty ? "" : !langs.contains(",") && !langs.isEmpty ? langs
            : cyrillic * 2 >= letters.count ? "uk" : "en"
        return FileTranscript(text: text, lang: lang, duration: media.duration, pauses: listener.pauses)
    }

    private static func commits(_ events: [Recognizer.Event]) -> Bool {
        events.contains { if case .commit(let words) = $0 { !words.isEmpty } else { false } }
    }

    /// queue (never the main thread): tinylid's answer for a file's sentence, waited for; nil if it doesn't come.
    private static func predictWaiting(_ clip: [Float]) -> [String: Float]? {
        final class Answer: @unchecked Sendable { var probs: [String: Float]? }
        let answer = Answer(), done = DispatchSemaphore(value: 0)
        Task { @MainActor in
            answer.probs = await LanguageID.shared.predict(clip)
            done.signal()
        }
        // LanguageID answers within its own time limit (3 s); this only guards against its never coming back
        return done.wait(timeout: .now() + 6) == .success ? answer.probs : nil
    }

    // MARK: plumbing

    /// On `queue`. Audio outside an utterance is dropped.
    private func feed(_ pcm: [Float]) {
        guard recording else { return }
        // Settings › Dictation › Stop After Silence (the app's own dictation): stopped once the quiet lasts
        if silence.limit > 0, !silenceStopped,
           silence.feed(rms: SilenceStop.rms(pcm), seconds: Double(pcm.count) / 16_000) {
            silenceStopped = true
            DispatchQueue.main.async { if self.state == .listening { self.stopListening() } }
        }
        if keepingAudio && Double(keptAudio.count) < VoiceMemos.maxKeptSeconds * 16000 { keptAudio += pcm }
        let heard = leveller.process(pcm)
        var closed: [Recognizer.Event] = []
        if lidPair != nil {
            closed = pauseCheck(pcm)
            phraseAudio += heard
        }
        guard let r = recognizer else { return }
        if watch != nil { watch?.heard(heard) }
        pauseListener.heard(pcm)
        let events = closed + r.push(heard)
        noteCommits(events)
        if lidPair != nil { checkLanguage() }
        if watch != nil { watchLanguage(events) }
        guard !events.isEmpty else { return }
        let lang = r.currentLanguage
        DispatchQueue.main.async {
            self.apply(events)
            if let lang, lang != self.language { self.language = lang }
            self.publish()
        }
    }

    /// Main thread. The flat transcript (state.json, for the keyboard) and the app's phrase feed.
    private func apply(_ events: [Recognizer.Event]) {
        MainActor.assumeIsolated {
            let feed = PhraseFeed.shared
            for event in events {
                switch event {
                case .commit(let words):
                    // Settings › Dictation › Word Replacements, made as each phrase is committed
                    let text = Bridge.applyReplacements(words.joined(separator: " "))
                    committed = Self.join(committed, text)
                    partial = ""
                    feed.commit(text, detected: language)
                case .partial(let words):
                    partial = words.joined(separator: " ")
                    feed.partial(partial)
                case .language(let code):
                    if language != code { language = code }
                case .endOfTurn(let p):
                    feed.endOfTurn(p)
                }
            }
        }
    }

    /// startListening can come from an App Intent off the main thread; the feed is main-only.
    private func onMain(_ f: @escaping @MainActor () -> Void) {
        if Thread.isMainThread { MainActor.assumeIsolated(f) } else { DispatchQueue.main.async { MainActor.assumeIsolated(f) } }
    }

    /// The text so far and a new commit, with the sentences a pause broke put back together (SentenceRejoin).
    private static func join(_ a: String, _ b: String) -> String {
        SentenceRejoin.text(a.isEmpty ? b : b.isEmpty ? a : a + " " + b)
    }

    /// Audio thread. RMS -> 0...1 over -55...-10 dBFS, ~12 updates a second, only while listening.
    private func meter(_ pcm: [Float]) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMeter > 0.08, !pcm.isEmpty else { return }
        lastMeter = now
        var sum: Float = 0
        for s in pcm { sum += s * s }
        let db = 20 * log10(max(sqrt(sum / Float(pcm.count)), 1e-6))
        let value = max(0, min(1, (db + 55) / 45))
        DispatchQueue.main.async {
            guard self.state == .listening else { return }
            self.level = value
            self.levels.append(value)
            if self.levels.count > 48 { self.levels.removeFirst(self.levels.count - 48) }
            self.publish()
        }
    }

    private func tick() {
        // Not left open in the background: an open session shows Hovir in the Dynamic Island (its Live Activity) the
        // whole time. The keyboard records on its own now (WebKit), and the Action Button opens a session per use.
        if state == .idle, KeyboardSession.ends(idleFor: Date().timeIntervalSince(lastActivity), minutes: keyboardMinutes,
                                                inFront: UIApplication.shared.applicationState == .active) {
            endSession("idle in the background")
            return
        }
        publish()
    }

    #if DEBUG
    /// Documents/audio-timing.log: how long a press takes to reach a running mic (read off the device)
    private func logTiming(_ line: String) {
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("audio-timing.log") else { return }
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + "\(Date()) \(line)\n").suffix(6000).write(to: url, atomically: true, encoding: .utf8)
    }
    #endif

    private func fail(_ message: String) {
        lastError = message
        publish()
    }

    /// state.json's writes, one after another
    private static let stateQueue = DispatchQueue(label: "hovir.shared-state", qos: .userInitiated)

    private func publish() {
        SessionActivity.shared.sync(state.rawValue)
        let shared = SharedState(
            state: state.rawValue, heartbeat: Date().timeIntervalSince1970, utterance: utterance,
            committed: committed, partial: partial, lang: language, error: lastError, level: level)
        // written off the main thread (up to ~20 times a second while recording), in order, then the keyboard told
        Self.stateQueue.async {
            Bridge.save(shared)
            Bridge.post(.update)
        }
    }
}

/// Settings › Dictation › Stop After Silence: counts the quiet since the last sound (or the start); says stop once
/// it has lasted the limit. Loudness-based, as the phrase pauses.
struct SilenceStop {
    /// seconds of quiet that stop it (0: never)
    let limit: Double
    private(set) var quiet = 0.0
    static let threshold: Float = 0.008

    init(limit: Double) { self.limit = limit }

    /// A chunk of audio heard: true once the quiet has lasted the limit.
    mutating func feed(rms: Float, seconds: Double) -> Bool {
        if rms >= Self.threshold { quiet = 0 } else { quiet += seconds }
        return limit > 0 && quiet >= limit
    }

    static func rms(_ pcm: [Float]) -> Float {
        pcm.isEmpty ? 0 : (pcm.reduce(Float(0)) { $0 + $1 * $1 } / Float(pcm.count)).squareRoot()
    }
}
