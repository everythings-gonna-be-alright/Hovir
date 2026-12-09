import Foundation
import Testing
@testable import Hovir

/// Every request the app makes names its purpose, and the purpose says where it may go.
struct NetworkPolicyTests {
    private func allowed(_ link: String, _ purpose: NetworkPolicy.Purpose) -> Bool {
        NetworkPolicy.allows(URL(string: link)!, for: purpose)
    }

    /// Voices and the stress dictionary: Hugging Face, its download servers, GitHub's raw files. HTTPS only.
    @Test func modelDownloadsGoOnlyToTheirHosts() {
        #expect(allowed("https://huggingface.co/patriotyk/HolosTTS/resolve/abc/onnx/encoder.onnx", .modelDownload))
        #expect(allowed("https://us.aws.cdn.hf.co/xet-bridge-us/abc", .modelDownload))
        #expect(allowed("https://cas-bridge.xethub.hf.co/abc", .modelDownload))
        #expect(allowed("https://raw.githubusercontent.com/patriotyk/ukrainian-word-stress/abc/stress.trie", .modelDownload))

        #expect(!allowed("http://huggingface.co/x", .modelDownload))
        #expect(!allowed("https://example.com/model.onnx", .modelDownload))
        #expect(!allowed("https://huggingface.co.evil.com/x", .modelDownload))
        #expect(!allowed("https://evilhuggingface.co/x", .modelDownload))
        #expect(!allowed("https://fakehf.co/x", .modelDownload))
        #expect(!allowed("https://github.com/patriotyk/x", .modelDownload))
    }

    /// The page the user shared: any web address (it's theirs to choose), and only web addresses.
    @Test func sharedPagesAreAnyWebAddress() {
        #expect(allowed("https://www.pravda.com.ua/news/1", .sharedPage))
        #expect(allowed("http://example.com/a", .sharedPage))
        #expect(!allowed("file:///etc/passwd", .sharedPage))
        #expect(!allowed("ftp://example.com/a", .sharedPage))
        #expect(!allowed("https:///nohost", .sharedPage))
    }

    /// Refused before anything is sent.
    @Test func checkThrowsForRefused() {
        #expect(throws: NetworkPolicy.Refused.self) {
            try NetworkPolicy.check(URL(string: "https://example.com/x")!, for: .modelDownload)
        }
        #expect(throws: Never.self) {
            try NetworkPolicy.check(URL(string: "https://huggingface.co/x")!, for: .modelDownload)
        }
    }

    /// A voice download redirected elsewhere is stopped; a shared page may follow its redirects (a short
    /// link to its article), but not off the web or endlessly.
    @Test func redirects() {
        let hf = URL(string: "https://huggingface.co/x")!
        #expect(NetworkPolicy.followsRedirect(to: URL(string: "https://us.aws.cdn.hf.co/y")!, for: .modelDownload, hops: 1))
        #expect(!NetworkPolicy.followsRedirect(to: URL(string: "https://tracker.example/y")!, for: .modelDownload, hops: 1))
        #expect(NetworkPolicy.followsRedirect(to: URL(string: "https://news.example/article")!, for: .sharedPage, hops: 1))
        #expect(!NetworkPolicy.followsRedirect(to: URL(string: "file:///x")!, for: .sharedPage, hops: 1))
        #expect(!NetworkPolicy.followsRedirect(to: hf, for: .sharedPage, hops: NetworkPolicy.maxRedirects + 1))
    }

    /// Nothing reaches the network around the policy: the calls that can are found in the source, and each is
    /// allowed in one file only. A new one fails here until it's given a purpose in NetworkPolicy.
    @Test func noNetworkCallsOutsideThePolicy() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        // call → the files that may make it (all through NetworkPolicy's sessions, or web views that load
        // nothing from the internet)
        let allowed: [String: Set<String>] = [
            "URLSession(": ["App/Network/NetworkPolicy.swift"],
            "URLSession.shared": [],
            ".downloadTask(": ["App/Voice/NaturalVoice.swift"],
            ".dataTask(": [],
            ".uploadTask(": [],
            ".webSocketTask(": [],
            ".bytes(from": ["App/Listen/PageFetcher.swift"],
            ".data(from": [],
            ".download(from": [],
            ".data(for": [],
            "NWConnection": [],
            "NWListener": [],
            "CFStreamCreate": [],
            "getaddrinfo": [],
            "contentsOf: URL(string: \"http": [],
            // the article reader (blocks every load), the keyboard's engine (its own bundle scheme), Debug benches
            // (an inline page each)
            "WKWebView(": ["App/Listen/ArticleExtractor.swift", "Keyboard/WebEngine.swift", "App/Debug/WebMicBench.swift",
                          "App/Debug/WebMicColdBench.swift", "App/Dictation/LanguageID.swift"],
        ]
        var found: [String] = []
        for dir in ["App", "Shared", "Keyboard", "Share", "Widgets", "Intents", "LiveActivity"] {
            let files = FileManager.default.enumerator(at: root.appendingPathComponent(dir), includingPropertiesForKeys: nil)
            while let url = files?.nextObject() as? URL {
                guard ["swift", "m", "mm", "c", "h"].contains(url.pathExtension) else { continue }
                let path = String(url.path.dropFirst(root.path.count + 1))
                let text = try String(contentsOf: url, encoding: .utf8)
                for (call, files) in allowed where text.contains(call) && !files.contains(path) {
                    found.append("\(path): \(call)")
                }
            }
        }
        #expect(found.isEmpty, "network calls outside NetworkPolicy: \(found.sorted())")
        // the keyboard's web page reaches nothing outside its bundle
        let engine = try String(contentsOf: root.appendingPathComponent("Keyboard/Web/engine.html"), encoding: .utf8)
        for call in ["http://", "https://", "WebSocket", "XMLHttpRequest", "EventSource", "sendBeacon"] {
            #expect(!engine.contains(call), "engine.html: \(call)")
        }
    }
}
