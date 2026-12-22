import Foundation
import Synchronization
import Testing
@testable import YTMKit

/// The anonymous visitor ID: another is asked for where one's files are refused, and it's kept between launches.
@Suite(.serialized) struct VisitorTests {
    /// Two launches a minute apart waited for music.youtube.com's page each time.
    @Test func isKeptBetweenLaunches() async throws {
        Pretend.reset()
        let store = Kept()
        _ = try await client(store).stream(videoID: "song")
        #expect(Pretend.pages == 1)
        let next = client(store)
        #expect(try await next.stream(videoID: "song").isHLS == false)
        #expect(await next.webConfig().visitorData == "visitor1")
        #expect(Pretend.pages == 1, "the second launch asked for no page")
    }

    @Test func isAskedForAgainAfterADay() async throws {
        Pretend.reset()
        let store = Kept()
        for age in [YTMClient.webConfigTTL + 1, -60] {   // from the future: the clock was changed
            store.data.withLock {
                $0 = try? JSONEncoder().encode(WebConfig(version: "1", visitorData: "old", fetchedAt: .now - age))
            }
            #expect(await client(store).anonymousVisitorData() != "old")
        }
    }

    /// As first saved: never edit it to make this pass (AGENTS.md, Saved data).
    @Test func readsWhatWasSaved() throws {
        let saved = #"{"version":"1.0","visitorData":"v","fetchedAt":0}"#
        #expect(try JSONDecoder().decode(WebConfig.self, from: Data(saved.utf8)).visitorData == "v")
    }

    /// One refused ID meant YouTube's HLS for every song until ytms was opened again.
    @Test func aRefusedOneIsReplaced() async throws {
        Pretend.reset(refusing: ["visitor1"])
        let store = Kept(), client = client(store)
        #expect(try await client.stream(videoID: "song").isHLS == false)
        #expect(await client.anonymousVisitorData() == "visitor2")
        #expect(Pretend.pages == 2)
    }

    /// Not again and again, where the network is refused whatever the ID; and the refused one isn't kept.
    @Test func onlyOnce() async throws {
        Pretend.reset(refusing: ["visitor1", "visitor2", "visitor3"])
        let store = Kept(), client = client(store)
        for _ in 0..<3 { #expect(try await client.stream(videoID: "song").isHLS) }
        #expect(Pretend.pages == 2)
        #expect(store.data.withLock { $0 } == nil)
    }

    /// An account's own is never kept, and the anonymous one doesn't go from one account to the next.
    @Test func accountsStayApart() async throws {
        Pretend.reset()
        let store = Kept(), client = client(store)
        func account() -> YouTubeSession { YouTubeSession(cookies: "SAPISID=x", session: Pretend.session) { _ in } }
        await client.setAuth(account())
        #expect(await client.webConfig().visitorData == "visitor1")
        #expect(store.data.withLock { $0 } == nil)
        #expect(await client.anonymousVisitorData() == "visitor2")
        #expect(store.data.withLock { $0 } != nil)
        await client.setAuth(account())
        #expect(store.data.withLock { $0 } == nil)
    }

    private func client(_ store: Kept) -> YTMClient {
        YTMClient(session: Pretend.session,
                  visitors: VisitorStore(load: { store.data.withLock { $0 } }, save: { new in store.data.withLock { $0 = new } }))
    }

    private final class Kept: Sendable { let data = Mutex<Data?>(nil) }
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
