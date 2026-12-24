import Foundation

/// The connection every request to YouTube goes through. A signed one carries the Google session in its headers, and
/// `URLSession.shared` would write those to the disk cache as they are, beside the answer, and take the cookie along to
/// whatever address an answer sends it on to. This one keeps nothing, and the session goes to YouTube alone.
public enum YouTubeConnection {
    /// Stand-ins for YouTube, given by tests before the first request.
    nonisolated(unsafe) public static var pretend: [AnyClass] = []

    public static let session = URLSession(configuration: configuration, delegate: Redirects(), delegateQueue: nil)

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.protocolClasses = pretend + (configuration.protocolClasses ?? [])
        return configuration
    }

    /// Whether the session may be sent there: YouTube's own sites, encrypted.
    static func isYouTube(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com")
    }

    /// Everything in a request that says who's signed in.
    private static let personal = ["Cookie", "Authorization", "X-Goog-AuthUser", "X-Goog-PageId", "X-Goog-Visitor-Id"]

    /// A request on its way to another address: without the session, unless that's YouTube too.
    static func redirected(_ request: URLRequest) -> URLRequest {
        guard !isYouTube(request.url) else { return request }
        var request = request
        for header in personal { request.setValue(nil, forHTTPHeaderField: header) }
        return request
    }

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(YouTubeConnection.redirected(request))
        }
    }
}
