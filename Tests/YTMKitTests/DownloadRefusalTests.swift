import Foundation
import Testing
@testable import YTMKit

/// What a download is told when YouTube won't give a song: a refusal ends it, so a failure must never read as one.
@Suite(.serialized) struct DownloadRefusalTests {
    private struct SignedIn: InnerTubeAuth {
        func headers(origin: String) async throws -> [String: String] { [:] }
        func received(_ response: HTTPURLResponse) async {}
    }
    private static let premiumOnly = "Music Premium members only"

    private func client(signedIn: Bool = true) -> YTMClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Answers.self]
        return YTMClient(session: URLSession(configuration: configuration), auth: signedIn ? SignedIn() : nil)
    }

    /// Why the song can't be downloaded, and why it can't be played.
    private func refusals(_ client: YTMClient) async -> (download: (any Error)?, play: (any Error)?) {
        let file = URL.temporaryDirectory.appending(path: "ytms-\(UUID().uuidString)")
        var errors: (download: (any Error)?, play: (any Error)?)
        do { _ = try await client.downloadAudio(videoID: "v", to: file) { _ in } } catch { errors.download = error }
        do { _ = try await client.resolveStream(videoID: "v") } catch { errors.play = error }
        return errors
    }

    /// The account's player failed for a moment, and the song was given up as one for Premium members, whose it is.
    @Test func aMembersSongOutlivesAFailure() async {
        Answers.set(["VISIONOS": .refuses("UNPLAYABLE", Self.premiumOnly), "/iframe_api": .fails(503)])
        for isPremium in [true, nil] {
            let client = client()
            await client.know(isPremium: isPremium)
            let refusals = await refusals(client)
            #expect((refusals.download as? YTMError)?.isFinal == false, "\(String(describing: refusals.download))")
            #expect(refusals.play as? YTMError == .premiumOnly(Self.premiumOnly), "to play, it says what it did")
        }
    }

    /// Their file refused part way is this run's trouble too.
    @Test func aMembersSongOutlivesACutOff() async {
        Answers.set(["VISIONOS": .refuses("UNPLAYABLE", Self.premiumOnly)])
        let client = client()
        await client.know(isPremium: true, cutOff: true)
        #expect(await refusals(client).download as? DownloadError == .fileRefused)
    }

    @Test func premiumOnlyEndsWithoutPremium() async {
        Answers.set(["VISIONOS": .refuses("UNPLAYABLE", Self.premiumOnly), "/iframe_api": .fails(503)])
        let free = client(), cutOff = client()
        await free.know(isPremium: false)
        await cutOff.know(isPremium: nil, cutOff: true)
        for client in [free, cutOff, client(signedIn: false)] {
            #expect(await refusals(client).download as? YTMError == .premiumOnly(Self.premiumOnly))
        }
    }

    /// A song made for kids is refused as a missing one is: only the second client can tell, when it answers.
    @Test func aSongForKidsOutlivesAFailure() async {
        Answers.set(["VISIONOS": .refuses("ERROR", "Video unavailable"), "IOS_PRODUCER": .fails(500)])
        let failed = await refusals(client(signedIn: false))
        #expect(failed.download as? YTMError == .http(status: 500, message: ""))
        #expect(failed.play as? YTMError == .unplayable("Video unavailable"))
        Answers.set(["VISIONOS": .refuses("ERROR", "Video unavailable"), "IOS_PRODUCER": .refuses("ERROR", "Gone")])
        #expect(await refusals(client(signedIn: false)).download as? YTMError == .unplayable("Video unavailable"))
    }

    @Test func onlyARefusalIsFinal() {
        let final: [YTMError] = [.unplayable("This video is unavailable"), .premiumOnly(""), .ageRestricted(""), .gone(""),
                                 .loginRequired("This is a private video. Please sign in to verify that you may see it.")]
        let passing: [YTMError] = [.loginRequired("Sign in to confirm you’re not a bot"), .signedOut, .noAudioStream,
                                   .unplayable("This content isn't available, try again later."),
                                   .unplayable("The page needs to be reloaded."), .http(status: 500, message: "")]
        #expect(final.filter { !$0.isFinal }.isEmpty)
        #expect(passing.filter(\.isFinal).isEmpty)
    }
}

private extension YTMClient {
    func know(isPremium: Bool?, cutOff: Bool = false) {
        self.isPremium = isPremium
        if cutOff { self.cutOff[ClientProfile.webRemix.name] = true }
    }
}

/// Answers requests by the client that asks or the path asked for; anything else with an empty page.
private final class Answers: URLProtocol, @unchecked Sendable {
    enum Answer { case refuses(String, String), fails(Int) }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var answers: [String: Answer] = [:]
    static func set(_ new: [String: Answer]) { lock.withLock { answers = new } }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let ids = [ClientProfile.visionOS, .iosProducer].map { ("\($0.id)", $0.name) }
        let asker = ids.first { $0.0 == request.value(forHTTPHeaderField: "X-YouTube-Client-Name") }?.1
        var status = 200, body = "{}"
        switch Self.lock.withLock({ Self.answers[asker ?? url.path] }) {
        case .refuses(let code, let reason)?: body = #"{"playabilityStatus":{"status":"\#(code)","reason":"\#(reason)"}}"#
        case .fails(let code)?: status = code
        case nil: break
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                              headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
