import SwiftUI
import UIKit

final class KeyboardModel: ObservableObject {
    #if DEBUG
    static var alive = 0
    #endif
    @Published var shared = SharedState()
    @Published var levels: [Float] = []
    @Published var needsGlobe = true
    @Published var hasFullAccess = true
    /// no Full Access now, though it had it before (iOS drops it on a reinstall until it's switched off and on)
    @Published var accessReset = false
    @Published var langs = ""
    @Published private(set) var webState: WebEngine.State = .loading
    @Published private(set) var webPartial = ""

    /// in-keyboard dictation (WebKit mic + wasm); the app session is the fallback when it fails. Made as the
    /// keyboard shows, let go when it hides (`dropWeb`): a fresh page each appearance, as WebKit keeps a page that
    /// lived through a hide "hidden" (no mic: Messages, the mic open and no sound); and never kept after, which
    /// piled them up under fast globe taps and froze the phone.
    var web: WebEngine {
        if let engine { return engine }
        let e = WebEngine()
        engine = e
        attachWeb()
        controller?.hostEngine(e.webView)
        return e
    }
    /// the engine, if this appearance has made one (to stop or put away without making one)
    private(set) var engine: WebEngine?
    /// The engine's page goes (its WebKit process ends with it).
    func dropWeb() {
        engine?.tearDown()
        engine = nil
        webState = .loading
    }
    /// touch surface for the full layout's keys
    let touch = KeyTouchSurface()
    private var webFirstChunk = true
    /// voice-only (one button) or a full typing keyboard with a mic key (Settings in the app)
    @Published var layout: KeyboardLayout = .voice
    /// space iOS adds above the keyboard right now (after a switch back), taken off our own suggestion strip
    @Published var topCompensation: CGFloat = 0
    /// extra height on top while emoji search is open (its search field and results row)
    @Published var extraHeight: CGFloat = 0 {
        didSet { if oldValue != extraHeight { controller?.applyHeight() } }
    }
    /// KeyboardView.scale mirrored, so views re-render when it changes (rotation)
    @Published var scale: CGFloat = 1
    // the current in-keyboard utterance, for History (the app files it; see Bridge.queueHistory)
    private var webLang = ""
    private var webOriginal = ""
    private var webStarted = Date()
    /// the field the mic was tapped in (InputField), for History
    private var webField: InputField?

    private weak var controller: KeyboardViewController?
    private let darwin = DarwinObserver()
    private var timer: Timer?
    private var utterance: Int
    /// characters of `shared.committed` already inserted for `utterance`
    private var inserted: Int

    init(controller: KeyboardViewController) {
        self.controller = controller
        #if DEBUG
        Self.alive += 1
        KeyTouchSurface.debug("model init, alive \(Self.alive)")
        #endif
        // start in sync, so text dictated before this keyboard appeared isn't inserted again
        let s = Bridge.load()
        utterance = s.utterance
        inserted = s.committed.count
        shared = s
        // the user's text replacements and contacts' names (what the system keyboard knows too)
        controller.requestSupplementaryLexicon { [weak self] lexicon in
            let entries = lexicon.entries.map { (input: $0.userInput, text: $0.documentText) }
            DispatchQueue.main.async { self?.lexicon = entries }
        }
        darwin.observe(.update) { [weak self] in self?.refresh() }
        // the heartbeat only shows up by polling (a killed app posts nothing)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }

    /// The engine reports to this model.
    private func attachWeb() {
        guard let web = engine else { return }
        web.onState = { [weak self] s in
            self?.webState = s
            if s != .listening { self?.webFinishing = false }
            if case .failed = s { self?.micPending = false }
            self?.settlePending()
            if case .failed(let why) = s { NSLog("Hovir web engine: %@", why) }
        }
        web.onPartial = { [weak self] w in self?.webPartial = w.joined(separator: " ") }
        // the keyboard types what was said, never a translation (translation is the app's)
        web.onCommit = { [weak self] w in
            guard let self else { return }
            // Settings › Dictation › Word Replacements, as in the app
            var text = SentenceRejoin.text(Bridge.applyReplacements(Self.clean(w)))
            guard !text.isEmpty else { return }
            // a sentence the last commit closed at a pause, which this one continues: its mark typed as a comma
            if let joined = SentenceRejoin.boundary(before: sessionText, next: text), undoLastMark() { text = joined }
            webFirstChunk = false
            webPartial = ""
            webOriginal = webOriginal.isEmpty ? text : SentenceRejoin.text(webOriginal + " " + text)  // History's copy alike
            insert(text)
        }
        web.onLanguage = { [weak self] l in self?.webLang = l }
        web.onLevel = { [weak self] v in
            guard let self else { return }
            levels.append(v)
            if levels.count > 40 { levels.removeFirst(levels.count - 40) }
        }
        web.onStopped = { [weak self] in
            guard let self else { return }
            webFinishing = false
            webPartial = ""
            let audio = web.takeRecording()
            let duration = Date().timeIntervalSince(webStarted)
            // no words: kept only as a recording (Keep Recordings), and only if it's a second or more
            guard !webOriginal.isEmpty || (audio != nil && duration >= 1) else {
                if let audio { try? FileManager.default.removeItem(at: Bridge.keyboardAudioDir.appendingPathComponent(audio)) }
                return
            }
            if Bridge.keyboardHistory { Bridge.queueHistory(QueuedDictation(
                text: webOriginal, translation: nil, lang: webLang.isEmpty ? langs : webLang,
                date: webStarted, duration: duration, audio: audio, field: webField?.rawValue)) }
            webOriginal = ""
        }
        webState = web.state
    }

    var webListening: Bool { webState == .listening }
    var webUsable: Bool { if case .failed = webState { false } else { true } }
    var level: Float { webListening ? (levels.last ?? 0) : shared.level }
    var partial: String { webListening ? webPartial : shared.partial }

    deinit {
        timer?.invalidate()
        #if DEBUG
        Self.alive -= 1
        KeyTouchSurface.debug("model deinit, alive \(Self.alive)")
        #endif
    }

    var listening: Bool {
        #if DEBUG
        if previewListening || Self.previewState == "recording" { return true }
        #endif
        return (webListening && !webFinishing) || (shared.alive && shared.state == "listening")
    }

    #if DEBUG
    // Xcode previews (KeyboardPreviews.swift): states a preview can't reach by typing
    var previewListening = false
    var previewPage: String?
    func setPreviewSuggestions(_ s: [Suggestion]) { suggestions = s }
    #endif
    /// stopped, the words still coming: the last of the speech decoded (beam search over the whole utterance) and
    /// typed, by the app or by the keyboard's own engine (a second or two after a long message). Shown, so the
    /// keyboard doesn't look done (or stuck) before the text is in.
    var finishing: Bool {
        #if DEBUG
        // the app's HOVIR_KB_STATE=finishing (with HOVIR_KB_PREVIEW): drawn finishing, to look at in the simulator
        if Self.previewState == "finishing" { return true }
        #endif
        return webFinishing || (shared.alive && shared.state == "finishing")
    }
    #if DEBUG
    /// the app's HOVIR_KB_STATE: "recording" or "finishing" (nil: as it really is)
    /// read again each time the keyboard appears (its process outlives the app's launches)
    static var previewState: String?
    private var previewLevels: Timer?
    /// the app's HOVIR_KB_LOOK: a design study for the voice keyboard (`VoiceLooks.swift`; nil: the real one)
    static var voiceLook: VoiceLook?
    func readPreviewState() {
        Self.previewState = Bridge.groupURL.flatMap {
            try? String(contentsOf: $0.appendingPathComponent("kb-preview-state"), encoding: .utf8)
        }
        Self.voiceLook = Bridge.groupURL.flatMap {
            try? String(contentsOf: $0.appendingPathComponent("kb-voice-look"), encoding: .utf8)
        }.flatMap(VoiceLook.init)
        previewLevels?.invalidate(); previewLevels = nil
        // recording: a voice-like level for the waveform and the mic key's ring
        guard Self.previewState == "recording" else { return }
        var t = 0.0
        previewLevels = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            t += 0.08
            let v = Float(max(0.05, 0.45 + 0.35 * sin(t * 5) * sin(t * 1.3)))
            MainActor.assumeIsolated {
                guard let self else { return }
                self.levels.append(v)
                if self.levels.count > 40 { self.levels.removeFirst(self.levels.count - 40) }
            }
        }
    }
    #endif
    /// the keyboard's own engine was told to stop and hasn't said it has (its "stopped" comes after the last words)
    @Published private(set) var webFinishing = false
    private var webFinishTimeout: DispatchWorkItem?

    enum Phase { case noAccess, off, ready, listening, finishing }

    var phase: Phase {
        if !hasFullAccess { return .noAccess }
        if webFinishing { return .finishing }
        if webListening { return .listening }
        if webUsable && !(shared.alive && shared.state != "idle") { return .ready }
        if !shared.alive { return .off }
        switch shared.state {
        case "listening": return .listening
        case "finishing": return .finishing
        default: return .ready
        }
    }

    func refresh() {
        let s = Bridge.load()
        shared = s
        settlePending()
        #if DEBUG
        // Recording Mode › Through App: how long the app took to start listening after the press (kb-timing.log)
        if appAskedAt > 0, s.alive, s.state == "listening" {
            let ms = (CACurrentMediaTime() - appAskedAt) * 1000
            appAskedAt = 0
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) {
                let url = dir.appendingPathComponent("kb-timing.log")
                let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                try? (old + "\(Date()) app session: start→listening \(Int(ms)) ms\n").write(to: url, atomically: true, encoding: .utf8)
            }
        }
        #endif
        if s.utterance != utterance {
            utterance = s.utterance
            inserted = 0
            levels = []
        }
        // the app publishes ~12 level updates a second while listening; keep the recent ones for the waveform
        if shared.alive && shared.state == "listening" && !webListening {
            levels.append(s.level)
            if levels.count > 40 { levels.removeFirst(levels.count - 40) }
        }
        guard s.committed.count > inserted else { return }
        insert(String(s.committed.dropFirst(inserted)))
        inserted = s.committed.count
    }


    /// The mic was pressed to start and the engine isn't listening yet / pressed to stop and it still is: the
    /// keys show the new state at once (the engine takes a moment), and catch up with the real one.
    @Published var micPending = false
    @Published var stopPending = false
    /// what the mic key and space bar show: recording from the press on, until the press that stops it
    var showsRecording: Bool { stopPending ? false : (listening || micPending) }

    private func settlePending() {
        if listening { micPending = false } else { stopPending = false }
    }

    func micTapped() {
        guard hasFullAccess else { return }
        #if DEBUG
        KeyTouchSurface.debug(String(format: "micTapped listening=%d webListening=%d pending=%d alive=%d state=%@ webUsable=%d",
                                     listening ? 1 : 0, webListening ? 1 : 0, micPending ? 1 : 0, shared.alive ? 1 : 0,
                                     shared.state, webUsable ? 1 : 0))
        #endif
        // still finishing the last message: wait for its words (a new start now would race the engine)
        if webFinishing { return }
        // pressed again before the engine started: cancel
        if micPending && !listening {
            micPending = false
            engine?.stop()
            return
        }
        if listening {
            stopPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.stopPending = false }
        }
        // a new recording: its own message (what redo and rewrite act on); the last one kept aside, in case
        // this press turns out to be a hold for the redo menu (cancelForRedo)
        if !listening && !webListening {
            previousSession = (sessionText, sessionHeld)
            sessionText = ""; sessionHeld = false
            discarding = false
        }
        if webListening {
            webFinishing = true
            // never stuck showing it: the engine's "stopped" always comes, but not if its process died
            webFinishTimeout?.cancel()
            let timeout = DispatchWorkItem { [weak self] in self?.webFinishing = false }
            webFinishTimeout = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: timeout)
            engine?.stop(); return
        }
        // the full layout dictates in the language on its UA/EN key; the voice layout in the app's choice
        let typing = UserDefaults.standard.string(forKey: "typingLang") ?? typingLang
        let dictationLang = keyboardFixedLanguage ?? (layout == .full ? typing : "")
        if Bridge.keyboardDictationLang != dictationLang { Bridge.keyboardDictationLang = dictationLang }
        // the kind of field this goes into (a message, a search…), kept with it in History
        webField = InputField.of(returnKey: proxy?.returnKeyType, keyboard: proxy?.keyboardType, content: proxy?.textContentType)
        if Bridge.keyboardField != webField { Bridge.keyboardField = webField }
        // the app's session first when it's running and idle: it records with its own fast mic (~0.1 s to start,
        // against ~0.8 s for WebKit's); otherwise the in-keyboard path (unless the app is busy finishing)
        if shared.alive && shared.state == "idle" {
            showPending()
            startedInApp = true
            appAskedAt = CACurrentMediaTime()
            Bridge.post(.start)
            return
        }
        if webUsable && !(shared.alive && shared.state != "idle") {
            Task { @MainActor in Speaker.shared.stop() }
            webFirstChunk = true
            levels = []
            webPartial = ""
            webOriginal = ""
            webStarted = Date()
            showPending()
            startedInApp = false
            web.start(langs: dictationLang.isEmpty ? langs : dictationLang)
            return
        }
        guard shared.alive else {
            controller?.openHostApp(listen: true)
            return
        }
        if !listening { showPending() }
        Bridge.post(listening ? .stop : .start)
    }

    /// The finger touched the mic (before it lifts): the in-keyboard mic starts opening now.
    func micTouchDown() {
        // once per touch (the drag reports every movement)
        let now = CACurrentMediaTime()
        guard now - lastPrewarm > 1 else { return }
        lastPrewarm = now
        guard hasFullAccess, !listening, !micPending, webUsable, !(shared.alive && shared.state == "idle") else { return }
        web.prewarm()
    }
    private var lastPrewarm: CFTimeInterval = 0

    /// recording shown from the press; if the engine hasn't started in 3 s, back to how it really is
    private func showPending() {
        micPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, micPending, !listening else { return }
            micPending = false
        }
    }

    func setLangs(_ code: String) {
        langs = code
        Bridge.langs = code  // the app reads it at the start of the next utterance
    }

    func nextKeyboard() { controller?.advanceToNextInputMode() }
    func backspace() { controller?.textDocumentProxy.deleteBackward() }

    /// Deletes the word before the cursor and the spaces after it (held delete, swipe left on delete).
    func deleteWord() {
        guard let proxy else { return }
        let before = proxy.documentContextBeforeInput ?? ""
        guard !before.isEmpty else { return proxy.deleteBackward() }
        var n = 0
        var chars = Array(before)
        while let c = chars.last, c.isWhitespace { chars.removeLast(); n += 1 }
        if let c = chars.last, !(c.isLetter || c.isNumber || c == "'" || c == "’") {
            n += 1  // punctuation goes on its own
        } else {
            while let c = chars.last, c.isLetter || c.isNumber || c == "'" || c == "’" { chars.removeLast(); n += 1 }
        }
        lastCorrection = nil
        for _ in 0..<max(1, n) { proxy.deleteBackward() }
    }

    /// Space-bar trackpad: moves the cursor by whole characters.
    func moveCursor(_ by: Int) {
        guard by != 0 else { return }
        lastCorrection = nil
        proxy?.adjustTextPosition(byCharacterOffset: by)
    }

    // MARK: haptics (Settings › Key Haptics; needs Full Access)

    var haptics = false
    /// Settings › Mic Key Color: grey instead of blue
    @Published var micGrey = false
    /// the key style: flat keys (the default) or Liquid Glass ones, not offered in Settings (published: the keys redraw)
    @Published var glassKeys = false
    private let keyTap = UIImpactFeedbackGenerator(style: .light)
    private let tick = UISelectionFeedbackGenerator()

    func keyHaptic() {
        guard haptics, hasFullAccess else { return }
        keyTap.impactOccurred(intensity: 0.7)
        keyTap.prepare()
    }

    private let micTap = UIImpactFeedbackGenerator(style: .medium)

    /// The mic key, always (like a real button): a firm tap the moment the finger lands.
    func micHaptic() {
        guard hasFullAccess else { return }
        micTap.impactOccurred(intensity: 0.85)
        micTap.prepare()
    }

    /// Always on for the gestures (trackpad, swipes): they have no sound to confirm them.
    /// this keyboard's own language (Settings › Keyboard › Language per Keyboard, or a tap on the Voice Only keyboard's tag);
    /// nil: Multilang. Published: the tag redraws
    @Published var fixedLanguage: String? = keyboardFixedLanguage

    /// The Voice Only keyboard's tag tapped: the next language (MULTI → each language here → MULTI), kept for this
    /// keyboard as Settings' choice is (the full layout and the app's Settings follow). Not while recording.
    func nextLanguage() {
        guard let slot = keyboardSlot, !showsRecording, !finishing else { return }
        let next = Bridge.nextKeyboardLanguage(after: keyboardFixedLanguage ?? Bridge.multiSlot, offered: Bridge.typingLanguagesAll)
        Bridge.setKeyboardLanguage(next, slot: slot)
        keyboardFixedLanguage = slotLanguage()
        fixedLanguage = keyboardFixedLanguage
        gestureHaptic()
    }

    func gestureHaptic() {
        guard hasFullAccess else { return }
        tick.selectionChanged()
        tick.prepare()
    }

    // MARK: typing (full layout)

    var proxy: UITextDocumentProxy? { controller?.textDocumentProxy }

    /// The field asks for digits (a code, an amount, a phone number): the full layout opens on its number pad.
    var wantsNumberPad: Bool {
        guard let t = proxy?.keyboardType else { return false }
        return [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad].contains(t)
    }

    func click() { UIDevice.current.playInputClick() }

    /// "en" / "uk": the full layout's letters (autocorrect and plausibility use its dictionary)
    var typingLang = "en"

    func type(_ s: String) {
        UIDevice.current.playInputClick()
        KeyTouchSurface.debug("  type \(s) proxy:\(proxy == nil ? "nil" : "ok")")
        // punctuation ends a word: correct it first, as iOS does
        if let c = s.first, s.count == 1, ".,!?;:".contains(c) { autocorrectWord(before: s); rememberNext() }
        else { lastCorrection = nil }
        if s == "-", smartDash(s) { return }
        proxy?.insertText(smartQuote(s))
    }

    /// Straight quotes become curly ones by context, as the system keyboard types them, unless the field turns
    /// smart quotes off (code, passwords): “ ‘ after a space/start/opening bracket, else ” ’ (’ = apostrophe).
    private func smartQuote(_ s: String) -> String {
        guard s == "\"" || s == "'", let proxy, proxy.smartQuotesType != .no else { return s }
        let before = proxy.documentContextBeforeInput ?? ""
        return SmartPunctuation.quote(s, before: before, lang: punctuationLang(before))
    }

    /// The language punctuation follows: the last word's (Cyrillic: Ukrainian), else the typing language.
    private func punctuationLang(_ before: String) -> String {
        let last = before.split(whereSeparator: { !$0.isLetter }).last.map(String.init)
        return nextWordLang(for: last)
    }

    /// Hyphens that become a dash (two in a row; in Ukrainian, one between spaces), where the field allows it.
    private func smartDash(_ s: String) -> Bool {
        guard let proxy, proxy.smartDashesType != .no else { return false }
        let before = proxy.documentContextBeforeInput ?? ""
        guard let r = SmartPunctuation.dash(typing: s, before: before, lang: punctuationLang(before)) else { return false }
        for _ in 0..<r.delete { proxy.deleteBackward() }
        proxy.insertText(r.insert)
        lastCorrection = nil
        return true
    }

    /// Space; a double space after a word becomes ". " like the system keyboard.
    func space() {
        UIDevice.current.playInputClick()
        guard let proxy else { return }
        let before = proxy.documentContextBeforeInput ?? ""
        if smartDash(" ") { return }  // Ukrainian: "Київ - " becomes "Київ — "
        if before.hasSuffix(" "), let c = before.dropLast().last, c.isLetter || c.isNumber {
            lastCorrection = nil
            proxy.deleteBackward()
            proxy.insertText(". ")
        } else {
            autocorrectWord(before: " ")
            rememberNext()
            proxy.insertText(" ")
        }
    }

    func newline() {
        UIDevice.current.playInputClick()
        autocorrectWord(before: "\n")
        rememberNext()
        proxy?.insertText("\n")
    }

    /// Delete key (first press): right after an autocorrection, put back what was typed (like iOS).
    func deleteKey() {
        if let c = lastCorrection, let proxy, (proxy.documentContextBeforeInput ?? "").hasSuffix(c.corrected + c.separator) {
            for _ in 0..<(c.corrected.count + c.separator.count) { proxy.deleteBackward() }
            proxy.insertText(c.original)
            learn(c.original)  // undone: not corrected again
            // nor taught as the next word: the corrected one was learned at the space
            if let l = lastRemembered, l.word.lowercased() == c.corrected.lowercased() { memory?.unlearn(l.word, after: l.context) }
            lastRemembered = nil
            lastCorrection = nil
            KeyTouchSurface.debug("  autocorrect undone: \(c.corrected) -> \(c.original)")
            return
        }
        lastCorrection = nil
        backspace()
    }

    // MARK: autocorrect

    private var lastCorrection: (original: String, corrected: String, separator: String)?

    /// The word just typed, if the dictionary doesn't know it, becomes iOS's closest suggestion: a missed or
    /// mis-hit letter is fixed when the word ends, as on the system keyboard. Off in Settings, and in fields
    /// that turn autocorrection off (passwords, URLs, codes).
    private func autocorrectWord(before separator: String) {
        lastCorrection = nil
        guard autocorrectAllowed, let proxy, let word = currentWord(), let fixed = fix(for: word) else { return }
        for _ in 0..<word.count { proxy.deleteBackward() }
        proxy.insertText(fixed)
        lastCorrection = (word, fixed, separator)
        KeyTouchSurface.debug("  autocorrect \(word) -> \(fixed)")
    }

    private var autocorrectAllowed: Bool {
        guard Bridge.keyboardAutocorrect, let proxy else { return false }
        return proxy.autocorrectionType != .no && proxy.keyboardType != .URL && proxy.keyboardType != .emailAddress
    }

    /// The dictionary for a word: Ukrainian for Cyrillic; for Latin letters the typing language's (English when the
    /// Ukrainian layout is showing).
    private func checkerLanguage(for word: String) -> String? {
        let cyrillic = word.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
        let lang = cyrillic ? "uk" : (typingLang == "uk" ? "en" : typingLang)
        let preferred = Bridge.dictionary(for: lang)
        return checkerLanguages.contains(preferred) ? preferred : checkerLanguages.first(where: { $0.hasPrefix(lang) })
    }

    /// The word right before the cursor (letters and apostrophes), nil if none or right after a digit/@//.
    private func currentWord() -> String? {
        let context = proxy?.documentContextBeforeInput ?? ""
        let word = String(context.reversed().prefix { $0.isLetter || $0 == "'" || $0 == "’" }.reversed())
        guard !word.isEmpty else { return nil }
        if let prev = context.dropLast(word.count).last, prev.isNumber || prev == "@" || prev == "/" { return nil }
        return word
    }

    /// The user's text replacements and contacts' names (UILexicon), loaded when the keyboard starts.
    private var lexicon: [(input: String, text: String)] = []

    /// What autocorrect makes of `word` when it ends, as the system keyboard does: the user's text replacement
    /// ("omw" -> "On my way!"); an English contraction or a lone "i"; else the dictionary's likeliest fix. Never
    /// for a contact's name or a word the user taught it (by undoing a correction or tapping the word as typed).
    private func fix(for word: String) -> String? {
        if let phrase = Autocorrect.replacement(for: word, in: lexicon) { return phrase }
        if Autocorrect.isKnown(word, in: lexicon) || UITextChecker.hasLearnedWord(word) { return nil }
        if checkerLanguage(for: word)?.hasPrefix("en") == true, let fixed = Autocorrect.englishFix(word) {
            return apostrophes(fixed)
        }
        return correction(for: word)
    }

    /// ' as the field types it: ’ where smart quotes are on (as the system keyboard writes "don’t").
    private func apostrophes(_ s: String) -> String {
        proxy?.smartQuotesType == .no ? s : s.replacingOccurrences(of: "'", with: "’")
    }

    /// The dictionary's likeliest fix for a misspelled word (Autocorrect.best: neighbouring keys and a missed
    /// letter first), the word's capital kept; nil if the word is fine, ALLCAPS, or nothing is close.
    private func correction(for word: String) -> String? {
        guard word.count >= 2, word.contains(where: \.isLowercase), let language = checkerLanguage(for: word) else { return nil }
        let range = NSRange(location: 0, length: (word as NSString).length)
        guard checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false,
                                            language: language).location != NSNotFound,
              let guesses = checker.guesses(forWordRange: range, in: word, language: language),
              let guess = Autocorrect.best(typed: word, guesses: guesses) else { return nil }
        let fixed = Self.matchCase(guess, to: word)
        return fixed == word ? nil : fixed
    }

    /// The user kept a word autocorrect would change: it's learned, and left alone from now on (as iOS does).
    private func learn(_ word: String) {
        guard !UITextChecker.hasLearnedWord(word), word.count >= 2 else { return }
        UITextChecker.learnWord(word)
    }

    private static func matchCase(_ s: String, to word: String) -> String {
        word.first?.isUppercase == true ? s.prefix(1).uppercased() + s.dropFirst() : s
    }

    // MARK: suggestions (the strip above the keys)

    struct Suggestion: Equatable {
        enum Kind { case verbatim, correction, completion, prediction }
        let text: String
        let kind: Kind
    }

    /// Up to three, left to right like the system bar: what was typed (when it would be corrected), the
    /// correction (what space will do), completions of the word in progress.
    @Published private(set) var suggestions: [Suggestion] = []

    func updateSuggestions() {
        guard let word = currentWord(), let language = checkerLanguage(for: word) else {
            // no word in progress: the likeliest next words (after a finished word, or at a sentence's start)
            let next = predictions()
            if next != suggestions { suggestions = next }
            return
        }
        // left: as typed; center: the correction (what space will do) or the best completion; right: next
        var out = [Suggestion(text: word, kind: .verbatim)]
        if autocorrectAllowed, let fixed = fix(for: word) { out.append(Suggestion(text: fixed, kind: .correction)) }
        let range = NSRange(location: 0, length: (word as NSString).length)
        let dictionary = checker.completions(forPartialWordRange: range, in: word.lowercased(), language: language) ?? []
        // the words the sentence so far makes likely first ("I want to g": go), then the more common ones
        let lang = nextWordLang(for: word), m = model(for: lang)
        let before = proxy?.documentContextBeforeInput ?? ""
        let sentence = NextWord.sentence(before: String(before.dropLast(word.count)) + " ") ?? []
        let contextual = nextWordsAllowed ? (memory?.next(after: sentence) ?? []) + (m?.next(after: sentence, limit: 6) ?? []) : []
        let completions = NextWord.completions(prefix: word, contextual: contextual, dictionary: dictionary, rank: { m?.rank($0) })
            .map { Self.matchCase($0, to: word) }
            .filter { c in c != word && !out.contains { $0.text == c } }
        for c in completions where out.count < 3 { out.append(Suggestion(text: c, kind: .completion)) }
        if out.count == 1 { out = [] }  // nothing beyond the word itself
        if out != suggestions { suggestions = out }
    }

    /// Tapping a suggestion: it replaces the word being typed, then a space (verbatim: keep it, no correction).
    func apply(_ s: Suggestion) {
        UIDevice.current.playInputClick()
        guard let proxy else { return }
        if let word = currentWord() { for _ in 0..<word.count { proxy.deleteBackward() } }
        if s.kind == .verbatim && suggestions.contains(where: { $0.kind == .correction }) { learn(s.text) }
        rememberNext(s.text)
        proxy.insertText(s.text + " ")
        lastCorrection = nil
        updateSuggestions()
        contextTick &+= 1
    }

    // MARK: next words (the strip when no word is being typed)

    /// What the user typed after which words (both keyboards share it); loaded when the keyboard appears, so a
    /// "forget" in the app's Settings is seen, and saved when it hides.
    private var memory: NextWordMemory?
    private var models: [String: NextWordModel] = [:]
    private var missingModels: Set<String> = []

    func loadMemory() { memory = NextWordMemory(url: Bridge.nextWordMemoryURL) }
    func saveMemory() { memory?.save() }

    /// Fields where suggesting or learning words would be wrong: passwords, addresses, codes and numbers, fields
    /// that turn text help off; and when the user turned it off in Settings.
    private var nextWordsAllowed: Bool {
        guard Bridge.keyboardPredictions, let proxy, proxy.isSecureTextEntry != true,
              proxy.autocorrectionType != .no else { return false }
        let excluded: [UIKeyboardType] = [.URL, .emailAddress, .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad,
                                          .numbersAndPunctuation, .twitter, .webSearch]
        return !excluded.contains(proxy.keyboardType ?? .default)
    }

    /// The typing language's model, from the app's bundle (the keyboard sits inside it; one copy for both keyboards).
    private func model(for lang: String) -> NextWordModel? {
        if let m = models[lang] { return m }
        guard !missingModels.contains(lang) else { return nil }
        let own = Bundle.main.bundleURL
        let app = own.deletingLastPathComponent().deletingLastPathComponent()  // Hovir.app/PlugIns/x.appex -> Hovir.app
        let m = [own, app].lazy.compactMap { NextWordModel(url: $0.appendingPathComponent("NextWord/\(lang).ngram")) }.first
        if let m { models[lang] = m } else { missingModels.insert(lang) }
        return m
    }

    /// A word's language, as autocorrect's dictionary decides it: Cyrillic is Ukrainian, Latin the typing language
    /// (English when the Ukrainian layout is showing); no word (a sentence's start), the layout's.
    private func nextWordLang(for word: String?) -> String {
        guard let word else { return typingLang }
        if word.unicodeScalars.contains(where: { (0x0400...0x04FF).contains($0.value) }) { return "uk" }
        return typingLang == "uk" ? "en" : typingLang
    }

    /// Up to three likely next words: the user's own (typed at least twice there) first, then the model's;
    /// capitalized at a sentence's start.
    private func predictions() -> [Suggestion] {
        guard nextWordsAllowed, let tokens = NextWord.sentence(before: proxy?.documentContextBeforeInput ?? "") else { return [] }
        let lang = nextWordLang(for: tokens.last)
        var words: [String] = []
        for w in (memory?.next(after: tokens) ?? []) + (model(for: lang)?.next(after: tokens) ?? [])
        where !words.contains(where: { $0.lowercased() == w.lowercased() }) {
            words.append(w)
        }
        let capital = wantsCapital
        return words.prefix(3).map { w in
            Suggestion(text: capital ? w.prefix(1).uppercased() + w.dropFirst() : w, kind: .prediction)
        }
    }

    /// The word just finished (before its space or punctuation, after any correction), or a tapped suggestion (the
    /// word in progress already removed), is remembered after the sentence before it. A sentence's first word is
    /// remembered without the capital it got for being first.
    private func rememberNext(_ tapped: String? = nil) {
        guard nextWordsAllowed, let memory, let word = tapped ?? currentWord() else { return }
        let before = proxy?.documentContextBeforeInput ?? ""
        guard let context = NextWord.sentence(before: String(tapped == nil ? before.dropLast(word.count) : Substring(before)) + " ")
        else { return }
        let first = context.isEmpty && word != "I" && word.dropFirst().allSatisfy { !$0.isUppercase }
        let learned = first ? word.prefix(1).lowercased() + word.dropFirst() : word
        memory.learn(learned, after: context)
        lastRemembered = (learned, context)
    }

    /// The last word remembered, so undoing the autocorrection that produced it takes it back.
    private var lastRemembered: (word: String, context: [String])?

    // MARK: capitals & plausibility (full layout)

    /// Bumped when the text around the cursor may have changed (the field changed, the keyboard appeared):
    /// the keyboard re-decides the automatic capital.
    @Published var contextTick = 0

    /// A capital is due: start of the field, a new line, or after . ? ! … and a space. Fields that ask for no
    /// capitals (email, URL, password…) never get one; "words" fields capitalize every word.
    var wantsCapital: Bool {
        guard let proxy else { return false }
        switch proxy.autocapitalizationType {
        case .some(.none): return false
        case .some(.allCharacters): return true
        default: break
        }
        let before = proxy.documentContextBeforeInput ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || before.hasSuffix("\n") { return true }
        guard before.last == " " else { return false }
        if proxy.autocapitalizationType == .words { return true }
        return [".", "!", "?", "…"].contains(trimmed.last!)
    }

    private let checker = UITextChecker()
    private var priorCache: [String: Double] = [:]
    private lazy var checkerLanguages = UITextChecker.availableLanguages

    /// How plausible typing `letter` is right now: 1 when the word so far + it can still become a word (or
    /// there's no word yet, or no dictionary), low when it can't. Used only for touches near a key's edge.
    func letterPrior(_ letter: String, lang: String) -> Double {
        let before = proxy?.documentContextBeforeInput ?? ""
        let word = String(before.reversed().prefix { $0.isLetter || $0 == "'" || $0 == "’" }.reversed()).lowercased()
        guard !word.isEmpty else { return 1 }
        let preferred = Bridge.dictionary(for: lang)
        guard let language = checkerLanguages.contains(preferred) ? preferred
                : checkerLanguages.first(where: { $0.hasPrefix(lang) }) else { return 1 }
        let prefix = word + letter.lowercased()
        if let cached = priorCache[language + prefix] { return cached }
        let range = NSRange(location: 0, length: (prefix as NSString).length)
        let completes = !(checker.completions(forPartialWordRange: range, in: prefix, language: language) ?? []).isEmpty
        let isWord = checker.rangeOfMisspelledWord(in: prefix, range: range, startingAt: 0, wrap: false,
                                                   language: language).location == NSNotFound
        let value = completes || isWord ? 1.0 : 0.12
        if priorCache.count > 2000 { priorCache.removeAll() }
        priorCache[language + prefix] = value
        return value
    }

    var returnLabel: String {
        switch proxy?.returnKeyType {
        case .go: "go"
        case .search, .google, .yahoo: "search"
        case .send: "send"
        case .done: "done"
        case .next: "next"
        case .join: "join"
        case .route: "route"
        case .continue: "continue"
        default: "return"
        }
    }

    /// Off while the field is empty if it asks for that (search fields usually do), as on the system keyboard.
    var returnEnabled: Bool {
        _ = contextTick  // re-read when the text changes
        guard let proxy, proxy.enablesReturnKeyAutomatically == true else { return true }
        return proxy.hasText
    }

    /// Search / go / send…: the system keyboard paints these blue while they can act.
    var returnIsAction: Bool { returnLabel != "return" }

    // MARK: inserting dictation

    /// Words from the recognizer as one string: trimmed, single spaces.
    static func clean(_ words: [String]) -> String {
        words.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Inserts dictated text with exactly the spacing it needs: none at the start of the field, after a space,
    /// a new line or an opening bracket/quote, or before punctuation; one space after a word.
    private func insert(_ raw: String) {
        guard !discarding, let proxy = controller?.textDocumentProxy else { return }
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = text.first else { return }
        var out = text
        if let last = proxy.documentContextBeforeInput?.last,
           !last.isWhitespace, !"([{«„“\"'".contains(last), !".,!?;:…)]}»”".contains(first) {
            out = " " + out
        }
        proxy.insertText(out)
        sessionText += out
        sessionHeld = true
    }

    /// The mark this dictation typed last, right before the cursor, made a comma (SentenceRejoin.boundary).
    private func undoLastMark() -> Bool {
        guard !discarding, let proxy, !sessionText.isEmpty,
              proxy.documentContextBeforeInput?.hasSuffix(String(sessionText.suffix(12))) == true else { return false }
        proxy.deleteBackward()
        proxy.insertText(",")
        sessionText = String(sessionText.dropLast()) + ","
        return true
    }

    // MARK: redoing a held message

    /// What the current (or last) recording typed, as inserted (held or tapped on and off alike), and whether
    /// it typed anything: that message can be redone or rewritten while it's by the cursor.
    private var sessionText = ""
    private var sessionHeld = false
    /// the message before the recording that just started, and where that recording runs
    private var previousSession = ("", false)
    private var startedInApp = false
    /// when the app's session was asked to listen (DEBUG timing)
    private var appAskedAt: CFTimeInterval = 0
    /// the recording a hold started was cancelled for the redo menu: whatever it still delivers isn't typed
    private var discarding = false
    /// Apple Intelligence is rewriting the held message (the mic key shows it).
    @Published private(set) var rewriting = false

    /// The held recording was let go: its message can be redone or rewritten while it's by the cursor.
    func noteHeld() { sessionHeld = !sessionText.isEmpty }

    /// ✦ is offered for English with Apple Intelligence. Not for Ukrainian: the recognizer already punctuates it,
    /// the rules rarely find anything left, and the language models tried changed words (Tools/uk-rewrite-bench).
    @MainActor var canRewrite: Bool { Rewriter.isAvailable && !UkrainianCleanup.isUkrainian(sessionText) }

    /// How much of the last held message stays (RedoRegion), if it can be redone now: held, finished, by the cursor.
    private var redoKeep: Int? { rewriting ? nil : messageKeep }

    /// The same, during a rewrite too (its result goes in only if the message is still where it was).
    private var messageKeep: Int? {
        // (a cancelled recording may still be winding down: its message is the one before it)
        guard sessionHeld, discarding || (!listening && !finishing && !micPending), let proxy else { return nil }
        return RedoRegion.keep(message: sessionText, before: proxy.documentContextBeforeInput ?? "",
                               after: proxy.documentContextAfterInput ?? "", selected: proxy.selectedText)
    }

    /// Holding the mic offers redo / rewrite (instead of a new recording) only while this is true.
    var canRedo: Bool { redoKeep != nil }

    /// the in-keyboard mic failed (its reason is worth showing)
    var webStateFailed: Bool { if case .failed = webState { true } else { false } }

    /// The cursor is inside the message: redo and rewrite start there, not at its start.
    var redoFromCursor: Bool { (redoKeep ?? 0) > 0 }

    /// Takes out the part of the held message being redone (from the cursor, or all of it); returns it.
    private func removeRedoPart() -> String? {
        guard let keep = messageKeep, let proxy else { return nil }
        let tail = String(sessionText.dropFirst(keep))
        if !(proxy.documentContextBeforeInput ?? "").hasSuffix(sessionText) {
            // the cursor is inside the message (or a selection starts there): to its end first
            proxy.adjustTextPosition(byCharacterOffset: tail.count)
        }
        for _ in 0..<tail.count { proxy.deleteBackward() }
        sessionText = String(sessionText.prefix(keep))
        return tail
    }

    /// The mic was pressed (recording started at once, so a tap never waits) and is still held after a message
    /// that can be redone: that recording is dropped, silently, and the message is the one to act on again.
    func cancelForRedo() {
        discarding = true
        (sessionText, sessionHeld) = previousSession
        if micPending || listening {
            stopPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.stopPending = false }
        }
        micPending = false
        if startedInApp { Bridge.post(.stop) } else { engine?.stop() }
    }

    /// Again: the message (from the cursor) goes, and a new recording types in its place, once the one the hold
    /// started has stopped. Stop it with the mic as usual; it can be redone again.
    func redoDictation() {
        guard removeRedoPart() != nil else { discarding = false; return }
        let kept = sessionText
        Task { @MainActor [weak self] in
            for _ in 0..<40 {  // up to 2 s for the cancelled recording to end
                guard let self, listening || finishing else { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard let self else { return }
            micTapped()
            sessionText = kept
            sessionHeld = true
        }
    }

    /// Rewrite: Apple Intelligence cleans up the held message (from the cursor) in place.
    @MainActor func rewriteHeld() {
        guard let keep = redoKeep, canRewrite else { return }
        let part = String(sessionText.dropFirst(keep)).trimmingCharacters(in: .whitespaces)
        guard !part.isEmpty else { return }
        rewriting = true
        Task { @MainActor in
            defer { rewriting = false }
            guard let out = try? await Rewriter.rewrite(part, style: .fix) else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                return
            }
            // nothing to improve: say so (a warning tap) rather than seem to do nothing
            if out == part {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            }
            // still where it was (the user may have typed meanwhile): swap it
            guard messageKeep == keep, removeRedoPart() != nil else { return }
            discarding = false  // the cancelled recording's leftovers are long gone; this text goes in
            insert(out)
            sessionHeld = true
        }
    }
}
