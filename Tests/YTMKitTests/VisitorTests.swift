import Foundation
import Synchronization
import Testing
@testable import YTMKit

/// The anonymous visitor ID: another is asked for where one's files are refused.
@Suite(.serialized) struct VisitorTests {
    /// One refused ID meant YouTube's HLS for every song until ytms was opened again.
    @Test func aRefusedOneIsReplaced() async throws {
        Pretend.reset(refusing: ["visitor1"])
        let client = YTMClient(session: Pretend.session)
        #expect(try await client.stream(videoID: "song").isHLS == false)
        #expect(await client.anonymousVisitorData() == "visitor2")
        #expect(Pretend.pages == 2)
    }

    /// Not again and again, where the network is refused whatever the ID.
    @Test func onlyOnce() async throws {
        Pretend.reset(refusing: ["visitor1", "visitor2", "visitor3"])
        let client = YTMClient(session: Pretend.session)
        for _ in 0..<3 { #expect(try await client.stream(videoID: "song").isHLS) }
        #expect(Pretend.pages == 2)
    }
}

/// YouTube, with a new visitor ID on each page; the files of some are refused past 1 MiB.
private final class Pretend: URLProtocol, @unchecked Sendable {
    private static let state = Mutex<(pages: Int, refused: Set<String>)>((0, []))
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Pretend.self]
        return URLSession(configuration: configuration)
    }()

    static var pages: Int { state.withLock { $0.pages } }
    static func reset(refusing refused: Set<String> = []) { state.withLock { $0 = (0, refused) } }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        var status = 200, body = "{}"
        if url.path.isEmpty || url.path == "/" {
            let page = Self.state.withLock { $0.pages += 1; return $0.pages }
            body = #"{"VISITOR_DATA":"visitor\#(page)","INNERTUBE_CLIENT_VERSION":"1.0"}"#
        } else if url.path.hasSuffix("/player") {
            let visitor = request.value(forHTTPHeaderField: "X-Goog-Visitor-Id") ?? ""
            body = #"""
                {"playabilityStatus":{"status":"OK"},"streamingData":{"hlsManifestUrl":"https://files.test/song.m3u8",
                "adaptiveFormats":[{"itag":140,"mimeType":"audio/mp4","contentLength":"5000000",
                "url":"https://files.test/\#(visitor)"}]}}
                """#
        } else if Self.state.withLock({ $0.refused.contains(url.lastPathComponent) }) {
            status = 403
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
