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

    /// Two or three songs loading at once kept every later one on HLS: the refusals of the old ID's files that came in
    /// after the first counted against the new ID.
    @Test(arguments: [false, true]) func severalSongsAtOnce(signedIn: Bool) async throws {
        for _ in 0..<20 {
            Pretend.reset(refusing: ["visitor1"])
            let client = YTMClient(session: Pretend.session)
            if signedIn {
                await client.setAuth(YouTubeSession(cookies: "SAPISID=x", session: Pretend.session) { _ in })
            }
            _ = await client.anonymousVisitorData()   // so that all three ask with the one ID
            async let first = client.stream(videoID: "1"), second = client.stream(videoID: "2")
            async let third = client.stream(videoID: "3")
            #expect(try await [first, second, third].map(\.isHLS) == [false, false, false])
            #expect(try await client.stream(videoID: "next").isHLS == false)
        }
    }

    /// The same, an answer about the old ID coming last for certain: the file's refusal, or the player's with its URL.
    @Test(arguments: ["/visitor1/late", "/player/late"]) func anAnswerAboutTheOldOneComesLate(_ path: String) async throws {
        Pretend.reset(refusing: ["visitor1"], holding: path)
        let client = YTMClient(session: Pretend.session)
        async let late = client.stream(videoID: "late")
        while !Pretend.isHolding { try await Task.sleep(for: .milliseconds(1)) }
        #expect(try await client.stream(videoID: "song").isHLS == false)
        Pretend.letGo()
        #expect(try await late.isHLS == false)
        #expect(try await late.url.path == "/visitor2/late")
        #expect(try await client.stream(videoID: "next").isHLS == false)
        #expect(Pretend.pages == 2)
    }

    /// Two decks' files, the song's and the next one's, let through by the probe and refused partway: the second's
    /// refusal put every song on HLS, though the new ID's files hadn't been tried.
    @Test func bothDecksAreRefusedPartway() async throws {
        Pretend.reset()
        let client = YTMClient(session: Pretend.session)
        let song = try await client.stream(videoID: "song"), next = try await client.stream(videoID: "next")
        await client.fileRefused(song)
        #expect(try await client.stream(videoID: "song").url.path == "/visitor2/song")
        await client.fileRefused(next)
        let again = try await client.stream(videoID: "next")
        #expect(again.url.path == "/visitor2/next")
        await client.fileRefused(again)
        #expect(try await client.stream(videoID: "next").isHLS, "the new ID's are refused too")
    }
}

/// YouTube, with a new visitor ID on each page; the files of some are refused past 1 MiB.
private final class Pretend: URLProtocol, @unchecked Sendable {
    private struct State {
        var pages = 0
        var refused: Set<String> = []
        /// The first answer at this path (`/<visitor>/<song>`, or `/player/<song>`) waits for `letGo()`.
        var holding: String?
        var held: Pretend?
    }
    private static let state = Mutex(State())
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Pretend.self]
        return URLSession(configuration: configuration)
    }()

    static var pages: Int { state.withLock { $0.pages } }
    static var isHolding: Bool { state.withLock { $0.held != nil } }
    static func reset(refusing refused: Set<String> = [], holding: String? = nil) {
        state.withLock { $0 = State(refused: refused, holding: holding) }
    }
    static func letGo() { state.withLock { $0.held.take() }?.answer() }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    private var status = 200, body = "{}"

    override func startLoading() {
        guard let url = request.url else { return }
        var path = url.path
        if path.isEmpty || path == "/" {
            let page = Self.state.withLock { $0.pages += 1; return $0.pages }
            body = #"{"VISITOR_DATA":"visitor\#(page)","INNERTUBE_CLIENT_VERSION":"1.0"}"#
        } else if path.hasSuffix("/player") {
            let visitor = request.value(forHTTPHeaderField: "X-Goog-Visitor-Id") ?? ""
            let song = Self.song(asked: request)
            path = "/player/\(song)"
            body = #"""
                {"playabilityStatus":{"status":"OK"},"streamingData":{"hlsManifestUrl":"https://files.test/song.m3u8",
                "adaptiveFormats":[{"itag":140,"mimeType":"audio/mp4","contentLength":"5000000",
                "url":"https://files.test/\#(visitor)/\#(song)"}]}}
                """#
        } else if Self.state.withLock({ $0.refused.contains(url.pathComponents.dropFirst().first ?? "") }) {
            status = 403
        }
        let waits = Self.state.withLock { state in
            guard state.holding == path else { return false }
            state.holding = nil
            state.held = self
            return true
        }
        if !waits { answer() }
    }

    private func answer() {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// A player request's `videoId`: `URLSession` hands a protocol the body as a stream.
    private static func song(asked request: URLRequest) -> String {
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        let body = try? JSONSerialization.jsonObject(with: stream) as? [String: Any]
        return body?["videoId"] as? String ?? ""
    }
}
