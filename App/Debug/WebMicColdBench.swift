#if DEBUG
import WebKit

/// DEBUG: the keyboard's first press after it appears, as it really happens: each round a new WKWebView (the keyboard
/// makes a new page every appearance), its audio context and worklet made at load and suspended (engine.wake), then
/// 1.5 s later a press (getUserMedia + resume, in parallel) and, 1 s after that one stops, a second press in the same
/// page. Variants change one thing each. HOVIR_WEBMIC_BENCH=cold. With AirPods: a first page opens the mic once to
/// learn the iPhone's own mic's device id; "M" then asks for that mic by id, "I" for the default one (the AirPods').
/// iPhone 16 Pro, first press: A ("auto" at the press) 300-435 ms, I (play-and-record at the press) ~250, K (set
/// after the context, at load) ~180, B (set before it, at load) 66-79 but music in other apps stops as the keyboard
/// appears. With AirPods and music: I 790-920 ms (every fresh mic, not only the first: their switch to headset mode),
/// M 3.1-5.1 s (the whole route moved): no better mic to ask for. Results: "Hovir webmic-cold …" in the console and
/// Documents/webmic-cold.log (xcrun devicectl device copy from …).
final class WebMicColdBench: NSObject, WKScriptMessageHandler, WKUIDelegate {
    static var running: WebMicColdBench?
    private weak var window: UIWindow?
    private var webView: WKWebView?
    private var queue: [String] = []
    private var asked: CFTimeInterval = 0
    private var log = ""
    private var builtIn = ""

    static let variants = ["I-at-press", "M-builtin-mic"]
    static let rounds = 4

    static func start(in window: UIWindow?) {
        let b = WebMicColdBench()
        b.window = window
        b.queue = ["S-setup"] + (0..<rounds).flatMap { _ in variants }
        running = b
        b.next()
    }

    private func next() {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "bench")
        webView?.removeFromSuperview()
        webView = nil
        guard !queue.isEmpty else { say("done"); return }
        let variant = queue.removeFirst()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [self] in
            let config = WKWebViewConfiguration()
            config.allowsInlineMediaPlayback = true
            config.mediaTypesRequiringUserActionForPlayback = []
            config.userContentController.add(self, name: "bench")
            let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
            w.alpha = 0.01
            w.uiDelegate = self
            window?.addSubview(w)
            webView = w
            w.loadHTMLString(Self.page.replacingOccurrences(of: "VARIANT", with: variant).replacingOccurrences(of: "DEVICEID", with: builtIn), baseURL: URL(string: "https://localhost/"))
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? String else { return }
        if m == "asking" { asked = CACurrentMediaTime(); return }
        if m.hasPrefix("builtin ") { builtIn = String(m.dropFirst(8)); return }
        say(m)
        if m.hasPrefix("result") || m.hasPrefix("error") { next() }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        say(String(format: "  permission asked %.0f ms after getUserMedia was called", (CACurrentMediaTime() - asked) * 1000))
        decisionHandler(.grant)
    }

    private func say(_ s: String) {
        NSLog("Hovir webmic-cold %@", s)
        log += s + "\n"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("webmic-cold.log")
        try? log.write(to: url, atomically: true, encoding: .utf8)
    }

    private static let page = #"""
    <!doctype html><meta charset="utf-8"><script>
    const V = "VARIANT", BUILTIN = "DEVICEID", say = m => webkit.messageHandlers.bench.postMessage(m);
    const PROC = `class P extends AudioWorkletProcessor{process(i){const c=i[0][0];if(c&&c.length){this.port.postMessage(1)}return true}}registerProcessor("p",P)`;
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    const off = { echoCancellation: false, noiseSuppression: false, autoGainControl: false, channelCount: 1 };
    let ctx = null, node = null;
    async function makeCtx() {
      ctx = new AudioContext();
      await ctx.audioWorklet.addModule(URL.createObjectURL(new Blob([PROC], { type: "text/javascript" })));
      node = new AudioWorkletNode(ctx, "p");
    }
    async function press() {
      const t0 = performance.now();
      const atWake = /^[BEGK]/.test(V);
      if (navigator.audioSession && !atWake) navigator.audioSession.type = /^[IM]/.test(V) ? "play-and-record" : "auto";
      if (!ctx) await makeCtx();
      const resumed = ctx.state !== "running" ? ctx.resume() : null;
      say("asking");
      const tAsk = performance.now();
      const audio = V === "D-default-constraints" ? true : V.startsWith("M") ? { ...off, deviceId: { exact: BUILTIN } } : off;
      const stream = await navigator.mediaDevices.getUserMedia({ audio });
      const tMic = performance.now();
      const first = new Promise(r => { node.port.onmessage = () => { node.port.onmessage = null; r(); }; });
      const src = ctx.createMediaStreamSource(stream); src.connect(node);
      if (resumed) await resumed;
      await first;
      const tFirst = performance.now();
      const label = stream.getAudioTracks()[0].label, rate = ctx.sampleRate;
      src.disconnect(); stream.getTracks().forEach(t => t.stop());
      await ctx.suspend();
      if (V.startsWith("G")) { navigator.audioSession.type = "auto"; navigator.audioSession.type = "play-and-record"; }
      return { ctx: Math.round(tAsk - t0), gUM: Math.round(tMic - tAsk), firstAudio: Math.round(tFirst - t0), mic: label, rate };
    }
    (async () => {
      try {
        if (V.startsWith("S")) {
          const s = await navigator.mediaDevices.getUserMedia({ audio: off });
          const label = s.getAudioTracks()[0].label;
          const ins = (await navigator.mediaDevices.enumerateDevices()).filter(d => d.kind === "audioinput");
          s.getTracks().forEach(t => t.stop());
          say("  default mic: " + label + "; inputs: " + ins.map(d => d.label + " [" + d.deviceId.slice(0, 8) + "]").join(", "));
          const own = ins.find(d => /iphone|built-in|вбудован/i.test(d.label)) || ins.find(d => !/airpods|beats|bluetooth|headset|buds/i.test(d.label));
          if (!own) { say("error no built-in mic listed"); return; }
          say("builtin " + own.deviceId);
          say("result setup: built-in mic " + own.label);
          return;
        }
        const tLoad = performance.now();
        const st = () => navigator.audioSession ? navigator.audioSession.type + "/" + navigator.audioSession.state : "-";
        const states = [];
        if (/^[BEG]/.test(V) && navigator.audioSession) navigator.audioSession.type = "play-and-record";
        if (!V.startsWith("C") && !V.startsWith("E")) { await makeCtx(); states.push("made " + st()); await ctx.suspend(); }
        states.push("suspended " + st());
        if (V.startsWith("K")) { navigator.audioSession.type = "play-and-record"; states.push("set " + st()); }
        for (const ms of [200, 600, 700]) { await sleep(ms); states.push(st()); }
        say(`  ${V} wake: ${states.join(", ")}`);
        const first = await press();
        await sleep(1000);
        const afterFirst = st();
        const second = await press();
        await sleep(1000);
        say(`  ${V} after first stop ${afterFirst}, 1 s after second ${st()}`);
        say(`result ${V} first ${JSON.stringify(first)} second ${JSON.stringify(second)} session ${navigator.audioSession ? navigator.audioSession.type : "-"}`);
      } catch (e) { say(`error ${V} ${e}`); }
    })();
    </script>
    """#
}
#endif
