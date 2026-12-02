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
    @Published private(set) var committed = ""
    @Published private(set) var partial = ""
    @Published private(set) var language = ""
    @Published private(set) var lastError: String?
    @Published private(set) var level: Float = 0
    /// recent levels for the waveform, newest last
    @Published private(set) var levels: [Float] = []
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
    var onFinished: ((String, String, TimeInterval, Int, Bool) -> Void)?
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
    /// seconds an idle session stays open in the background after its last dictation (a quick follow-up)
    private static let backgroundGrace: TimeInterval = 5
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
        SessionActivity.shared.sync("idle")
        keepSession = true
        guard state == .off else { return }
        // can't prompt from the background: permission comes from onboarding
        guard await AVAudioApplication.requestRecordPermission() else {
            SessionActivity.shared.sync("off")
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

    func prewarm() {
        guard state == .off, !opening, !Self.playbackHold, AVAudioApplication.shared.recordPermission == .granted else { return }
        let audio = self.audio
        audioQueue.async {
            guard (try? self.activateSession()) != nil else { return }
            audio.prepare()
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
        Task { @MainActor in Speaker.shared.stop() }
        #if DEBUG
        if !testingFile, let wav = ProcessInfo.processInfo.environment["HOVIR_TEST_WAV"] {
            queue.async { DispatchQueue.main.async { self.runFileTest(wav) } }  // after the model loads
            return
        }
        #endif
        utterance += 1
        fromKeyboard = !nextFromApp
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
        queue.async {
            self.fromKeyboardOnQueue = keyboardUtterance
            self.recognizer?.begin(langs: Bridge.recognizerLangs(langs, translating: !self.fromKeyboardOnQueue))
            self.recording = true
        }
        publish()
    }

    func stopListening() {
        guard state == .listening else { return }
        state = .finishing
        publish()
        queue.async {
            self.recording = false
            let events = self.recognizer?.finish() ?? []
            DispatchQueue.main.async {
                self.apply(events)
                self.partial = ""
                MainActor.assumeIsolated { PhraseFeed.shared.partial("") }  // main: inside main.async
                self.level = 0
                // endSession() may have run meanwhile: stay off, or the session (and Live Activity) comes back
                if self.state == .finishing { self.state = .idle }
                self.lastActivity = Date()
                self.publish()
                if !self.committed.isEmpty {
                    self.onFinished?(self.committed, self.language, Date().timeIntervalSince(self.utteranceStarted), self.utterance, self.fromKeyboard)
                }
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

    func toggleListening() {
        switch state {
        case .off where starting:
            // pressed again while the session is still opening: don't record after all
            starting = false
            listenWhenReady = false
        case .off:
            pressedAt = Date()
            nextFromApp = true
            startSession(listen: true, keep: false)
            keepSession = false
        case .idle:
            nextFromApp = true
            startListening()
        case .listening: stopListening()
        case .finishing: break
        }
    }

    #if DEBUG
    private var testingFile = false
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
        for i in stride(from: 0, to: pcm.count, by: 1600) {
            let chunk = Array(pcm[i..<min(i + 1600, pcm.count)])
            queue.async { self.feed(chunk) }
        }
        queue.async { DispatchQueue.main.async { self.stopListening() } }
    }
    #endif

    // MARK: audio files

    /// An audio file is being transcribed (main thread): live dictation waits until it's done.
    @Published private(set) var fileBusy = false

    struct FileTranscript {
        var text: String
        var lang: String
        var duration: TimeInterval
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
        // always automatic: a voice message can be in either language, whatever the mic is set to
        let langs = Bridge.autoLangs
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

    /// On `queue`.
    private func transcribeOnQueue(_ media: MediaReader, langs: String, progress: @escaping (Double) -> Void) throws -> FileTranscript {
        if recognizer == nil { recognizer = try Recognizer() }
        guard let r = recognizer else { throw Recognizer.Failure(message: "speech model unavailable") }
        var text = ""
        func take(_ events: [Recognizer.Event]) {
            for e in events {
                if case .commit(let words) = e, !words.isEmpty { text = Self.join(text, words.joined(separator: " ")) }
            }
        }
        r.begin(langs: langs)
        defer { r.end() }
        var lastReport = -1.0
        try media.forEachChunk { chunk, p in
            for i in stride(from: 0, to: chunk.count, by: 1600) { take(r.push(Array(chunk[i..<min(i + 1600, chunk.count)]))) }
            if p - lastReport >= 0.01 { lastReport = p; progress(min(p, 0.99)) }
        }
        take(r.finish())
        progress(1)
        // by its letters: mostly Cyrillic is Ukrainian, else English (the recognizer's current language is just
        // the last pass it ran, with both languages on)
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        let cyrillic = letters.filter { (0x0400...0x04FF).contains($0.value) }.count
        let lang = letters.isEmpty ? "" : cyrillic * 2 >= letters.count ? "uk" : "en"
        return FileTranscript(text: text, lang: lang, duration: media.duration)
    }

    // MARK: plumbing

    /// On `queue`. Audio outside an utterance is dropped.
    private func feed(_ pcm: [Float]) {
        guard recording, let r = recognizer else { return }
        let events = r.push(pcm)
        guard !events.isEmpty else { return }
        let lang = r.currentLanguage
        DispatchQueue.main.async {
            self.apply(events)
            if let lang { self.language = lang }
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
                    committed = Self.join(committed, words.joined(separator: " "))
                    partial = ""
                    feed.commit(words.joined(separator: " "), detected: language)
                case .partial(let words):
                    partial = words.joined(separator: " ")
                    feed.partial(partial)
                case .language(let code):
                    language = code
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

    private static func join(_ a: String, _ b: String) -> String {
        a.isEmpty ? b : b.isEmpty ? a : a + " " + b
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
        if state == .idle, UIApplication.shared.applicationState != .active,
           Date().timeIntervalSince(lastActivity) > Self.backgroundGrace {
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

    private func publish() {
        SessionActivity.shared.sync(state.rawValue)
        Bridge.save(SharedState(
            state: state.rawValue, heartbeat: Date().timeIntervalSince1970, utterance: utterance,
            committed: committed, partial: partial, lang: language, error: lastError, level: level))
        Bridge.post(.update)
    }
}
