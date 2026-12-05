import WebKit

/// tinylid (tinyasr's spoken language ID: 60 languages, a 4 MB model) in a hidden web view: iOS runs WebAssembly
/// only inside WebKit. Given a phrase's audio (16 kHz mono), the probability of each language. Used for Automatic
/// (LanguageWatch) and for translation pairs whose two languages are in different speech models
/// (LanguageDetection). Files come from the app bundle through its own URL scheme: nothing is loaded from the network.
///
/// Every request comes back, nil when there's no answer: the web view's process may be killed (memory), its page
/// may fail to load or stop answering. Then the waiting requests get nil and the next one builds a new web view;
/// after a few failures in a row it rests a while, and requests get nil at once.
@MainActor
final class LanguageID: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = LanguageID()

    /// failures in a row (killed, not loaded, no answer in time) before it rests
    static let maxFailures = 3

    private let page: String
    /// a request's time, loading included (the model loads in ~0.2 s; an answer takes a few ms)
    private let timeout: Duration
    /// seconds of rest after maxFailures
    private let rest: TimeInterval

    private var webView: WKWebView?
    private var languages: [String] = []
    private var ready = false
    /// requests made before the page was ready, sent once it is
    private var queued: [(id: Int, b64: String)] = []
    private var pending: [Int: CheckedContinuation<[String: Float]?, Never>] = [:]
    private var seq = 0
    private var failures = 0
    private var restUntil = Date.distantPast
    /// web views built so far (tests)
    private(set) var builds = 0
    #if DEBUG
    /// the web view's process (tests kill it)
    var processID: pid_t? { (webView?.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value }
    #endif

    init(page: String = LanguageID.page, timeout: Duration = .seconds(3), rest: TimeInterval = 60) {
        self.page = page
        self.timeout = timeout
        self.rest = rest
    }

    /// Builds the web view and loads the model (~0.2 s); predict does it too, this just does it ahead.
    func prepare() {
        guard webView == nil, Date() >= restUntil else { return }
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleFiles(), forURLScheme: BundleFiles.scheme)
        config.userContentController.add(WeakHandler(self), name: "lid")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        webView = view
        builds += 1
        view.loadHTMLString(page, baseURL: URL(string: "\(BundleFiles.scheme)://lid/"))
    }

    /// Each language's probability for this audio (the last 10 s at most), or nil if tinylid isn't working.
    func predict(_ pcm: [Float]) async -> [String: Float]? {
        guard Date() >= restUntil else { return nil }
        prepare()
        let clip = pcm.suffix(16_000 * 10)
        let b64 = clip.withUnsafeBufferPointer { Data(buffer: $0) }.base64EncodedString()
        seq += 1
        let id = seq, timeout = timeout
        return await withCheckedContinuation { cont in
            pending[id] = cont
            if ready { send(id, b64) } else { queued.append((id, b64)) }
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard let self, self.pending[id] != nil else { return }
                NSLog("Hovir tinylid: no answer in time")
                self.failed()
            }
        }
    }

    /// Memory is short (MemoryRelief): the web view goes unless a request is waiting; the next request builds it
    /// again. Returns whether it went.
    @discardableResult
    func release() -> Bool {
        guard webView != nil, pending.isEmpty else { return false }
        webView?.navigationDelegate = nil
        webView = nil
        ready = false
        languages = []
        queued = []
        return true
    }

    /// The web view's process ended (WebKit tells the navigation delegate; tests call it directly).
    func contentProcessEnded() {
        NSLog("Hovir tinylid: web view's process ended")
        failed()
    }

    private func send(_ id: Int, _ b64: String) {
        webView?.evaluateJavaScript("lid.predict(\(id), '\(b64)')")
    }

    private func finish(_ id: Int, _ probs: [String: Float]?) {
        pending.removeValue(forKey: id)?.resume(returning: probs)
    }

    /// The web view is gone or broken: waiting requests get nil, the next request builds a new one (or, after
    /// maxFailures in a row, none for a while).
    private func failed() {
        webView?.navigationDelegate = nil
        webView = nil
        ready = false
        languages = []
        queued = []
        let waiting = pending
        pending = [:]
        waiting.values.forEach { $0.resume(returning: nil) }
        failures += 1
        if failures >= Self.maxFailures {
            failures = 0
            restUntil = Date().addingTimeInterval(rest)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        contentProcessEnded()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        NSLog("Hovir tinylid: page failed: %@", error.localizedDescription)
        failed()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFail: navigation, withError: error)
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === webView, let m = message.body as? [String: Any], let type = m["type"] as? String else { return }
        switch type {
        case "ready":
            languages = m["langs"] as? [String] ?? []
            guard !languages.isEmpty else { failed(); return }
            ready = true
            let waiting = queued
            queued = []
            waiting.forEach { send($0.id, $0.b64) }
        case "probs":
            guard let id = m["id"] as? Int else { return }
            let values = (m["probs"] as? [NSNumber])?.map(\.floatValue)
            if values != nil { failures = 0 }
            finish(id, values.map { v in Dictionary(uniqueKeysWithValues: zip(languages, v)) })
        case "error":
            NSLog("Hovir tinylid: %@", String(describing: m["text"]))
            failed()
        default:
            break
        }
    }

    /// the page: tinylid.wasm and tinylid.bin loaded, then lid.predict(id, base64 PCM) posts each answer
    static let page = """
    <!doctype html><meta charset="utf-8"><script>
    const post = m => webkit.messageHandlers.lid.postMessage(m);
    let ex, h, n;
    const lid = {
      predict(id, b64) {
        try {
          const bytes = Uint8Array.from(atob(b64), c => c.charCodeAt(0));
          const x = new Float32Array(bytes.buffer);
          const a = ex.tinylid_alloc(x.length * 4), o = ex.tinylid_alloc(n * 4);
          new Float32Array(ex.memory.buffer, a, x.length).set(x);
          const rc = ex.tinylid_predict(h, a, x.length, 16000, 0, o);
          const probs = Array.from(new Float32Array(ex.memory.buffer, o, n));
          ex.tinylid_dealloc(a, x.length * 4); ex.tinylid_dealloc(o, n * 4);
          post({ type: "probs", id, probs: rc === 0 ? probs : null });
        } catch (e) { post({ type: "probs", id, probs: null }); }
      }
    };
    (async () => {
      try {
        const get = f => fetch(f).then(r => { if (!r.ok) throw new Error(f + ": " + r.status); return r.arrayBuffer(); });
        const [wasm, model] = await Promise.all([get("tinylid.wasm"), get("tinylid.bin")]);
        ex = new WebAssembly.Instance(new WebAssembly.Module(wasm), {}).exports;
        const b = new Uint8Array(model), p = ex.tinylid_alloc(b.length);
        new Uint8Array(ex.memory.buffer, p, b.length).set(b);
        h = ex.tinylid_load(p, b.length); ex.tinylid_dealloc(p, b.length);
        n = ex.tinylid_num_languages(h);
        const langs = [];
        for (let i = 0; i < n; i++) {
          const s = new Uint8Array(ex.memory.buffer, ex.tinylid_language(h, i), 16);
          langs.push(new TextDecoder().decode(s.subarray(0, s.indexOf(0))));
        }
        post({ type: "ready", langs });
      } catch (e) { post({ type: "error", text: String(e && e.message || e) }); }
    })();
    </script>
    """
}

/// Serves tinylid.wasm and tinylid.bin from the app bundle to the language ID page.
private final class BundleFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "hovirlid"

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url,
              let file = Bundle.main.url(forResource: url.deletingPathExtension().lastPathComponent,
                                         withExtension: url.pathExtension),
              let data = try? Data(contentsOf: file, options: .alwaysMapped) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime = url.pathExtension == "wasm" ? "application/wasm" : "application/octet-stream"
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                        headerFields: ["Content-Type": mime, "Content-Length": "\(data.count)"])!)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// The web view keeps its message handlers; this keeps it from keeping the engine.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}
