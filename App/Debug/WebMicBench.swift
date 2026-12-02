#if DEBUG
import WebKit

/// DEBUG: how fast WebKit opens the mic, the way the keyboard does (getUserMedia + AudioContext + worklet), under
/// several settings, so the keyboard's start can be tuned without tapping it by hand. HOVIR_WEBMIC_BENCH=1.
/// Results go to the console as "Hovir webmic <variant> …".
final class WebMicBench: NSObject, WKScriptMessageHandler, WKUIDelegate, WKURLSchemeHandler {
    static var running: WebMicBench?
    let webView: WKWebView

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        config.userContentController = controller
        let handler = SchemeProxy()
        config.setURLSchemeHandler(handler, forURLScheme: "hovirbench")
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        webView.alpha = 0.01
        super.init()
        handler.owner = self
        controller.add(self, name: "bench")
        webView.uiDelegate = self
        webView.load(URLRequest(url: URL(string: "hovirbench://x/bench.html")!))
    }

    static func start(in window: UIWindow?) {
        let b = WebMicBench()
        running = b
        window?.addSubview(b.webView)
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        NSLog("Hovir webmic %@", String(describing: message.body))
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let data = Data(Self.page.utf8)
        task.didReceive(URLResponse(url: task.request.url!, mimeType: "text/html", expectedContentLength: data.count, textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private final class SchemeProxy: NSObject, WKURLSchemeHandler {
        weak var owner: WebMicBench?
        func webView(_ w: WKWebView, start t: WKURLSchemeTask) { owner?.webView(w, start: t) }
        func webView(_ w: WKWebView, stop t: WKURLSchemeTask) {}
    }

    private static let page = #"""
    <!doctype html><meta charset="utf-8"><script>
    const say = m => webkit.messageHandlers.bench.postMessage(m);
    const PROC = `class P extends AudioWorkletProcessor{process(i){const c=i[0][0];if(c&&c.length){this.port.postMessage(1)}return true}}registerProcessor("p",P)`;
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    let ctx = null, node = null;
    async function makeCtx(opts) {
      ctx = new AudioContext(opts.ctx || {});
      await ctx.audioWorklet.addModule(URL.createObjectURL(new Blob([PROC], { type: "text/javascript" })));
      node = new AudioWorkletNode(ctx, "p");
    }
    async function cycle(v) {
      const t0 = performance.now();
      if (!ctx || v.fresh) await makeCtx(v);
      const tCtx = performance.now();
      const resumed = v.parallel ? (ctx.state !== "running" ? ctx.resume() : null) : null;
      const stream = await navigator.mediaDevices.getUserMedia({ audio: v.constraints });
      const tMic = performance.now();
      const first = new Promise(r => { node.port.onmessage = () => { node.port.onmessage = null; r(); }; });
      const src = ctx.createMediaStreamSource(stream); src.connect(node);
      if (resumed) await resumed; else if (ctx.state !== "running") await ctx.resume();
      await first;
      const tFirst = performance.now();
      src.disconnect(); stream.getTracks().forEach(t => t.stop());
      if (v.fresh) { await ctx.close(); ctx = null; } else if (!v.keepRunning) await ctx.suspend();
      return { ctx: Math.round(tCtx - t0), mic: Math.round(tMic - tCtx), total: Math.round(tFirst - t0) };
    }
    const off = { echoCancellation: false, noiseSuppression: false, autoGainControl: false };
    const variants = [
      { name: "A-current(suspend,parallel,ch1)", constraints: { ...off, channelCount: 1 }, parallel: true },
      { name: "B-keepRunning", constraints: { ...off, channelCount: 1 }, parallel: true, keepRunning: true },
      { name: "C-freshCtx(old)", constraints: { ...off }, fresh: true },
      { name: "D-48k", constraints: { ...off, channelCount: 1, sampleRate: 48000 }, parallel: true, ctx: { sampleRate: 48000 } },
      { name: "E-interactive", constraints: { ...off, channelCount: 1 }, parallel: true, ctx: { latencyHint: "interactive" } },
      { name: "F-16k-ctx", constraints: { ...off, channelCount: 1, sampleRate: 16000 }, parallel: true, ctx: { sampleRate: 16000 } },
      { name: "G-defaults(audio:true)", constraints: true, parallel: true },
    ];
    (async () => {
      await sleep(1500);
      for (const v of variants) {
        if (ctx) { await ctx.close(); ctx = null; }
        const r = [];
        for (let i = 0; i < 4; i++) { try { r.push(await cycle(v)); } catch (e) { r.push({ err: String(e) }); } await sleep(1200); }
        say(v.name + " " + JSON.stringify(r));
      }
      say("done");
    })();
    </script>
    """#
}
#endif
