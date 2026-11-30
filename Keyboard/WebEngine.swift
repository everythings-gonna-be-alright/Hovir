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

    let webView: WKWebView
    private var pageLoaded = false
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
    func start(langs: String) {
        let langs = Bridge.recognizerLangs(langs, translating: false)  // the keyboard never translates
        guard pageLoaded else { startWhenReady = langs; return }
        state = .loading
        webView.evaluateJavaScript("engine.start(\(Self.js(langs)))")
    }

    #if DEBUG
    func test(langs: String) { webView.evaluateJavaScript("engine.test(\(Self.js(langs)))") }
    #endif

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
            webView.evaluateJavaScript("engine.load()")
            if let langs = startWhenReady { startWhenReady = nil; start(langs: langs) }
        case "ready":
            if state == .loading { state = .ready }
            #if DEBUG
            // drop "webtest" into the App Group to run test.wav through the in-page recognizer once
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup),
               (try? FileManager.default.removeItem(at: dir.appendingPathComponent("webtest"))) != nil {
                test(langs: "en")
            }
            #endif
        case "listening": state = .listening
        case "partial": onPartial?(m["words"] as? [String] ?? [])
        case "commit": onCommit?(m["words"] as? [String] ?? [])
        case "level": onLevel?(Float(m["v"] as? Double ?? 0))
        case "language": if let l = m["lang"] as? String { onLanguage?(l) }
        case "stopped":
            state = .ready
            onStopped?()
        case "micError", "error": state = .failed(m["text"] as? String ?? type)
        default: break
        }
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
        webView.reload()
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
        for dir in [own, app] {
            let url = dir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }
}
