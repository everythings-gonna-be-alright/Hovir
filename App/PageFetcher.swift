import Foundation

/// A web page as the server sent it, decoded to text.
struct Page: Equatable {
    var html: String
    /// where it ended up (after redirects): relative links resolve against this
    var url: URL
}

/// Loads the one page the user shared, and nothing else: no cookies, no cache, web pages only.
struct PageFetcher {
    enum Failure: LocalizedError, Equatable {
        case notWebPage
        case notHTML
        case tooLarge
        case unavailable

        var errorDescription: String? {
            switch self {
            case .notWebPage, .notHTML: "This link isn't a web page.".localized
            case .tooLarge: "This page is too large to read.".localized
            case .unavailable: "Couldn't load this page.".localized
            }
        }
    }

    /// far more than any article's HTML
    static let maxBytes = 5_000_000

    let session: URLSession

    /// No cookies, cache or credentials: the site sees a first-time visitor, nothing is kept afterwards.
    static let privateSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    init(session: URLSession = PageFetcher.privateSession) {
        self.session = session
    }

    func fetch(_ url: URL) async throws -> Page {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { throw Failure.notWebPage }
        let (bytes, response) = try await session.bytes(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw Failure.unavailable }
        let type = response.mimeType?.lowercased() ?? "text/html"
        guard type == "text/html" || type == "application/xhtml+xml" else { throw Failure.notHTML }
        if response.expectedContentLength > Self.maxBytes { throw Failure.tooLarge }
        // read as it arrives and stop at the cap (the declared length can be missing or wrong)
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > Self.maxBytes { throw Failure.tooLarge }
        }
        return Page(html: Self.decode(data, declared: response.textEncodingName), url: response.url ?? url)
    }

    /// The charset the server declared, else the page's own <meta charset>, else UTF-8.
    static func decode(_ data: Data, declared: String?) -> String {
        for name in [declared, metaCharset(data)].compactMap({ $0 }) {
            let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            guard cf != kCFStringEncodingInvalidId else { continue }
            if let text = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))) {
                return text
            }
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// `<meta charset="x">` or `<meta http-equiv="Content-Type" content="text/html; charset=x">` near the top.
    private static func metaCharset(_ data: Data) -> String? {
        let head = String(decoding: data.prefix(4096), as: UTF8.self).lowercased()
        guard let range = head.range(of: #"<meta[^>]*charset\s*=\s*["']?([a-z0-9_\-]+)"#, options: .regularExpression) else { return nil }
        let tag = head[range]
        guard let eq = tag.range(of: "charset", options: .backwards) else { return nil }
        return tag[eq.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "=\"' "))
    }
}
