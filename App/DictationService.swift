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

    /// End an idle session after this many minutes (Settings; 0 = never, the default: every end means
    /// the keyboard has to bounce through the app again).
    private var idleTimeout: TimeInterval? {
        let minutes = UserDefaults.standard.object(forKey: "idleMinutes") as? Int ?? 0  // Never; no longer offered in Settings
        return minutes > 0 ? TimeInterval(minutes * 60) : nil
    }

    private var utteranceStarted = Date()
    private var lastMeter: TimeInterval = 0  // audio thread only

    private let audio = AudioCapture()
    private let queue = DispatchQueue(label: "hovir.asr", qos: .userInitiated)
    private var recognizer: Recognizer?  // queue only
    private var recording = false        // queue only
    private var fromKeyboardOnQueue = false  // queue only
    private var utterance: Int
    private var listenWhenReady = false
    /// false: opened by the app's own mic button, so the mic is released once that utterance ends
    /// (other audio isn't held up). true: opened for the keyboard (URL, Control Center, Siri) and kept.
    private var keepSession = true
    private var heartbeat: Timer?
    private var lastActivity = Date()
    private let darwin = DarwinObserver()

    private init() {
        langs = Bridge.langs
        translatePair = Bridge.translatePair
        utterance = Bridge.load().utterance
        darwin.observe(.start) { [weak self] in self?.startListening() }
        darwin.observe(.stop) { [weak self] in self?.intentLog("stop from the keyboard"); self?.stopListening() }
        darwin.observe(.end) { [weak self] in self?.endSession("Stop in the Live Activity / Control Center") }
        audio.onSamples = { [weak self] pcm in
            guard let self else { return }
            #if DEBUG
            if self.muteMicForTest { return }
            #endif
            self.queue.async { self.feed(pcm) }
            self.meter(pcm)
        }
        // why a background dictation might stop by itself (Documents/intent.log)
        for (name, what) in [(UIApplication.didEnterBackgroundNotification, "app went to the background"),
                             (UIApplication.willTerminateNotification, "app terminating"),
                             (UIApplication.didReceiveMemoryWarningNotification, "memory warning"),
                             (Notification.Name.AVAudioEngineConfigurationChange, "audio engine configuration changed"),
                             (AVAudioSession.routeChangeNotification, "audio route changed"),
                             (AVAudioSession.mediaServicesWereResetNotification, "media services reset")] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self, state != .off else { return }
                intentLog(what)
            }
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
        AVAudioApplication.requestRecordPermission { granted in
            DispatchQueue.main.async {
                granted ? self.openSession() : self.fail("Microphone access is off: Settings > Hovir > Microphone".localized)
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
        openSession()
        if state == .off { throw SessionError(message: lastError ?? "Couldn't start the microphone.".localized) }
    }

    struct SessionError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func openSession() {
        guard state == .off else { return }
        var step = ""
        do {
            let session = AVAudioSession.sharedInstance()
            // mixWithOthers: don't stop the user's music just because a session is open.
            // allowBluetoothA2DP without allowBluetooth: headphones keep high-quality playback and the
            // phone's own mic records; HFP would drop AirPods to call-quality mono for the whole session.
            // defaultToSpeaker: playAndRecord would otherwise send other apps' audio to the earpiece.
            step = "category"
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try? session.setPreferredInput(session.availableInputs?.first { $0.portType == .builtInMic })
            step = "activate"
            try session.setActive(true)
            step = "engine"
            try audio.start()
        } catch {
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
            return
        }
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
        }
    }

    func endSession(_ reason: String = "") {
        if copyResultOf != nil || intentOpenedSession || state == .listening {
            intentLog("session ended\(reason.isEmpty ? "" : ": " + reason)")
        }
        if state == .listening { stopListening() }
        heartbeat?.invalidate()
        heartbeat = nil
        audio.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        state = .off
        publish()
    }

    // MARK: utterances

    func startListening() {
        // .finishing: the previous utterance's last words are still on their way; don't mix them in
        guard state == .idle else { return }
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
                // started by the Dictate action (Action Button, Shortcuts): the text goes to the clipboard too,
                // to paste into any field with any keyboard (the Hovir keyboard has typed it in already)
                if self.copyResultOf == self.utterance {
                    self.copyResultOf = nil
                    self.lastIntentText = self.committed
                    // the clipboard is written by the action itself (dictateFromIntent), while iOS still runs it
                    if self.committed.isEmpty { self.intentLog("nothing heard: nothing to paste") }
                }
                if !self.committed.isEmpty {
                    self.onFinished?(self.committed, self.language, Date().timeIntervalSince(self.utteranceStarted), self.utterance, self.fromKeyboard)
                }
                if !self.keepSession && self.state == .idle { self.endSession("one-off dictation finished") }
            }
        }
    }

    // MARK: the Dictate action (Action Button, Shortcuts)

    /// What the Action Button dictation did, for diagnosing it on a device: Documents/intent.log (events and text
    /// lengths only, never the text).
    func intentLog(_ event: String) {
        let line = "\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) [\(state.rawValue) u\(utterance)] \(event)\n"
        NSLog("Hovir intent: %@", event)
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("intent.log") else { return }
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? String((old + line).suffix(20000)).write(to: url, atomically: true, encoding: .utf8)
    }

    /// the utterance whose text is copied when it ends (started by the Dictate action)
    private var copyResultOf: Int?
    /// the text of the last utterance the Dictate action stopped
    private(set) var lastIntentText = ""
    /// the Dictate action opened the session itself: it closes it again when it stops (mic and Live Activity off)
    private var intentOpenedSession = false

    /// The Action Button, like Wispr Flow's: one press starts listening in the background, the next stops. The
    /// Hovir keyboard, if it's open in a field, types as you speak; otherwise the text goes to the clipboard.
    @MainActor
    func dictateFromIntent() async throws -> String? {
        intentLog("press · app \(UIApplication.shared.applicationState.rawValue) · activity \(SessionActivity.shared.isRunning)")
        switch state {
        case .listening:
            intentLog("stop requested")
            let u = utterance
            stopListening()
            // the last words arrive after stop: wait for the utterance to finish (a few seconds at most)
            for _ in 0..<100 where state == .finishing || copyResultOf == u {
                try? await Task.sleep(for: .milliseconds(50))
            }
            intentLog("stopped · \(lastIntentText.count) chars")
            // The clipboard: the shortcut's Copy to Clipboard step, from the text returned here. iOS rejects
            // clipboard writes from a background app, even inside the action (tested on device).
            closeIntentSessionSoon()
            return lastIntentText
        case .finishing:
            intentLog("ignored: still finishing the last one")
            return nil
        case .off, .idle:
            // iOS terminates an AudioRecordingIntent that records without a Live Activity: no activity, no mic
            guard SessionActivity.enabled else {
                throw SessionError(message: "Turn on Live Activities for Hovir (Settings › Hovir) to dictate with the Action Button.".localized)
            }
            intentOpenedSession = state == .off
            try await startSessionFromIntent()
            SessionActivity.shared.sync(state.rawValue)
            guard SessionActivity.shared.isRunning else {
                if intentOpenedSession { intentOpenedSession = false; endSession() }
                throw SessionError(message: "Turn on Live Activities for Hovir (Settings › Hovir) to dictate with the Action Button.".localized)
            }
            for _ in 0..<60 where state != .idle { try? await Task.sleep(for: .milliseconds(50)) }
            guard state == .idle else { throw SessionError(message: lastError ?? "Couldn't start the microphone.".localized) }
            nextFromApp = false  // like the keyboard's mic: typed as said, no translation
            startListening()
            copyResultOf = utterance
            Bridge.keyboardTypedUtterance = -1  // a fresh start: only this dictation's typing counts
            intentLog("listening · activity \(SessionActivity.shared.isRunning)")
            return nil
        }
    }

    /// The session the Dictate action opened closes once it's done: not inside the action (an AudioRecordingIntent
    /// must still have its Live Activity when it returns; ending it there crashed in AppIntents), just after.
    private func closeIntentSessionSoon() {
        guard intentOpenedSession else { return }
        intentOpenedSession = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, state == .idle else { return }
            endSession("Action Button dictation done")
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
        case .off:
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
    private var muteMicForTest = false

    /// Test hook for the Action Button path: HOVIR_INTENT_TEST=/path/to.wav runs the real dictateFromIntent
    /// twice (start, then stop) with the WAV's speech in between, instead of the mic. Then read intent.log and
    /// the clipboard (xcrun simctl pbpaste).
    @MainActor
    func runIntentTest(_ path: String) async {
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buf)) != nil, let ch = buf.floatChannelData else { return intentLog("test wav unreadable") }
        let pcm = Array(UnsafeBufferPointer(start: ch[0], count: Int(buf.frameLength)))
        muteMicForTest = true
        intentLog("TEST: press 1")
        do { _ = try await dictateFromIntent() } catch { intentLog("TEST: start threw \(error.localizedDescription)") }
        for i in stride(from: 0, to: pcm.count, by: 1600) {
            let chunk = Array(pcm[i..<min(i + 1600, pcm.count)])
            queue.async { self.feed(chunk) }
            try? await Task.sleep(for: .milliseconds(100))  // real time, as the mic would
        }
        try? await Task.sleep(for: .seconds(1))
        intentLog("TEST: press 2")
        do {
            let text = try await dictateFromIntent() ?? ""
            intentLog("TEST: action returned \(text.count) chars: \(text.prefix(24))…")
        } catch { intentLog("TEST: stop threw \(error.localizedDescription)") }
        try? await Task.sleep(for: .seconds(3))
        intentLog("TEST: done · clipboard \(UIPasteboard.general.string?.count ?? 0) chars")
        muteMicForTest = false
    }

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
        if state == .idle, let timeout = idleTimeout, Date().timeIntervalSince(lastActivity) > timeout {
            endSession()
            return
        }
        publish()
    }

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
