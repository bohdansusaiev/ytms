import Foundation
import Synchronization
import Testing
@testable import YTMKit

/// The Google session stays between ytms and YouTube: not on disk, and not at an address an answer names.
@Suite(.serialized) struct YouTubeConnectionTests {
    @Test func keepsNothingOnDisk() {
        let configuration = YouTubeConnection.session.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.urlCredentialStorage == nil)
    }

    @Test(arguments: [("https://music.youtube.com/x", true), ("https://www.youtube.com", true), ("https://youtube.com/", true),
                      ("http://music.youtube.com/x", false), ("https://notyoutube.com/", false),
                      ("https://youtube.com.example.org/", false), ("https://example.org/youtube.com", false),
                      ("https://music.youtube.com@example.org/", false)])
    func knowsYouTube(_ address: String, _ isIt: Bool) {
        #expect(YouTubeConnection.isYouTube(URL(string: address)) == isIt)
    }

    @Test func theSessionStaysBehindWhenSentElsewhere() async throws {
        for (to, keeps) in [("https://example.org/", false), ("https://www.youtube.com/there", true)] {
            Redirecting.start(to: to)
            var request = URLRequest(url: URL(string: "https://music.youtube.com/here")!)
            for header in ["Cookie", "Authorization", "X-Goog-AuthUser", "X-Goog-PageId"] {
                request.setValue("secret", forHTTPHeaderField: header)
            }
            _ = try await Redirecting.session.data(for: request)
            let arrived = try #require(Redirecting.arrived)
            #expect(arrived.url?.absoluteString == to)
            #expect((arrived.allHTTPHeaderFields ?? [:]).values.contains("secret") == keeps)
        }
    }

    /// Where a play is reported comes from an answer.
    @Test func playsAreReportedToYouTubeAlone() async throws {
        for (host, asks) in [("example.org", false), ("s.youtube.com", true)] {
            Redirecting.start(to: nil)
            let client = YTMClient(session: Redirecting.session)
            await client.setAuth(YouTubeSession(cookies: "SAPISID=secret", session: Redirecting.session) { _ in })
            let tracking = PlaybackTracking(playback: URL(string: "https://\(host)/api/stats/playback")!, watchtime: nil)
            try? await client.reportPlayback(tracking, played: 30)
            #expect((Redirecting.arrived != nil) == asks)
        }
    }
}

/// Answers everything with nothing, the first request with a redirect if one is wanted.
private final class Redirecting: URLProtocol, @unchecked Sendable {
    private static let state = Mutex<(to: String?, arrived: URLRequest?)>((nil, nil))
    static let session: URLSession = {
        let configuration = YouTubeConnection.configuration
        configuration.protocolClasses = [Redirecting.self]
        return URLSession(configuration: configuration, delegate: YouTubeConnection.session.delegate, delegateQueue: nil)
    }()

    static var arrived: URLRequest? { state.withLock { $0.arrived } }
    static func start(to address: String?) { state.withLock { $0 = (address, nil) } }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let to = Self.state.withLock { state in
            defer { (state.to, state.arrived) = (nil, request) }
            return state.to
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: to == nil ? 200 : 302, httpVersion: "HTTP/1.1",
                                       headerFields: to.map { ["Location": $0] })!
        if let to {
            var next = request
            next.url = URL(string: to)
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
}
