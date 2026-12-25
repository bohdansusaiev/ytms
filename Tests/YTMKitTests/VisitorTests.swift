import Foundation
import Synchronization
import Testing
@testable import YTMKit

/// The anonymous visitor ID: it's kept between launches, and another is asked for where one's files are refused.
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
            if signedIn { await client.setAuth(account()) }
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
        let store = Kept(), client = client(store)
        async let late = client.stream(videoID: "late")
        while !Pretend.isHolding { try await Task.sleep(for: .milliseconds(1)) }
        #expect(try await client.stream(videoID: "song").isHLS == false)
        Pretend.letGo()
        #expect(try await late.isHLS == false)
        #expect(try await late.url.path == "/visitor2/late")
        #expect(try await client.stream(videoID: "next").isHLS == false)
        #expect(Pretend.pages == 2)
        #expect(store.visitorID == "visitor2")
    }

    /// Whether an account's own files are cut off says whether it's Premium: what comes in after switching accounts was
    /// taken for the new one's.
    @Test func anAnswerAboutTheLastAccountComesLate() async throws {
        Pretend.reset()
        let client = YTMClient(session: Pretend.session)
        var file = try await client.stream(videoID: "song")
        file.visitorData = nil   // as an account's own has none
        Pretend.reset(refusing: ["visitor1"], holding: "/visitor1/song")
        let account = await client.accounts
        async let isCutOff = client.isCutOff(file, client: .webRemix, for: account)
        while !Pretend.isHolding { try await Task.sleep(for: .milliseconds(1)) }
        await client.setAuth(YouTubeSession(cookies: "SAPISID=x", session: Pretend.session) { _ in })
        Pretend.letGo()
        #expect(await isCutOff)
        #expect(await client.cutOff[ClientProfile.webRemix.name] == nil)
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

    /// The one whose files are refused goes. The next launch gets the one asked for in its place, or where that's
    /// refused too, asks for another.
    @Test func aRefusedOneIsntKept() async throws {
        Pretend.reset(refusing: ["visitor1"])
        let store = Kept()
        #expect(try await client(store).stream(videoID: "song").isHLS == false)
        #expect(store.visitorID == "visitor2")
        Pretend.reset(refusing: ["visitor1", "visitor2"])
        store.data.withLock { $0 = nil }
        #expect(try await client(store).stream(videoID: "song").isHLS)
        #expect(store.visitorID == nil)
        #expect(try await client(store).stream(videoID: "song").isHLS == false)
    }

    /// An account's own is never kept, and the anonymous one doesn't go from one account to the next.
    @Test func accountsStayApart() async throws {
        Pretend.reset()
        let store = Kept(), client = client(store)
        await client.setAuth(account())
        #expect(await client.webConfig().visitorData == "visitor1")
        #expect(store.data.withLock { $0 } == nil)
        #expect(await client.anonymousVisitorData() == "visitor2")
        #expect(store.data.withLock { $0 } != nil)
        await client.setAuth(account())
        #expect(store.data.withLock { $0 } == nil)
    }

    /// YouTube takes the ID for a bot's: opening ytms again got another, until they were kept.
    @Test(arguments: [false, true]) func oneTakenForABotsIsntKept(signedIn: Bool) async throws {
        Pretend.reset(loginRequired: ["song": Self.botCheck])
        let store = Kept(), client = client(store)
        if signedIn {
            await client.setAuth(account())
            await client.setPremium(false)
        }
        let asked = await client.anonymousVisitorData()
        #expect(store.visitorID == asked)
        await #expect(throws: YTMError.loginRequired(Self.botCheck)) { try await client.stream(videoID: "song") }
        #expect(store.visitorID == nil)
        #expect(await self.client(store).anonymousVisitorData() != asked)
    }

    /// These say nothing of the ID.
    @Test(arguments: ["This is a private video. Please sign in to verify that you may see it.", "Sign in to confirm your age"])
    func oneIsKeptWhenAVideoIsRefused(_ reason: String) async throws {
        Pretend.reset(loginRequired: ["song": reason])
        let store = Kept()
        await #expect(throws: YTMError.self) { try await client(store).stream(videoID: "song") }
        #expect(store.visitorID == "visitor1")
    }

    /// The bot check comes once the ID it's about has been replaced: the new one stays.
    @Test func aLateBotCheckIsAboutTheOldOne() async throws {
        Pretend.reset(refusing: ["visitor1"], holding: "/player/late", loginRequired: ["late": Self.botCheck])
        let store = Kept(), client = client(store)
        let late = Task { try await client.stream(videoID: "late") }
        while !Pretend.isHolding { try await Task.sleep(for: .milliseconds(1)) }
        _ = try await client.stream(videoID: "song")
        #expect(store.visitorID == "visitor2")
        Pretend.letGo()
        await #expect(throws: YTMError.loginRequired(Self.botCheck)) { try await late.value }
        #expect(store.visitorID == "visitor2")
    }

    private static let botCheck = "Sign in to confirm you’re not a bot"

    private func client(_ store: Kept) -> YTMClient {
        YTMClient(session: Pretend.session,
                  visitors: VisitorStore(load: { store.data.withLock { $0 } }, save: { new in store.data.withLock { $0 = new } }))
    }

    private func account() -> YouTubeSession { YouTubeSession(cookies: "SAPISID=x", session: Pretend.session) { _ in } }

    private final class Kept: Sendable {
        let data = Mutex<Data?>(nil)
        var visitorID: String? {
            data.withLock { $0 }.flatMap { try? JSONDecoder().decode(WebConfig.self, from: $0) }?.visitorData
        }
    }
}

private extension YTMClient {
    func setPremium(_ isPremium: Bool) { self.isPremium = isPremium }
}

/// YouTube, with a new visitor ID on each page; the files of some are refused past 1 MiB.
private final class Pretend: URLProtocol, @unchecked Sendable {
    private struct State {
        var pages = 0
        var refused: Set<String> = []
        /// By song: why its player answers that you have to sign in.
        var loginRequired: [String: String] = [:]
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
    static func reset(refusing refused: Set<String> = [], holding: String? = nil, loginRequired: [String: String] = [:]) {
        state.withLock { $0 = State(refused: refused, loginRequired: loginRequired, holding: holding) }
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
            if let reason = Self.state.withLock({ $0.loginRequired[song] }) {
                body = #"{"playabilityStatus":{"status":"LOGIN_REQUIRED","reason":"\#(reason)"}}"#
            }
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
