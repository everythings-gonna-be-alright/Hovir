import AudioToolbox
import SwiftUI
import UIKit

/// The keyboard is a thin client: iOS gives keyboard extensions no microphone and ~50-70 MB of memory,
/// so the Hovir app records and transcribes; this only starts/stops it and inserts the text.
final class KeyboardViewController: UIInputViewController {
    private lazy var model = KeyboardModel(controller: self)
    private var height: NSLayoutConstraint!

    override func viewDidLoad() {
        super.viewDidLoad()
        // system input clicks only play for an input view that opts in (UIInputViewAudioFeedback)
        inputView = ClickableInputView(frame: .zero, inputViewStyle: .keyboard)
        inputView?.isMultipleTouchEnabled = true  // every view on the way must allow a second finger
        // size from our own height constraint (iOS otherwise kept ~15 pt of extra keyboard background above us
        // after a keyboard switch, so the suggestion strip looked bigger than on the first appearance)
        (inputView as? UIInputView)?.allowsSelfSizing = true
        view.isMultipleTouchEnabled = true

        let host = UIHostingController(rootView: KeyboardView(model: model))
        // the keyboard lays out in its full box, always: iOS reports different safe-area insets on different
        // appearances (first show vs back via the globe), which moved the keys inside a same-size keyboard
        host.safeAreaRegions = []
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = UIColor(white: 0.5, alpha: 0.002)  // see KeyTouchSurface: never fully transparent
        host.view.isMultipleTouchEnabled = true
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        view.addSubview(model.web.webView)  // must be in the window for WebKit to run audio
        // the full layout's keys: one UIKit multi-touch surface above SwiftUI (see KeyTouchSurface)
        model.touch.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(model.touch)
        // The keyboard's height: right from the start (the first appearance was sized from the voice layout's
        // 150 pt), and at 999 so iOS's own sizing doesn't override it on later appearances (extra height ended
        // up as a taller suggestion strip).
        model.layout = Bridge.keyboardLayout
        height = view.heightAnchor.constraint(equalToConstant: Self.height(for: model.layout))  // see wantedHeight
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            model.touch.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            model.touch.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            model.touch.topAnchor.constraint(equalTo: view.topAnchor),
            model.touch.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        #if DEBUG
        currentDocument = Self.documentID(of: textDocumentProxy)
        let doc = currentDocument?.uuidString.prefix(8) ?? "nil"
        KeyTouchSurface.debug("APPEAR animated \(animated) doc \(doc) lastDoc \(UserDefaults.standard.string(forKey: "lastDoc") ?? "-") hasText \(textDocumentProxy.hasText) window \(view.window != nil)")
        let mode = textDocumentProxy.documentInputMode
        KeyTouchSurface.debug("APPEAR inputMode \(mode?.primaryLanguage ?? "nil") \(mode.map { String(describing: $0) } ?? "nil") self \(textInputMode?.primaryLanguage ?? "nil") active \(UITextInputMode.activeInputModes.count)")
        #endif
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        model.needsGlobe = needsInputModeSwitchKey
        model.hasFullAccess = hasFullAccess
        if hasFullAccess { Bridge.markKeyboardReady() }  // lets the app's onboarding finish by itself
        model.langs = Bridge.langs
        model.layout = Bridge.keyboardLayout
        model.haptics = Bridge.keyboardHaptics
        model.micGrey = Bridge.keyboardMicGrey
        // back in the same text field after a keyboard switch: iOS adds space above us (see switchBackPadding);
        // a switch from another keyboard in a new field is detected in viewDidLayoutSubviews
        currentDocument = Self.documentID(of: textDocumentProxy)  // fresh each appearance
        let sameField = currentDocument != nil && Self.lastDocument == currentDocument
        model.topCompensation = sameField && model.layout == .full && !Self.isLandscape ? Self.switchBackCompensation : 0
        firstInterimHeight = nil
        height.constant = wantedHeight()
        model.touch.isHidden = model.layout != .full  // the voice layout uses ordinary SwiftUI buttons
        model.refresh()
        model.contextTick &+= 1
        #if DEBUG
        KeyTouchSurface.debug("spell checker languages: \(UITextChecker.availableLanguages.joined(separator: ","))")
        #endif
    }

    /// iOS's own edge gestures (home bar, app switching) get the first look at touches near the screen edges
    /// and can hold or swallow them; a keyboard's keys reach those edges.
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    private static func height(for layout: KeyboardLayout) -> CGFloat {
        layout == .full ? KeyboardView.fullHeight : KeyboardView.voiceHeight
    }

    /// The text field our keyboard last left (process-wide: iOS makes a new controller for every appearance).
    private static var lastDocument: UUID?
    /// The field this appearance is in.
    private var currentDocument: UUID?

    /// Landscape: iOS adds no space above a keyboard after a switch there (measured), so no compensation.
    private static var isLandscape: Bool {
        let b = UIScreen.main.bounds
        return b.width > b.height
    }

    /// The proxy's documentIdentifier, or nil. Swift declares it non-optional, but iOS hands back nil at times
    /// (while the keyboard is going away): reading it directly crashed the keyboard there, and after enough
    /// crashes iOS stopped loading it.
    private static func documentID(of proxy: UITextDocumentProxy) -> UUID? {
        let sel = NSSelectorFromString("documentIdentifier")
        guard let obj = proxy as? NSObject, obj.responds(to: sel),
              let value = obj.perform(sel)?.takeUnretainedValue() as? NSUUID else { return nil }
        return value as UUID
    }
    /// Measured on device (iOS 26/27): after a switch away and back within one text field, iOS keeps this much
    /// of the other keyboard's area above ours, outside our window. Known iOS issue, no API to see or remove it.
    private static let switchBackPadding: CGFloat = 17
    /// How much of that we take back by shrinking: all of it, so the keyboard is as tall after a switch back as
    /// when first opened (the strip's mic gets smaller then to fit; see FullKeyboard.stripMic).
    private static let switchBackCompensation: CGFloat = switchBackPadding

    /// Height to ask for: on returning to the same field after a keyboard switch, less by the padding iOS adds,
    /// so the keyboard looks the same as when it was shown first.
    private func wantedHeight() -> CGFloat {
        Self.height(for: model.layout) - model.topCompensation + model.extraHeight
    }

    /// Re-applies the height (emoji search makes the keyboard taller while it's open).
    func applyHeight() { height?.constant = wantedHeight() }

    override func updateViewConstraints() {
        super.updateViewConstraints()
        height?.constant = wantedHeight()  // iOS calls this around every (re)appearance
    }

    /// The first height iOS gives us on the way to ours (it starts at full screen): 216 pt, its default, when
    /// we are the field's first keyboard; the previous keyboard's height (e.g. the system's 226) when we took
    /// over from one. Taking over, iOS keeps the same extra space above us as after a switch back.
    private var firstInterimHeight: CGFloat?
    private static let freshKeyboardHeight: CGFloat = 216
    /// the last height this keyboard settled at (kept across keyboard processes: iOS restarts them)
    private static var lastSettledHeight: CGFloat {
        get { CGFloat(UserDefaults.standard.double(forKey: "lastSettledHeight")) }
        set { if abs(newValue - lastSettledHeight) > 0.5 { UserDefaults.standard.set(Double(newValue), forKey: "lastSettledHeight") } }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // landscape: the keyboard 12% smaller (KeyboardView.scale; FullKeyboard shrinks keys, not the strip)
        let screen = view.window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
        let scale: CGFloat = screen.width > screen.height ? 0.88 : 1
        if scale != KeyboardView.scale {
            if scale < 1 { model.topCompensation = 0 }  // no switch-back space in landscape
            KeyboardView.scale = scale
            model.scale = scale  // re-render with the new metrics
            height?.constant = wantedHeight()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let h = view.bounds.height
        // Only while appearing: once we're at our own height (no interim from another keyboard), the check is
        // done, so our later resizes (emoji page, search) aren't mistaken for one.
        if firstInterimHeight == nil, h > 0, h < 500, abs(h - (height?.constant ?? 0)) <= 0.5 {
            firstInterimHeight = h
        }
        if firstInterimHeight == nil, h > 0, h < 500, abs(h - (height?.constant ?? 0)) > 0.5 {
            firstInterimHeight = h
            // our own last height (e.g. closed on the emoji page) isn't another keyboard: iOS reuses it
            let ours = abs(h - Self.lastSettledHeight) < 0.5
            if h != Self.freshKeyboardHeight, !ours, model.layout == .full, model.topCompensation == 0, !Self.isLandscape {
                model.topCompensation = Self.switchBackCompensation
                height?.constant = wantedHeight()
                KeyTouchSurface.debug("took over from another keyboard (interim \(h)): compensating")
            }
        }
        // remember the height we settle at: iOS starts our next appearance from it
        if h > 0, h < 500, abs(h - (height?.constant ?? 0)) < 0.5 { Self.lastSettledHeight = h }
        #if DEBUG
        KeyTouchSurface.debug("layout: view height \(view.bounds.height), wanted \(height?.constant ?? -1), safe area \(view.safeAreaInsets)")
        var chain: [String] = []
        var v: UIView? = view
        while let x = v {
            chain.append("\(type(of: x)) \(x.frame.integral) inWin \(x.convert(x.bounds, to: nil).integral)")
            v = x.superview
        }
        KeyTouchSurface.debug("frames: " + chain.joined(separator: " | ") + " | window \(view.window?.bounds.integral ?? .zero) screen \(view.window?.screen.bounds.integral ?? .zero)")
        #endif
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        // iOS wraps the keyboard in container views and a hosted window: multi-touch off, and system gesture
        // recognizers that hold a touch's began until they give up. A second finger arrived only after the first
        // lifted (fast two-thumb typing lost keys), and keys near the edges felt dead. Undo both along the chain.
        var container: UIView? = view
        var log: [String] = []
        while let v = container {
            v.isMultipleTouchEnabled = true
            for g in v.gestureRecognizers ?? [] {
                log.append("\(type(of: v)).\(type(of: g))(db:\(g.delaysTouchesBegan ? 1 : 0),de:\(g.delaysTouchesEnded ? 1 : 0),c:\(g.cancelsTouchesInView ? 1 : 0))")
                g.delaysTouchesBegan = false
                g.delaysTouchesEnded = false
            }
            container = v.superview
        }
        KeyTouchSurface.debug("recognizers: " + log.joined(separator: ", "))
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        model.contextTick &+= 1
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        #if DEBUG
        let doc = String(currentDocument?.uuidString.prefix(8) ?? "nil")
        UserDefaults.standard.set(doc, forKey: "lastDoc")
        KeyTouchSurface.debug("DISAPPEAR animated \(animated) doc \(doc)")
        #endif
        model.touch.disconnect()  // the key callbacks hold the keyboard view (and through it the model): let go
        Self.lastDocument = currentDocument  // read on appear: on the way out the proxy can have none
        model.web.stop()  // never leave the mic open behind a hidden keyboard
    }

    /// Extensions can't call UIApplication.open, and keyboards have no extensionContext.open. The usual
    /// workaround (Wispr Flow & co.): walk the responder chain to the UIApplication and call
    /// open(_:options:completionHandler:) through the runtime. Unsupported API; may break in a future iOS.
    func openHostApp(listen: Bool) {
        guard let url = URL(string: "\(Bridge.urlScheme)://start?listen=\(listen ? 1 : 0)") else { return }
        // Same selector on UIScene (reached first on iOS 26+) and UIApplication, but different option types:
        // UIScene wants UISceneOpenExternalURLOptions, UIApplication an NSDictionary. Wrong type = crash.
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r.responds(to: selector), let imp = r.method(for: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, AnyObject?, AnyObject?) -> Void
                let options: AnyObject? = r is UIScene ? UIScene.OpenExternalURLOptions() : NSDictionary()
                unsafeBitCast(imp, to: Open.self)(r, selector, url as NSURL, options, nil)
                return
            }
            responder = r.next
        }
    }
}

private final class ClickableInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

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

    /// What the space bar shows while dictating: the words being recognised now, else the phrase just typed,
    /// for a moment (0.8 s). Empty otherwise: the words don't linger.
    var liveWords: String { partial.isEmpty ? justTyped : partial }

    /// the phrase the keyboard just typed, cleared 0.8 s later
    @Published private(set) var justTyped = ""
    private var clearJustTyped: DispatchWorkItem?

    private func flashTyped(_ text: String) {
        justTyped = text
        clearJustTyped?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.justTyped = "" }
        clearJustTyped = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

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
        let dictationLang = layout == .full ? typing : ""
        if Bridge.keyboardDictationLang != dictationLang { Bridge.keyboardDictationLang = dictationLang }
        // in-keyboard path first; while an app session is busy, let it finish its own utterance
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
        flashTyped(raw.trimmingCharacters(in: .whitespaces))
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


/// Transparent multi-touch surface over the full keyboard, in plain UIKit (SwiftUI's containers deliver only one
/// finger). A key fires as the finger lands, so fast two-thumb typing never loses a key.
///
/// Which key a touch means:
/// 1. Compensation: thumbs land below (and a little beside) what the eye aims at, more so on lower rows
///    (measured 2.5 pt on the top row to 8 pt on the bottom). Each row learns its own offset from this user's
///    letter taps, slowly; a letter deleted right after is not learned from. Saved between sessions.
/// 2. Near a key's edge, the keys around the touch compete: how close the touch is to each key's center
///    (a Gaussian over the key size) times how plausible that letter is after the word so far (`prior`, from
///    the system spell checker). A touch in the middle of a key is always that key.
final class KeyTouchSurface: UIView {
    /// key -> frame in window coordinates (SwiftUI's .global inside the keyboard)
    var frames: [AnyHashable: CGRect] = [:]
    /// suggestion-strip slots: hit only exactly (no compensation, no nearest-key)
    var stripFrames: [AnyHashable: CGRect] = [:]
    var down: (AnyHashable) -> Void = { _ in }
    var up: (AnyHashable) -> Void = { _ in }
    /// a finger on a key moved: how far from where it landed (space-bar trackpad, swipes on space and delete)
    var moved: (AnyHashable, CGSize) -> Void = { _, _ in }
    private var starts: [ObjectIdentifier: CGPoint] = [:]
    /// How plausible a key is right now (letters: does the word so far + it still lead to a word). 1 = no opinion.
    var prior: (AnyHashable) -> Double = { _ in 1 }
    /// true for keys that type a letter (only those learn compensation and compete on language)
    var isLetter: (AnyHashable) -> Bool = { _ in false }
    private var active: [ObjectIdentifier: AnyHashable] = [:]

    private var rowBias: [Int: CGPoint]
    private var touchesSinceSave = 0
    /// the last learning step, undone if the next key is delete
    private var lastLearned: (row: Int, before: CGPoint, at: Date)?
    private static let biasKey = "touchRowBias"
    private static let maxBias = CGPoint(x: 6, y: 12)
    private static let defaultBias = CGPoint(x: 0, y: 4)

    override init(frame: CGRect) {
        let saved = UserDefaults.standard.dictionary(forKey: Self.biasKey) as? [String: [Double]] ?? [:]
        rowBias = Dictionary(uniqueKeysWithValues: saved.compactMap { k, v in
            Int(k).flatMap { v.count == 2 ? ($0, CGPoint(x: v[0], y: v[1])) : nil }
        })
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = false
        // Not .clear: iOS decides which process gets a touch from what is drawn there, before any of our code
        // runs. Over fully transparent pixels (gaps, keys mid-redraw) a fast tap could go to the app behind
        // the keyboard and never arrive. A practically invisible fill makes every point of the keyboard ours.
        backgroundColor = UIColor(white: 0.5, alpha: 0.002)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: rows

    /// Row index (0 = top) of a y position: rows are the distinct key tops.
    private func row(at y: CGFloat) -> Int {
        let tops = Array(Set(frames.values.map { ($0.minY).rounded() })).sorted()
        guard !tops.isEmpty else { return 0 }
        var best = 0
        for (i, top) in tops.enumerated() where y >= top - 6 { best = i }
        return best
    }

    private func rowOf(_ f: CGRect) -> Int { row(at: f.midY) }

    private func bias(_ row: Int) -> CGPoint { rowBias[row] ?? Self.defaultBias }

    // MARK: choosing a key

    private func key(at raw: CGPoint) -> AnyHashable? {
        if let hit = stripFrames.first(where: { $0.value.contains(raw) }) { return hit.key }
        guard !frames.isEmpty else { return nil }
        // the band above the top row is only room for callouts: taps there (beyond a small margin) are ignored
        if let top = frames.values.map(\.minY).min(), raw.y < top - 12 { return nil }
        let b = bias(row(at: raw.y))
        let p = CGPoint(x: raw.x - b.x, y: raw.y - b.y)  // where the user aimed

        // the key under the point (or nearest), as before
        let direct = frames.first(where: { $0.value.contains(p) })?.key
            ?? frames.min { distance(p, $0.value) < distance(p, $1.value) }?.key
        guard let direct, let df = frames[direct], isLetter(direct) else { return direct }

        // in the middle 50% of a letter key: no contest
        let nx = abs(p.x - df.midX) / (df.width / 2), ny = abs(p.y - df.midY) / (df.height / 2)
        if nx < 0.5 && ny < 0.5 { return direct }

        // near an edge: letters around the touch compete, closeness x plausibility
        var best = direct, bestScore = -1.0
        for (k, f) in frames where isLetter(k) {
            let dx = (p.x - f.midX) / (f.width * 0.5), dy = (p.y - f.midY) / (f.height * 0.55)
            let d2 = Double(dx * dx + dy * dy)
            guard d2 < 4 else { continue }  // only keys around the touch
            let score = exp(-d2) * prior(k)
            if score > bestScore { bestScore = score; best = k }
        }
        return best
    }

    private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }

    // MARK: learning

    /// Moves the row's bias a little toward this touch's offset from the chosen letter's center. Slow, so a
    /// stray tap barely counts.
    private func learn(_ raw: CGPoint, _ k: AnyHashable) {
        guard isLetter(k), let f = frames[k] else { return }
        let r = rowOf(f)
        let before = bias(r)
        let dx = raw.x - f.midX, dy = raw.y - f.midY
        // ignore wild taps (more than a key away)
        guard abs(dx) < f.width, abs(dy) < f.height else { return }
        rowBias[r] = CGPoint(x: min(Self.maxBias.x, max(-Self.maxBias.x, before.x * 0.95 + dx * 0.05)),
                             y: min(Self.maxBias.y, max(-Self.maxBias.y, before.y * 0.95 + dy * 0.05)))
        lastLearned = (r, before, Date())
        touchesSinceSave += 1
        if touchesSinceSave >= 20 { save() }
    }

    /// Delete right after a letter: it was probably the wrong key, so forget what it taught.
    private func unlearnIfCorrection() {
        guard let l = lastLearned, Date().timeIntervalSince(l.at) < 2 else { return }
        rowBias[l.row] = l.before
        lastLearned = nil
    }

    private func save() {
        touchesSinceSave = 0
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: rowBias.map { (String($0.key), [Double($0.value.x), Double($0.value.y)]) }),
                                  forKey: Self.biasKey)
    }

    #if DEBUG
    private var hitchLink: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    /// DEBUG: logs main-thread stalls (frames more than ~2 refreshes apart)
    @objc private func frameTick(_ link: CADisplayLink) {
        if lastFrame > 0 {
            let gap = (link.timestamp - lastFrame) * 1000
            if gap > 34 { Self.debug("HITCH \(Int(gap)) ms") }
        }
        lastFrame = link.timestamp
    }
    #endif

    // MARK: the views around the keyboard

    /// iOS wraps the keyboard in container views and a hosted window with multi-touch off and system gesture
    /// recognizers that hold a touch's began until they give up: a second finger then never arrives, or arrives
    /// only after the first lifts. iOS re-creates/re-attaches those views (new app, keyboard shown again), so
    /// this runs whenever the surface joins a window and before every touch. Returns what it had to change.
    @discardableResult
    func unlockContainers() -> Int {
        var changed = 0
        var v: UIView? = self
        while let x = v {
            if !x.isMultipleTouchEnabled { x.isMultipleTouchEnabled = true; changed += 1 }
            if x.isExclusiveTouch { x.isExclusiveTouch = false; changed += 1 }
            for g in x.gestureRecognizers ?? [] where g.delaysTouchesBegan || g.delaysTouchesEnded {
                g.delaysTouchesBegan = false
                g.delaysTouchesEnded = false
                changed += 1
            }
            v = x.superview
        }
        return changed
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else { return }
        Self.debug("joined window, unlocked \(unlockContainers())")
        #if DEBUG
        if hitchLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(frameTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)  // ProMotion idles low
            link.add(to: .main, forMode: .common)
            hitchLink = link
        }
        #endif
        #if DEBUG
        if !(window.gestureRecognizers ?? []).contains(where: { $0 is TouchSpy }) { window.addGestureRecognizer(TouchSpy()) }
        #endif
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        unlockContainers()
    }

    // MARK: touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let fixed = unlockContainers()
        if fixed > 0 { Self.debug("iOS had reset \(fixed) container settings; unlocked again") }
        Self.debug("began \(touches.count) (event \(event?.allTouches?.count ?? -1)) active \(active.count)")
        for t in touches {
            let raw = t.location(in: nil)
            guard let k = key(at: raw) else { Self.debug("  no key at \(Int(raw.x)),\(Int(raw.y))"); continue }
            let b = bias(row(at: raw.y))
            Self.debug("  \(k.base) at \(Int(raw.x)),\(Int(raw.y)) bias \(Int(b.x)),\(Int(b.y))")
            if isLetter(k) { learn(raw, k) } else if "\(k.base)" == "delete" { unlearnIfCorrection() }
            active[ObjectIdentifier(t)] = k
            starts[ObjectIdentifier(t)] = raw
            let t0 = CACurrentMediaTime()
            down(k)
            let ms = (CACurrentMediaTime() - t0) * 1000
            if ms > 8 { Self.debug("  SLOW handler \(Int(ms)) ms") }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        // a second finger iOS doesn't deliver can show up as the event holding more touches than we track
        if let all = event?.allTouches, all.count > active.count { Self.debug("moved: event has \(all.count), tracking \(active.count)") }
        for t in touches {
            let id = ObjectIdentifier(t)
            guard let k = active[id], let s = starts[id] else { continue }
            let p = t.location(in: nil)
            moved(k, CGSize(width: p.x - s.x, height: p.y - s.y))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        Self.debug("ended \(touches.count)")
        finish(touches)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        Self.debug("CANCELLED \(touches.count)")
        finish(touches)
    }

    private func finish(_ touches: Set<UITouch>) {
        for t in touches {
            starts.removeValue(forKey: ObjectIdentifier(t))
            if let k = active.removeValue(forKey: ObjectIdentifier(t)) { up(k) }
        }
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil {
            save()
            #if DEBUG
            hitchLink?.invalidate()  // a display link keeps its target alive
            hitchLink = nil
            #endif
        }
        super.willMove(toWindow: newWindow)
    }

    /// Drops the callbacks (they capture the keyboard view and its model: a cycle through this surface).
    func disconnect() {
        down = { _ in }
        up = { _ in }
        prior = { _ in 1 }
        isLetter = { _ in false }
        active.removeAll()
    }

    /// DEBUG: touch log in the App Group (keyboard-touch.log), read from the Mac through the app
    #if DEBUG
    private static let logQueue = DispatchQueue(label: "hovir.kb.log", qos: .utility)
    #endif

    /// Written on a background queue: logging must not slow the keys it measures.
    static func debug(_ s: String) {
        #if DEBUG
        let line = Data("\(Date().timeIntervalSince1970) \(s)\n".utf8)
        logQueue.async {
            guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) else { return }
            let url = dir.appendingPathComponent("keyboard-touch.log")
            if let h = try? FileHandle(forWritingTo: url) {
                // capped: past 1 MB the older half goes
                if h.seekToEndOfFile() > 1_000_000, let all = try? Data(contentsOf: url) {
                    try? h.close()
                    try? (all.suffix(500_000) + line).write(to: url)
                } else {
                    h.write(line); try? h.close()
                }
            }
            else { try? line.write(to: url) }
        }
        #endif
    }
}

#if DEBUG
/// DEBUG: sees every touch the keyboard's window receives (before any view), never interferes. If it logs a
/// touch the surface didn't get, the loss is inside the process; if neither sees it, iOS never delivered it.
final class TouchSpy: UIGestureRecognizer {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }
    convenience init() { self.init(target: nil, action: nil) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches {
            let p = t.location(in: nil)
            KeyTouchSurface.debug("SPY began at \(Int(p.x)),\(Int(p.y)) view \(t.view.map { "\(type(of: $0))" } ?? "nil") all \(event.allTouches?.count ?? 0)")
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if event.allTouches?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) ?? true { state = .failed }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
#endif
