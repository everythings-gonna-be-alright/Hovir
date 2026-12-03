import WebKit

/// tinylid (tinyasr's spoken language ID: 60 languages, a 4 MB model) in a hidden web view: iOS runs WebAssembly
/// only inside WebKit. Given a phrase's audio (16 kHz mono), the probability of each language. Used for
/// translation pairs whose two languages are in different speech models (LanguageDetection). Files come from the
/// app bundle through its own URL scheme: nothing is loaded from the network.
@MainActor
final class LanguageID: NSObject, WKScriptMessageHandler {
    static let shared = LanguageID()

    private var webView: WKWebView?
    private var languages: [String] = []
    private var ready = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var pending: [Int: CheckedContinuation<[String: Float]?, Never>] = [:]
    private var seq = 0

    /// Builds the web view and loads the model (~0.2 s); predict does it too, this just does it ahead.
    func prepare() {
        guard webView == nil else { return }
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleFiles(), forURLScheme: BundleFiles.scheme)
        config.userContentController.add(WeakHandler(self), name: "lid")
        let view = WKWebView(frame: .zero, configuration: config)
        webView = view
        view.loadHTMLString(Self.page, baseURL: URL(string: "\(BundleFiles.scheme)://lid/"))
    }

    /// Each language's probability for this audio (the last 10 s at most), or nil if tinylid isn't working.
    func predict(_ pcm: [Float]) async -> [String: Float]? {
        prepare()
        if !ready { await withCheckedContinuation { waiting.append($0) } }
        guard ready, let webView else { return nil }
        let clip = pcm.suffix(16_000 * 10)
        let b64 = clip.withUnsafeBufferPointer { Data(buffer: $0) }.base64EncodedString()
        seq += 1
        let id = seq
        return await withCheckedContinuation { cont in
            pending[id] = cont
            webView.evaluateJavaScript("lid.predict(\(id), '\(b64)')")
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let type = m["type"] as? String else { return }
        switch type {
        case "ready":
            languages = m["langs"] as? [String] ?? []
            ready = !languages.isEmpty
            waiting.forEach { $0.resume() }; waiting = []
        case "probs":
            guard let id = m["id"] as? Int, let cont = pending.removeValue(forKey: id) else { return }
            let values = (m["probs"] as? [NSNumber])?.map(\.floatValue)
            cont.resume(returning: values.map { v in
                Dictionary(uniqueKeysWithValues: zip(languages, v))
            })
        case "error":
            NSLog("Hovir tinylid: %@", String(describing: m["text"]))
            waiting.forEach { $0.resume() }; waiting = []
        default:
            break
        }
    }

    private static let page = """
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
