import Foundation
import os
import Testing
@testable import YTMKit
@testable import ytms

/// A song or a request that fails: the music goes on where it can.
@MainActor
struct PlayerFailureTests {
    /// Autoplay asked once: failing then, the music stopped at the queue's end.
    @Test func autoplayAsksAgain() async throws {
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let player = Player(resolve: { _ in throw CancellationError() }, radio: { _ in
            let n = asked.withLock { $0 += 1; return $0 }
            if n == 1 { throw URLError(.timedOut) }
            return Player.RadioSongs(items: [song("b")], more: nil)
        })
        keepingDefaults { player.autoplay = true }
        player.play([song("a")])
        player.topUp()
        for _ in 0..<200 where player.queue.count < 2 {
            try await Task.sleep(for: .milliseconds(10))
            player.topUp()
        }
        // Asked again, then maybe once more, for what goes after "b".
        #expect(player.queue.map(\.videoID) == ["a", "b"] && asked.withLock(\.self) >= 2)
    }

    /// One song YouTube won't play stopped the whole queue.
    @Test func aSongYouTubeWontPlayIsPassedOver() async throws {
        let player = try await makePlayer(refused: ["b", "c"], error: YTMError.unplayable("removed"))
        player.play(["a", "b", "c", "d"].map(song))
        player.next()
        try await wait { player.current?.videoID == "d" && player.position > 0 }
        #expect(player.current?.videoID == "d" && player.isPlaying && player.lastError == nil)
    }

    /// So is the first that Autoplay adds, when the music waits for it at the queue's end.
    @Test func autoplaysFirstSongIsPassedOverToo() async throws {
        let file = try await silence(seconds: 9)
        let player = Player(resolve: { id in
            if id == "b" { throw YTMError.unplayable("removed") }
            return .local(file, duration: 9, loudnessDb: nil)
        }, radio: { _ in
            try await Task.sleep(for: .milliseconds(100))
            return Player.RadioSongs(items: ["b", "c"].map(song), more: nil)
        })
        keepingDefaults { player.autoplay = true }
        player.play([song("a")])
        player.next()
        try await wait { player.current?.videoID == "c" && player.position > 0 }
        #expect(player.current?.videoID == "c" && player.isPlaying && player.lastError == nil)
    }

    /// Offline, all of them fail: the queue stays where it is. So does a song that was picked.
    @Test func otherFailuresStopThere() async throws {
        let offline = try await makePlayer(refused: ["b", "c"], error: URLError(.notConnectedToInternet))
        offline.play(["a", "b", "c", "d"].map(song))
        offline.next()
        try await wait { offline.lastError != nil }
        #expect(offline.current?.videoID == "b" && !offline.isPlaying)

        let picked = try await makePlayer(refused: ["b"], error: YTMError.unplayable("removed"))
        picked.play(["a", "b", "c"].map(song), startingAt: 1)
        try await wait { picked.lastError != nil }
        #expect(picked.current?.videoID == "b" && !picked.isPlaying)
    }

    /// Every song refused, with Repeat on: it ends.
    @Test func aQueueThatWontPlayAtAllStops() async throws {
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let player = Player(resolve: { _ in
            asked.withLock { $0 += 1 }
            throw YTMError.unplayable("removed")
        })
        player.repeats = .all
        player.play(["a", "b", "c"].map(song))
        try await wait { player.lastError != nil }
        player.next()
        try await wait { player.lastError != nil }
        #expect(!player.isPlaying && asked.withLock(\.self) < 40)
    }

    /// Paused overnight, a song's address no longer works: Play asks for a new one, and goes on from there.
    @Test func playAfterTheAddressRanOut() async throws {
        let file = try await silence(seconds: 9), asked = OSAllocatedUnfairLock(initialState: 0)
        let player = Player(resolve: { _ in
            let n = asked.withLock { $0 += 1; return $0 }
            return ResolvedStream(url: file, isHLS: false, mimeType: "", bitrate: nil, contentLength: nil, duration: 9,
                                  loudnessDb: nil, expiresAt: n == 1 ? .now : .distantFuture, hlsURL: nil)
        })
        player.play([song("a")], at: 3)
        try await wait { player.position > 3 }
        player.togglePlay()
        let paused = player.position
        player.togglePlay()
        try await wait { player.position > paused + 0.1 }
        #expect(asked.withLock(\.self) == 2 && player.isPlaying && player.position >= paused)
    }

    private func makePlayer(refused: Set<String>, error: any Error) async throws -> Player {
        let file = try await silence(seconds: 9)
        return Player(resolve: { id in
            if refused.contains(id) { throw error }
            return .local(file, duration: 9, loudnessDb: nil)
        })
    }

    private func wait(for done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(30)) }
    }
}

private func song(_ id: String) -> QueueItem { QueueItem(videoID: id, title: id, artist: "") }
