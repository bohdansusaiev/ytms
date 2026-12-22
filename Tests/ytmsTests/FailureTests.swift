import Foundation
import os
import Security
import Testing
@testable import YTMKit
@testable import ytms

/// What ytms does when something fails: nothing of the person's is lost, and the music goes on.
@MainActor
struct FailureTests {
    // MARK: Downloads

    /// The download folder on a drive that wasn't connected at launch: every download was forgotten.
    @Test func aDriveThatsAwayKeepsItsDownloads() {
        var index = DownloadIndex()
        index.songs["a"] = DownloadedSong(videoID: "a", title: "A", artist: "",
                                          file: URL(filePath: "/Volumes/ytms-not-connected/ytms/A/Singles/A.m4a"))
        index.songs["b"] = DownloadedSong(videoID: "b", title: "B", artist: "", file: URL(filePath: "/nowhere/B.m4a"))
        index.items = [DownloadItem(id: "VLPL1", kind: .playlist, title: "", subtitle: "", videoIDs: ["a", "b"])]
        index.dropMissingFiles()
        #expect(index.items.map(\.videoIDs) == [["a"]], "one deleted from this Mac's own disk goes")
        #expect(DownloadIndex.isGone(URL(filePath: "/Volumes/\(startupDisk)/nowhere/B.m4a")), "a drive that's here")
    }

    private var startupDisk: String {
        (try? URL(filePath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
    }

    /// A server error took the song out of its album for good.
    @Test func onlyASongThatCantBeHadIsGivenUp() {
        let passing: [any Error] = [YTMError.http(status: 500, message: ""), YTMError.signedOut,
                                    YTMError.loginRequired("bot"), DownloadError.interrupted, DownloadError.fileRefused,
                                    URLError(.timedOut), CocoaError(.fileWriteOutOfSpace)]
        #expect(!passing.contains(where: Downloads.isFinal))
        #expect(Downloads.isFinal(YTMError.unplayable("removed")) && Downloads.isFinal(DownloadError.streamOnly))
    }

    // MARK: Account

    /// A Keychain that wouldn't answer read as a session that had ended, and the account was signed out.
    @Test func aKeychainThatWontAnswerIsntAnEmptyOne() throws {
        #expect(try Keychain.isThere(errSecSuccess))
        #expect(try !Keychain.isThere(errSecItemNotFound))
        for status in [errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed] {
            #expect(throws: Keychain.Refused.self) { try Keychain.isThere(status) }
        }
    }

    /// A like YouTube refused took back every other made since.
    @Test func aRefusedLikeLeavesTheOthers() async {
        let account = Account()
        await account.rate("a", .like) { _, _ in
            await account.rate("b", .like) { _, _ in }
            throw YTMError.http(status: 500, message: "")
        }
        #expect(account.likedIDs == ["b"])
        #expect(account.problem != nil)
    }

    // MARK: Autoplay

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
        #expect(player.queue.map(\.videoID) == ["a", "b"] && asked.withLock(\.self) == 2)
    }

    // MARK: Songs that won't play

    /// One song YouTube won't play stopped the whole queue.
    @Test func aSongYouTubeWontPlayIsPassedOver() async throws {
        let player = try await makePlayer(refused: ["b", "c"], error: YTMError.unplayable("removed"))
        player.play(["a", "b", "c", "d"].map(song))
        player.next()
        try await wait { player.current?.videoID == "d" && player.position > 0 }
        #expect(player.current?.videoID == "d" && player.isPlaying && player.lastError == nil)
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

    /// The account's History address comes after the song has begun, and the play is still told.
    @Test func aLateHistoryAddressIsUsed() async throws {
        let file = try await silence(seconds: 2), told = OSAllocatedUnfairLock(initialState: 0)
        let player = Player(resolve: { _ in
            var stream = ResolvedStream.local(file, duration: 2, loudnessDb: nil)
            stream.lateTracking = Task {
                try? await Task.sleep(for: .milliseconds(200))
                return PlaybackTracking(playback: file, watchtime: nil)
            }
            return stream
        }, report: { _, _ in told.withLock { $0 += 1 } })
        player.play([song("a")])
        try await wait { told.withLock(\.self) > 0 }
        #expect(told.withLock(\.self) == 1)
    }

    // MARK: The queue

    /// It was saved only at quit: a crash lost it.
    @Test func theQueueIsSavedAsItPlays() throws {
        let database = try AppDatabase()
        let player = Player(resolve: { _ in throw CancellationError() })
        let saver = QueueSaver(player: player, database: database)
        player.play(["a", "b"].map(song), from: "Liked Songs")
        saver.save()
        #expect(try database.savedQueue()?.items.map(\.videoID) == ["a", "b"])
        player.start(1, at: 42)
        saver.save()
        let saved = try #require(try database.savedQueue())
        #expect(saved.index == 1 && saved.position == 42 && saved.source == "Liked Songs" && saved.items.count == 2)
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
