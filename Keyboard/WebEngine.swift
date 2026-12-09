import AVFoundation
import UIKit
import WebKit

/// Dictation without the app: an invisible WKWebView whose page captures the mic (getUserMedia) and runs tinyasr
/// as WebAssembly. Both happen in WebKit's own process, which may record (a keyboard process may not) and has its
/// own memory budget, so only words reach the keyboard. Not an Apple-sanctioned path (Raycast, Wispr Flow and
/// others ship it); if it fails, KeyboardModel falls back to the app session.
final class WebEngine: NSObject, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
    enum State: Equatable { case loading, ready, listening, failed(String) }

    private(set) var state: State = .loading { didSet { onState?(state) } }
    var onState: ((State) -> Void)?
    var onPartial: (([String]) -> Void)?
    var onCommit: (([String]) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onStopped: (() -> Void)?
    var onLanguage: ((String) -> Void)?
    /// the last dictation's recording (Keep Recordings), written to the App Group: its file name, taken once
    private var recording: String?
    func takeRecording() -> String? { defer { recording = nil }; return recording }

    let webView: WKWebView
    private var pageLoaded = false
    private let madeAt = CACurrentMediaTime()
    private var startWhenReady: String?

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []  // AudioContext without a page tap
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: BundleSchemeHandler.scheme)
        let controller = WKUserContentController()
        config.userContentController = controller
        // 1x1 and nearly transparent, not hidden: WebKit throttles hidden views' timers and audio
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        webView.alpha = 0.01
        webView.isUserInteractionEnabled = false
        super.init()
        // weak proxy: the controller retains its handlers, the web view retains the controller
        controller.add(WeakHandler(self), name: "hovir")
        webView.uiDelegate = self
        webView.navigationDelegate = self
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }  // Safari > Develop > Simulator/device
        #endif
        webView.load(URLRequest(url: URL(string: "\(BundleSchemeHandler.scheme)://engine/engine.html")!))
    }

    deinit { webView.configuration.userContentController.removeScriptMessageHandler(forName: "hovir") }

    /// langs: the stored choice ("" = Auto)
    /// DEBUG timing: when start was asked for (the press), to log how long until listening and the first sound
    private var askedAt: CFTimeInterval = 0
    private var levelSeen = true

    func start(langs: String) {
        askedAt = CACurrentMediaTime(); levelSeen = false
        let langs = Bridge.recognizerLangs(langs, translating: false)  // the keyboard never translates
        guard pageLoaded else { startWhenReady = langs; return }
        let model = Self.model(for: langs)
        guard model.isInstalled else {
            state = .failed(String(format: "Download %@ in Settings › Dictation first.".localized,
                                   model.languages.map(Bridge.languageName).joined(separator: ", ")))
            return
        }
        state = .loading
        debugLog(String(format: "native: start sent %.0f ms after asked", (CACurrentMediaTime() - askedAt) * 1000))
        let keep = Bridge.recordings == .everywhere && Bridge.keyboardHistory
        webView.evaluateJavaScript("engine.start(\(Self.js(langs)), \(Self.js(model.fileName)), \(keep))")
    }

    /// The speech model for a tinyasr language list ("uk,en", "es"): the one with all of them, else the first's.
    static func model(for langs: String) -> SpeechModel {
        let codes = langs.split(separator: ",").map(String.init)
        return SpeechModel.model(forAll: codes) ?? SpeechModel.model(for: codes.first ?? "en")
    }

    #if DEBUG
    func test(langs: String) { webView.evaluateJavaScript("engine.test(\(Self.js(langs)))") }
    /// "webtest" in the App Group (its text: the languages, "en" if empty): test.wav (16 kHz float WAV, in the App
    /// Group's SpeechModels) through the in-page recognizer once, its words typed as dictation's are. Checked when
    /// the page is ready and each time the keyboard wakes it.
    func testIfAsked() {
        guard pageLoaded, let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) else { return }
        let url = dir.appendingPathComponent("webtest")
        guard let text = try? String(contentsOf: url, encoding: .utf8), (try? FileManager.default.removeItem(at: url)) != nil else { return }
        let langs = text.trimmingCharacters(in: .whitespacesAndNewlines)
        test(langs: langs.isEmpty ? "en" : langs)
    }
    #endif

    /// The keyboard is on screen: have the model and WebKit's audio built (suspended), so a press only opens the mic.
    func wake() {
        // a failure isn't final: each time the keyboard appears it tries its own mic again (before, one failure
        // sent every press to the app for as long as the keyboard lived)
        if case .failed(let why) = state {
            debugLog("retrying after: \(why)")
            state = pageLoaded ? .ready : .loading
        }
        guard pageLoaded else { wakeWhenReady = true; return }
        webView.evaluateJavaScript("engine.wake()")
        #if DEBUG
        testIfAsked()
        #endif
    }

    /// Which mic and output iOS gave the page's recording, for the log. With AirPods and music playing the press takes
    /// 2-3 s: iOS stops the music and moves the AirPods to headset mode (BluetoothHFP, 24 kHz), and WebKit's session
    /// can't be told otherwise from here. Tried on this process's own session, each without effect on WebKit's:
    /// mixWithOthers, AirPods' high-quality recording (iOS 26's .bluetoothHighQualityRecording: the route stayed HFP,
    /// "HQ off", 2.1 s), handing the audio back after the stop.
    private func logRoute(_ what: String) {
        let s = AVAudioSession.sharedInstance()
        func ports(_ p: [AVAudioSessionPortDescription]) -> String {
            p.map { port in
                var t = "\(port.portType.rawValue):\(port.portName)"
                if #available(iOS 26.0, *), let hq = port.bluetoothMicrophoneExtension?.highQualityRecording {
                    t += hq.isEnabled ? " HQ on" : (hq.isSupported ? " HQ off" : " no HQ")
                }
                return t
            }.joined(separator: ",")
        }
        debugLog("\(what): in [\(ports(s.currentRoute.inputs))] out [\(ports(s.currentRoute.outputs))] \(Int(s.sampleRate)) Hz, other audio \(s.isOtherAudioPlaying ? 1 : 0)")
    }

    /// The keyboard went: the page goes, and its WebKit process with it (KeyboardModel.dropWeb).
    func tearDown() {
        onState = nil; onPartial = nil; onCommit = nil; onLevel = nil; onStopped = nil; onLanguage = nil
        startWhenReady = nil
        wakeWhenReady = false
        pageLoaded = false
        webView.navigationDelegate = nil  // no reload when its process ends
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "hovir")
        webView.removeFromSuperview()
    }

    /// The keyboard is gone: let the audio sleep.
    func sleep() {
        wakeWhenReady = false
        guard pageLoaded else { return }
        webView.evaluateJavaScript("engine.sleep()")
    }
    private var wakeWhenReady = false

    /// The finger touched the mic: start opening it now, so a press that follows starts sooner.
    func prewarm() {
        guard pageLoaded else { return }
        webView.evaluateJavaScript("engine.prewarm()")
    }

    func stop() {
        startWhenReady = nil
        webView.evaluateJavaScript("engine.stop()")
    }

    // MARK: page -> native

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let type = m["type"] as? String else { return }
        #if DEBUG
        if type != "level" || Int.random(in: 0..<25) == 0 { NSLog("HovirWeb %@", String(describing: m)) }
        #endif
        switch type {
        case "page":
            pageLoaded = true
            debugLog(String(format: "page loaded %.0f ms after the engine was made", (CACurrentMediaTime() - madeAt) * 1000))
            // a fresh page (first load, or reloaded after WebKit's process ended): usable again
            if case .failed = state { state = .loading }
            // the model of the language dictated last, ready before the first press
            let model = Self.model(for: Bridge.recognizerLangs(Bridge.keyboardDictationLang.isEmpty ? Bridge.langs : Bridge.keyboardDictationLang, translating: false))
            if model.isInstalled { webView.evaluateJavaScript("engine.setModel(\(Self.js(model.fileName)))") }
            webView.evaluateJavaScript("engine.load()")
            // the mic's kind of session ready now (the first press ~70 ms, not ~250): Settings › Keyboard ›
            // Microphone and what's playing decide (KeyboardSession.preparesAtLoad); else at the press (openMic)
            let mic = Bridge.keyboardMic
            let appOpen = Bridge.load().alive
            let playing = AVAudioSession.sharedInstance().isOtherAudioPlaying
            if KeyboardSession.keepsMicOpen(mic: mic, appSessionOpen: appOpen) {
                // Instant: the mic opens with the keyboard (engine.wake) and stays open while it's up
                webView.evaluateJavaScript("engine.keepOpen = true; engine.recordingSession()")
                debugLog("instant: the mic opens with the keyboard")
            } else if KeyboardSession.preparesAtLoad(mic: mic, appSessionOpen: appOpen, otherAudioPlaying: playing) {
                webView.evaluateJavaScript("engine.recordingSession()")
            } else {
                debugLog("recording session waits for the press (mic \(mic.rawValue), app session \(appOpen ? 1 : 0), other audio \(playing ? 1 : 0))")
            }
            if wakeWhenReady { wakeWhenReady = false; wake() }
            if let langs = startWhenReady { startWhenReady = nil; start(langs: langs) }
        case "ready":
            if state != .listening { state = .ready }
            debugLog(String(format: "model ready %.0f ms after the engine was made", (CACurrentMediaTime() - madeAt) * 1000))
            #if DEBUG
            testIfAsked()
            #endif
        case "timing":
            #if DEBUG
            // ms from engine.start to each step and to the first audio frame (Library/kb-timing.log in the App Group)
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) {
                let url = dir.appendingPathComponent("kb-timing.log")
                let line = "\(Date()) \(m.filter { $0.key != "type" }.map { "\($0.key)=\(Int(($0.value as? Double) ?? 0))" }.sorted().joined(separator: " "))\n"
                let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                try? (old + line).write(to: url, atomically: true, encoding: .utf8)
            }
            #endif
        case "listening":
            state = .listening
            logRoute("listening")
            debugLog(String(format: "native: start→listening %.0f ms", (CACurrentMediaTime() - askedAt) * 1000))
        case "partial": onPartial?(m["words"] as? [String] ?? [])
        case "commit": onCommit?(m["words"] as? [String] ?? [])
        case "level":
            if !levelSeen {
                levelSeen = true
                debugLog(String(format: "native: start→first level %.0f ms", (CACurrentMediaTime() - askedAt) * 1000))
            }
            onLevel?(Float(m["v"] as? Double ?? 0))
        case "language": if let l = m["lang"] as? String { onLanguage?(l) }
        case "audio":
            if let b64 = m["pcm"] as? String, let pcm = Data(base64Encoded: b64) {
                recording = Self.writeWAV(pcm, rate: (m["rate"] as? Int) ?? 16000)
            }
        case "stopped":
            state = .ready
            onStopped?()
        case "log":
            debugLog(m["text"] as? String ?? "")
        case "micError", "error":
            state = .failed(m["text"] as? String ?? type)
            debugLog("\(type): \(m["text"] ?? "")")
        default: break
        }
    }

    /// 16-bit mono PCM as a WAV in the App Group (the app turns it into AAC when it files the dictation).
    private static func writeWAV(_ pcm: Data, rate: Int) -> String? {
        let dir = Bridge.keyboardAudioDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "kb-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4)).wav"
        var h = Data()
        func u32(_ v: Int) { var x = UInt32(v).littleEndian; h.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: Int) { var x = UInt16(v).littleEndian; h.append(Data(bytes: &x, count: 2)) }
        h.append(contentsOf: Array("RIFF".utf8)); u32(36 + pcm.count); h.append(contentsOf: Array("WAVE".utf8))
        h.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        h.append(contentsOf: Array("data".utf8)); u32(pcm.count)
        do { try (h + pcm).write(to: dir.appendingPathComponent(name)) } catch { return nil }
        return name
    }

    /// The page's getUserMedia: granted here; iOS still asks the user once for the microphone.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // jetsam (memory) or a crash: reload; the model loads again on the next keyboard appearance
        pageLoaded = false
        state = .failed("WebKit process ended")
        debugLog("WebKit process ended")
        webView.reload()
    }

    /// DEBUG: a line in the App Group's kb-timing.log (the app copies it to its Documents)
    private func debugLog(_ line: String) {
        #if DEBUG
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) else { return }
        let url = dir.appendingPathComponent("kb-timing.log")
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + "\(Date()) \(line)\n").write(to: url, atomically: true, encoding: .utf8)
        #endif
    }

    private static func js(_ s: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [s])
        return String((String(data: data ?? Data(), encoding: .utf8) ?? "[\"\"]").dropFirst().dropLast())
    }
}

private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}

/// hovirkb://engine/<file>: the page and wasm from the keyboard bundle, the models from the app bundle (the appex
/// sits inside it at Hovir.app/PlugIns/), so they aren't shipped twice. A custom scheme counts as a secure context
/// in WKWebView, which getUserMedia needs. Big files go out in 1 MB pieces of a mapped file, so the keyboard's
/// own memory never holds the 38 MB model.
private final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "hovirkb"
    private var stopped = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let file = Self.locate(url.lastPathComponent),
              let data = try? Data(contentsOf: file, options: .alwaysMapped) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime = switch file.pathExtension {
        case "html": "text/html"
        case "wasm": "application/wasm"
        default: "application/octet-stream"
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": mime, "Content-Length": "\(data.count)"])!
        task.didReceive(response)
        let id = ObjectIdentifier(task)
        let step = 1 << 20
        var offset = 0
        while offset < data.count {
            if stopped.contains(id) { stopped.remove(id); return }
            let end = min(offset + step, data.count)
            autoreleasepool { task.didReceive(data.subdata(in: offset..<end)) }
            offset = end
        }
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        stopped.insert(ObjectIdentifier(task))
    }

    private static func locate(_ name: String) -> URL? {
        let own = Bundle.main.bundleURL
        let app = own.deletingLastPathComponent().deletingLastPathComponent()  // .../Hovir.app
        // downloaded speech models (more languages) are in the App Group, where the app put them
        for dir in [own, app, SpeechModel.directory] {
            let url = dir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }
}
