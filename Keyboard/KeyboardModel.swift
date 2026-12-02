import AudioToolbox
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
    @Published var langs = ""
    @Published private(set) var webState: WebEngine.State = .loading
    @Published private(set) var webPartial = ""

    /// in-keyboard dictation (WebKit mic + wasm); the app session is the fallback when it fails
    let web = WebEngine()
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
        darwin.observe(.update) { [weak self] in self?.refresh() }
        // the heartbeat only shows up by polling (a killed app posts nothing)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        web.onState = { [weak self] s in
            self?.webState = s
            if case .failed = s { self?.micPending = false }
            self?.settlePending()
            if case .failed(let why) = s { NSLog("Hovir web engine: %@", why) }
        }
        web.onPartial = { [weak self] w in self?.webPartial = w.joined(separator: " ") }
        // the keyboard types what was said, never a translation (translation is the app's)
        web.onCommit = { [weak self] w in
            guard let self else { return }
            let text = Self.clean(w)
            guard !text.isEmpty else { return }
            webFirstChunk = false
            webPartial = ""
            webOriginal += (webOriginal.isEmpty ? "" : " ") + text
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
            webPartial = ""
            guard !webOriginal.isEmpty else { return }
            if Bridge.keyboardHistory { Bridge.queueHistory(QueuedDictation(
                text: webOriginal, translation: nil, lang: webLang.isEmpty ? langs : webLang,
                date: webStarted, duration: Date().timeIntervalSince(webStarted))) }
            webOriginal = ""
        }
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
        if previewListening { return true }
        #endif
        return webListening || (shared.alive && shared.state == "listening")
    }

    #if DEBUG
    // Xcode previews (KeyboardPreviews.swift): states a preview can't reach by typing
    var previewListening = false
    var previewPage: String?
    func setPreviewSuggestions(_ s: [Suggestion]) { suggestions = s }
    #endif
    var finishing: Bool { shared.alive && shared.state == "finishing" }

    enum Phase { case noAccess, off, ready, listening, finishing }

    var phase: Phase {
        if !hasFullAccess { return .noAccess }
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

    /// iOS's begin_record / end_record tones (the ones system dictation plays).
    private static let beginRecordSound: SystemSoundID = 1113
    private static let endRecordSound: SystemSoundID = 1114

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
        // pressed again before the engine started: cancel
        if micPending && !listening {
            micPending = false
            web.stop()
            return
        }
        if listening {
            stopPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.stopPending = false }
        }
        // the system's dictation tones: begin when recording starts, end when it stops
        if Bridge.keyboardMicSound {  // Settings › Mic Sound
            AudioServicesPlaySystemSound(listening ? Self.endRecordSound : Self.beginRecordSound)
        }
        if webListening { return web.stop() }
        // the full layout dictates in the language on its UA/EN key; the voice layout in the app's choice
        let typing = UserDefaults.standard.string(forKey: "typingLang") ?? typingLang
        let dictationLang = keyboardFixedLanguage ?? (layout == .full ? typing : "")
        if Bridge.keyboardDictationLang != dictationLang { Bridge.keyboardDictationLang = dictationLang }
        // the app's session first when it's running and idle: it records with its own fast mic (~0.1 s to start,
        // against ~0.8 s for WebKit's); otherwise the in-keyboard path (unless the app is busy finishing)
        if shared.alive && shared.state == "idle" {
            showPending()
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
    func gestureHaptic() {
        guard hasFullAccess else { return }
        tick.selectionChanged()
        tick.prepare()
    }

    // MARK: typing (full layout)

    var proxy: UITextDocumentProxy? { controller?.textDocumentProxy }

    func click() { UIDevice.current.playInputClick() }

    /// "en" / "uk": the full layout's letters (autocorrect and plausibility use its dictionary)
    var typingLang = "en"

    func type(_ s: String) {
        UIDevice.current.playInputClick()
        KeyTouchSurface.debug("  type \(s) proxy:\(proxy == nil ? "nil" : "ok")")
        // punctuation ends a word: correct it first, as iOS does
        if let c = s.first, s.count == 1, ".,!?;:".contains(c) { autocorrectWord(before: s) }
        else { lastCorrection = nil }
        proxy?.insertText(smartQuote(s))
    }

    /// Straight quotes become curly ones by context, as the system keyboard types them, unless the field turns
    /// smart quotes off (code, passwords): “ ‘ after a space/start/opening bracket, else ” ’ (’ = apostrophe).
    private func smartQuote(_ s: String) -> String {
        guard s == "\"" || s == "'", let proxy, proxy.smartQuotesType != .no else { return s }
        let prev = proxy.documentContextBeforeInput?.last
        let opening = prev == nil || prev!.isWhitespace || "([{«„“‘".contains(prev!)
        if s == "\"" { return opening ? "“" : "”" }
        return opening ? "‘" : "’"
    }

    /// Space; a double space after a word becomes ". " like the system keyboard.
    func space() {
        UIDevice.current.playInputClick()
        guard let proxy else { return }
        let before = proxy.documentContextBeforeInput ?? ""
        if before.hasSuffix(" "), let c = before.dropLast().last, c.isLetter || c.isNumber {
            lastCorrection = nil
            proxy.deleteBackward()
            proxy.insertText(". ")
        } else {
            autocorrectWord(before: " ")
            proxy.insertText(" ")
        }
    }

    func newline() {
        UIDevice.current.playInputClick()
        autocorrectWord(before: "\n")
        proxy?.insertText("\n")
    }

    /// Delete key (first press): right after an autocorrection, put back what was typed (like iOS).
    func deleteKey() {
        if let c = lastCorrection, let proxy, (proxy.documentContextBeforeInput ?? "").hasSuffix(c.corrected + c.separator) {
            for _ in 0..<(c.corrected.count + c.separator.count) { proxy.deleteBackward() }
            proxy.insertText(c.original)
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
        guard autocorrectAllowed, let proxy, let word = currentWord(), let fixed = correction(for: word) else { return }
        for _ in 0..<word.count { proxy.deleteBackward() }
        proxy.insertText(fixed)
        lastCorrection = (word, fixed, separator)
        KeyTouchSurface.debug("  autocorrect \(word) -> \(fixed)")
    }

    private var autocorrectAllowed: Bool {
        guard Bridge.keyboardAutocorrect, let proxy else { return false }
        return proxy.autocorrectionType != .no && proxy.keyboardType != .URL && proxy.keyboardType != .emailAddress
    }

    /// The dictionary for a word by its script (Cyrillic: Ukrainian, else English), whatever layout is showing.
    private func checkerLanguage(for word: String) -> String? {
        let lang = word.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } ? "uk" : "en"
        let preferred = lang == "uk" ? "uk_UA" : "en_US"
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

    /// What autocorrect would make of `word`: the dictionary's closest guess (+-1 letter long, at most 2 edits,
    /// no word splits), the word's capital kept; nil if the word is fine, ALLCAPS, or nothing is close.
    private func correction(for word: String) -> String? {
        guard word.count >= 2, word.contains(where: \.isLowercase), let language = checkerLanguage(for: word) else { return nil }
        let range = NSRange(location: 0, length: (word as NSString).length)
        guard checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false,
                                            language: language).location != NSNotFound,
              let guesses = checker.guesses(forWordRange: range, in: word, language: language) else { return nil }
        // closest first; among equally close, one that only adds letters wins (a tap that didn't register is
        // the commonest slip: "helo" -> "hello", not "help"); then the dictionary's own order
        let lower = word.lowercased()
        let ranked = guesses.enumerated().compactMap { i, g -> (String, Int, Int, Int)? in
            guard !g.contains(" "), abs(g.count - word.count) <= 1 else { return nil }
            let d = Self.editDistance(g.lowercased(), lower)
            guard d <= 2 else { return nil }
            return (g, d, Self.isSubsequence(lower, of: g.lowercased()) ? 0 : 1, i)
        }.sorted { ($0.1, $0.2, $0.3) < ($1.1, $1.2, $1.3) }
        guard let guess = ranked.first?.0 else { return nil }
        let fixed = Self.matchCase(guess, to: word)
        return fixed == word ? nil : fixed
    }

    private static func matchCase(_ s: String, to word: String) -> String {
        word.first?.isUppercase == true ? s.prefix(1).uppercased() + s.dropFirst() : s
    }

    // MARK: suggestions (the strip above the keys)

    struct Suggestion: Equatable {
        enum Kind { case verbatim, correction, completion }
        let text: String
        let kind: Kind
    }

    /// Up to three, left to right like the system bar: what was typed (when it would be corrected), the
    /// correction (what space will do), completions of the word in progress.
    @Published private(set) var suggestions: [Suggestion] = []

    func updateSuggestions() {
        guard let word = currentWord(), let language = checkerLanguage(for: word) else {
            if !suggestions.isEmpty { suggestions = [] }
            return
        }
        // left: as typed; center: the correction (what space will do) or the best completion; right: next
        var out = [Suggestion(text: word, kind: .verbatim)]
        if autocorrectAllowed, let fixed = correction(for: word) { out.append(Suggestion(text: fixed, kind: .correction)) }
        let range = NSRange(location: 0, length: (word as NSString).length)
        let completions = (checker.completions(forPartialWordRange: range, in: word.lowercased(), language: language) ?? [])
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
        proxy.insertText(s.text + " ")
        lastCorrection = nil
        updateSuggestions()
        contextTick &+= 1
    }

    /// every letter of `a`, in order, appears in `b` (b = a plus missing letters)
    private static func isSubsequence(_ a: String, of b: String) -> Bool {
        var it = b.makeIterator()
        return a.allSatisfy { c in while let x = it.next() { if x == c { return true } }; return false }
    }

    private static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var prev = row[0]; row[0] = i
            for j in 1...max(b.count, 1) where !b.isEmpty {
                let cur = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = cur
            }
        }
        return a.isEmpty ? b.count : row[b.count]
    }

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
        let preferred = lang == "uk" ? "uk_UA" : "en_US"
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
        guard let proxy = controller?.textDocumentProxy else { return }
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = text.first else { return }
        var out = text
        if let last = proxy.documentContextBeforeInput?.last,
           !last.isWhitespace, !"([{«„“\"'".contains(last), !".,!?;:…)]}»”".contains(first) {
            out = " " + out
        }
        proxy.insertText(out)
    }
}
