import NaturalLanguage
import WebKit

/// The readable part of a web page.
struct Article: Equatable {
    var title: String
    /// headings and paragraphs, in reading order, whitespace tidied
    var paragraphs: [String]
    /// ISO code: "uk", "en", "de"… (the page's declared language, else recognised from the text)
    var lang: String
    /// where it was found (nil: text saved in History that never had a page)
    var url: URL?
}

extension Article {
    /// A History entry to read aloud from its saved text: a saved article's first block is its headline (as
    /// Save to History wrote it); a dictation has none, all of it is read.
    init(saved item: Dictation) {
        let blocks = item.text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let isArticle = item.source == .web && blocks.count > 1
        self.init(title: isArticle ? blocks[0] : "", paragraphs: isArticle ? Array(blocks.dropFirst()) : blocks,
                  lang: item.lang.isEmpty ? "en" : item.lang, url: item.url)
    }
}

extension Article {
    /// Text shared from another app: each line a paragraph (blank lines dropped), no headline, the language
    /// recognised from the text.
    init(shared text: String) {
        let paragraphs = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        self.init(title: "", paragraphs: paragraphs,
                  lang: ArticleExtractor.language(declared: nil, text: paragraphs), url: nil)
    }
}

/// Finds the article in a page with Mozilla's Readability (the engine of Firefox Reader View), run in a
/// locked-down, invisible web view: the page's own scripts never run, every network load (images, styles,
/// trackers) is blocked, and nothing is stored. Only our script reads the already-fetched HTML.
@MainActor
final class ArticleExtractor: NSObject, WKNavigationDelegate {
    enum Failure: LocalizedError, Equatable {
        case noArticle
        case homePage

        var errorDescription: String? {
            switch self {
            case .noArticle: "There's no article to read on this page.".localized
            case .homePage: "This is a site's home page. Open an article, then share it to Hovir.".localized
            }
        }
    }

    private var loaded: CheckedContinuation<Void, Error>?

    func extract(_ page: Page) async throws -> Article {
        // a front page lists other articles; there's nothing on it to read out
        if page.url.path().isEmpty || page.url.path() == "/", page.url.query() == nil { throw Failure.homePage }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.userContentController.add(try await Self.blockEverything())
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 800), configuration: config)
        webView.navigationDelegate = self
        try await withCheckedThrowingContinuation { cont in
            loaded = cont
            webView.loadHTMLString(page.html, baseURL: page.url)
        }
        let result = try await Self.run(Self.script, in: webView)
        guard let dict = result as? [String: Any],
              let paragraphs = dict["paragraphs"] as? [String] else { throw Failure.noArticle }
        let title = (dict["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // the headline is read once, as the title, not again as the first paragraph
        var body = paragraphs
        while let first = body.first, first == title { body.removeFirst() }
        guard body.joined().count >= 200 else { throw Failure.noArticle }
        return Article(title: title, paragraphs: body, lang: Self.language(declared: dict["lang"] as? String, text: body),
                       url: page.url)
    }

    /// WebKit's callAsyncJavaScript through its Objective-C method: the Swift async version lives in
    /// libswiftWebKit, which only iOS 26 ships, so linking it made the app crash at launch on iOS 18.
    private static func run(_ script: String, in webView: WKWebView) async throws -> Any? {
        try await withCheckedThrowingContinuation { cont in
            webView.__callAsyncJavaScript(script, arguments: [:], inFrame: nil, in: .defaultClient) { value, error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: value) }
            }
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded?.resume(); loaded = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error); loaded = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error); loaded = nil
    }

    // MARK: details

    /// The language Apple's on-device recogniser finds in the text, when it's sure (and there's a sentence or more to
    /// go on); else the page's declared one ("de" from "de-DE"); else its best guess. Text over declaration: many
    /// sites' templates declare "en" over Ukrainian text, and the player then offered the English voice for it.
    nonisolated static func language(declared: String?, text: [String]) -> String {
        let sample = String(text.joined(separator: " ").prefix(4000))
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        let found = recognizer.languageHypotheses(withMaximum: 1).first
        let code = { (l: NLLanguage) in String(l.rawValue.split(separator: "-")[0]) }
        if let found, found.value >= 0.8, sample.split(separator: " ").count >= 6 { return code(found.key) }
        if let d = declared?.lowercased().split(separator: "-").first, (2...3).contains(d.count), d.allSatisfy(\.isLetter) {
            return String(d)
        }
        return recognizer.dominantLanguage.map(code) ?? "en"
    }

    private static var ruleList: WKContentRuleList?

    /// A content blocker that refuses every load: the HTML is already here, nothing else is needed.
    private static func blockEverything() async throws -> WKContentRuleList {
        if let ruleList { return ruleList }
        let rules = #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}}]"#
        let list = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "hovir.block-all", encodedContentRuleList: rules)
        guard let list else { throw Failure.noArticle }
        ruleList = list
        return list
    }

    private static let script: String = {
        let readability = Bundle.main.url(forResource: "Readability", withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        return readability + #"""

            const page = document.cloneNode(true);
            // before Readability (it strips classes from what it returns): page furniture recognised by its
            // class or id — sharing, author cards, related links, ads, disclaimers, comments, cookie notices —
            // but only small blocks, so a wrapper holding the article itself is never taken out
            const furniture = /(^|[\s_-])(share|sharing|social|related|recirc|newsletter|subscribe|promo|advert|ads?|sponsor(ed)?|disclaimer|affiliate|author|bio|byline|comments?|cookie|consent|paywall|tags?|breadcrumbs?|toolbar|more-from|read-more|outbrain|taboola|hatnote|dablink|reference|mw-editsection)([\s_-]|$)/i;
            page.querySelectorAll("[class],[id]").forEach(el => {
                const names = (typeof el.className === "string" ? el.className : "") + " " + (el.id || "");
                if (furniture.test(names) && (el.textContent || "").length < 1500) el.remove();
            });
            page.querySelectorAll("button,form,dialog,[hidden],[aria-hidden=true],[role=note]").forEach(el => el.remove());
            const parsed = new Readability(page, { charThreshold: 200 }).parse();
            if (!parsed) return null;
            // invisible characters (zero-width spaces, joiners, soft hyphens) would trip up the voice
            const tidy = s => s.replace(/[​-‍⁠﻿­]/g, "").replace(/\s+/g, " ").trim();
            const words = s => s.split(" ").filter(Boolean).length;
            // the article's HTML, parsed in a detached document (nothing in it loads)
            const doc = document.implementation.createHTMLDocument("");
            doc.body.innerHTML = parsed.content || "";
            // not prose: fact tables, pictures, citation marks [1], leftovers of navigation
            doc.body.querySelectorAll("table,figure,sup,nav,aside,style,script,noscript").forEach(el => el.remove());
            const boilerplate = /^(advertisement|реклама|sponsored|when you (buy|purchase) .*through|we may earn|read more|читайте також|see also|related)\b/i;
            const blocks = [];
            doc.body.querySelectorAll("h1,h2,h3,h4,h5,h6,p,li,blockquote,pre").forEach(el => {
                if (el.querySelector("p,li,blockquote")) return;   // a wrapper: its children are read instead
                const t = tidy(el.textContent || "");
                if (!t) return;
                const heading = /^H[1-6]$/.test(el.tagName);
                // mostly links: a list of other articles, not this one
                const linked = Array.from(el.querySelectorAll("a")).reduce((n, a) => n + tidy(a.textContent || "").length, 0);
                if (!heading && linked > t.length * 0.6) return;
                // one-word list items ("Oil"), labels and buttons ("View Bio", "Advertisement")
                if (el.tagName === "LI" && words(t) < 3) return;
                if (!heading && words(t) < 4 && !/[.!?…»”"]$/.test(t)) return;
                // dates, times and "updated 3 hours ago": short, no sentence, has digits
                if (!heading && words(t) < 9 && /\d/.test(t) && !/[.!?…»”"]$/.test(t)) return;
                if (boilerplate.test(t)) return;
                if (/ctrl\s*\+\s*enter/i.test(t)) return;
                // photo captions with their credit ("… Фото: facebook/…", "Photo: Getty Images")
                if (!heading && words(t) < 16 && /(^|\s)(фото|photo|image|picture|ілюстрація)\s*:/i.test(t)) return;   // "found a typo? select it and press Ctrl + Enter"
                if (/[\w.+-]+@[\w-]+\.[\w.]+|\[email\s*protected\]/i.test(t)) return;   // contact details
                blocks.push({ t, heading });
            });
            // a heading with nothing under it (a "Related" box that was removed) isn't read either
            while (blocks.length && blocks[blocks.length - 1].heading) blocks.pop();
            const texts = blocks.map(b => b.t);
            if (texts.length === 0 && parsed.textContent) {
                parsed.textContent.split(/\n\s*\n/).map(tidy).filter(Boolean).forEach(t => texts.push(t));
            }
            // the headline: the page's own <h1> when the <title> is that plus the site's name ("X - Wikipedia")
            let title = tidy(parsed.title || "");
            const h1s = Array.from(document.querySelectorAll("h1")).map(h => tidy(h.textContent || "")).filter(Boolean);
            const match = h1s.find(h => h !== title && title.startsWith(h) && /^[\s\-–—|:·]+/.test(title.slice(h.length)));
            if (match) title = match;
            else {
                const cut = title.split(/\s+[\-–—|·]\s+/);
                if (cut.length > 1 && h1s.length === 0) title = cut.slice(0, -1).join(" - ");
            }
            return { title: title, paragraphs: texts, lang: parsed.lang || document.documentElement.lang || "" };
            """#
    }()
}
