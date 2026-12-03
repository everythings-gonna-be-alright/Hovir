import Foundation

/// The app's only way onto the network. Every request names its purpose, and the purpose says where it may go;
/// anything else is refused before a byte is sent, and so is a redirect somewhere it may not go.
///
/// - `modelDownload`: on-device models the user tapped Download for: the voices (Hugging Face and its download
///   servers), the stress dictionary and the speech models for more languages (GitHub's raw files). HTTPS only.
/// - `sharedPage`: the page the user shared to Hovir: any web address, since it's theirs to choose, and its
///   redirects (a short link leads to its article). No cookies, cache or credentials (PageFetcher).
///
/// There's nothing else: no analytics, no update checks, no fonts or images from a server. A new kind of request
/// means a new purpose here (and a line in the privacy policy). `NetworkPolicyTests` checks the hosts and that
/// no code reaches the network around this file.
enum NetworkPolicy {
    enum Purpose: Sendable { case modelDownload, sharedPage }

    struct Refused: LocalizedError {
        let host: String
        var errorDescription: String? { String(format: "Hovir doesn't connect to %@.".localized, host) }
    }

    /// hosts the model downloads may use: these, and their subdomains
    static let modelHosts = ["huggingface.co", "hf.co", "raw.githubusercontent.com"]
    static let maxRedirects = 5

    static func allows(_ url: URL, for purpose: Purpose) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host()?.lowercased(), !host.isEmpty else { return false }
        switch purpose {
        case .modelDownload:
            return scheme == "https" && modelHosts.contains { host == $0 || host.hasSuffix("." + $0) }
        case .sharedPage:
            return scheme == "https" || scheme == "http"
        }
    }

    static func followsRedirect(to url: URL, for purpose: Purpose, hops: Int) -> Bool {
        hops <= maxRedirects && allows(url, for: purpose)
    }

    /// Throws (and logs, in Debug) when the request may not be made.
    static func check(_ url: URL, for purpose: Purpose) throws {
        guard allows(url, for: purpose) else {
            refused(url, purpose)
            throw Refused(host: url.host() ?? url.absoluteString)
        }
    }

    /// The session for a purpose: no cookies, cache or credentials kept, and its redirects checked.
    static func session(for purpose: Purpose) -> URLSession {
        switch purpose {
        case .modelDownload: modelSession
        case .sharedPage: pageSession
        }
    }

    private static let modelSession = makeSession(.modelDownload)
    private static let pageSession = makeSession(.sharedPage)

    private static func makeSession(_ purpose: Purpose) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        if purpose == .sharedPage { config.timeoutIntervalForRequest = 20 }
        return URLSession(configuration: config, delegate: RedirectGuard(purpose: purpose), delegateQueue: nil)
    }

    fileprivate static func refused(_ url: URL, _ purpose: Purpose) {
        #if DEBUG
        NSLog("Hovir network: refused %@ (%@)", url.absoluteString, String(describing: purpose))
        #endif
    }
}

/// Follows a redirect only where the request's purpose may go, and only a few times.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    let purpose: NetworkPolicy.Purpose
    init(purpose: NetworkPolicy.Purpose) { self.purpose = purpose }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let hops = (task.taskDescription.flatMap(Int.init) ?? 0) + 1
        task.taskDescription = String(hops)
        guard let url = request.url, NetworkPolicy.followsRedirect(to: url, for: purpose, hops: hops) else {
            if let url = request.url { NetworkPolicy.refused(url, purpose) }
            task.cancel()
            return completionHandler(nil)
        }
        completionHandler(request)
    }
}
