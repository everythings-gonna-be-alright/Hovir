import Foundation
import Testing
@testable import Hovir

/// Loads the one page the user shared: web pages only, HTML only, size-capped, in the page's own charset.
struct PageFetcherTests {
    @Test(arguments: ["file:///etc/hosts", "ftp://example.com/a", "javascript:alert(1)"])
    func onlyWebLinksAreFetched(_ link: String) async {
        await #expect(throws: PageFetcher.Failure.notWebPage) {
            try await PageFetcher(session: StubServer.session).fetch(URL(string: link)!)
        }
    }

    /// A PDF or an image isn't a page to read.
    @Test func nonHTMLIsRefused() async {
        let url = URL(string: "https://example.com/file.pdf")!
        StubServer.serve(url, .init(headers: ["Content-Type": "application/pdf"], body: Data("%PDF-1.7".utf8)))
        await #expect(throws: PageFetcher.Failure.notHTML) {
            try await PageFetcher(session: StubServer.session).fetch(url)
        }
    }

    /// A page bigger than any article (a data dump, a disguised download) is refused, not kept in memory.
    @Test func hugePageIsRefused() async {
        let url = URL(string: "https://example.com/huge")!
        StubServer.serve(url, .init(headers: ["Content-Type": "text/html"], body: Data(count: PageFetcher.maxBytes + 1)))
        await #expect(throws: PageFetcher.Failure.tooLarge) {
            try await PageFetcher(session: StubServer.session).fetch(url)
        }
    }

    /// 404, 500: say the page couldn't be loaded rather than reading an error page aloud.
    @Test func errorStatusIsAFailure() async {
        let url = URL(string: "https://example.com/missing")!
        StubServer.serve(url, .init(status: 404, headers: ["Content-Type": "text/html"], body: Data("<p>Not found</p>".utf8)))
        await #expect(throws: PageFetcher.Failure.unavailable) {
            try await PageFetcher(session: StubServer.session).fetch(url)
        }
    }

    /// Many Ukrainian sites still serve windows-1251: read as UTF-8 it would be gibberish.
    @Test func pageIsDecodedInItsCharset() async throws {
        let url = URL(string: "https://news.example.ua/cp1251")!
        let html = "<html><body><p>Привіт, світе! Їжак і ґанок.</p></body></html>"
        let cfEncoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsCyrillic.rawValue))
        StubServer.serve(url, .init(headers: ["Content-Type": "text/html; charset=windows-1251"],
                                    body: html.data(using: String.Encoding(rawValue: cfEncoding))!))
        let page = try await PageFetcher(session: StubServer.session).fetch(url)
        #expect(page.html == html)
    }

    /// No charset in the header: the page's own <meta charset> decides.
    @Test func metaCharsetIsHonoured() async throws {
        let url = URL(string: "https://news.example.ua/meta")!
        let html = "<html><head><meta charset=\"windows-1251\"></head><body><p>Добрий день</p></body></html>"
        let cfEncoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsCyrillic.rawValue))
        StubServer.serve(url, .init(headers: ["Content-Type": "text/html"],
                                    body: html.data(using: String.Encoding(rawValue: cfEncoding))!))
        let page = try await PageFetcher(session: StubServer.session).fetch(url)
        #expect(page.html == html)
    }
}

/// Fake web server for the fetcher's URLSession: answers each URL with a canned response.
final class StubServer: URLProtocol {
    struct Reply { var status = 200; var headers: [String: String] = [:]; var body = Data() }
    nonisolated(unsafe) private static var replies: [URL: Reply] = [:]
    private static let lock = NSLock()

    static func serve(_ url: URL, _ reply: Reply) { lock.withLock { replies[url] = reply } }

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubServer.self]
        return URLSession(configuration: config)
    }()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, let reply = Self.lock.withLock({ Self.replies[url] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost)); return
        }
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
