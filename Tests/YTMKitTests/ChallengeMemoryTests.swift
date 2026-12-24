import Foundation
import os
import Testing
@testable import YTMKit

@Suite(.serialized) struct ChallengeMemoryTests {
    /// The player script is 8 MB in memory: once it has given its answers' functions, it isn't kept beside them.
    @Test func theScriptIsNotKept() throws {
        let context = try ChallengeSolver.solvers("_result.n = (value) => value + '!';")
        let result = context.objectForKeyedSubscript("_result")
        #expect(result?.objectForKeyedSubscript("n").call(withArguments: ["a"])?.toString() == "a!")
        #expect(context.objectForKeyedSubscript("_code")?.isNull == true)
    }

    /// Left alone, the solvers go (30 MB); the next challenge brings them back without asking YouTube again.
    @Test func idleSolversGoAndComeBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "1\n_result.n = (value) => value + '!';".write(to: folder.appending(path: "0e2e0e2e.js"), atomically: true,
                                                          encoding: .utf8)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerVersion.self]
        let solver = ChallengeSolver(session: URLSession(configuration: configuration), cacheDirectory: folder,
                                     idleTime: .milliseconds(50))
        #expect(try await solver.solve(n: ["a"], sig: []) == ["a": "a!"])
        let limit = Date.now.addingTimeInterval(5)
        while await solver.isLoaded, Date.now < limit { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await !solver.isLoaded)
        #expect(try await solver.solve(n: ["b"], sig: []) == ["b": "b!"])
        #expect(PlayerVersion.asked.withLock(\.self) == 1)
    }
}

/// Says which player version YouTube has now, and how often it was asked.
private final class PlayerVersion: URLProtocol, @unchecked Sendable {
    static let asked = OSAllocatedUnfairLock(initialState: 0)

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.asked.withLock { $0 += 1 }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("'/s/player/0e2e0e2e/'".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
