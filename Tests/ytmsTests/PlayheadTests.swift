import AVFoundation
import Testing
import YTMKit
@testable import ytms

/// The playhead's time and length are the current song's. Plays silent files made here.
@MainActor @Suite(.serialized)
struct PlayheadTests {
    /// A length of 1e300 seconds crashed the app.
    @Test func aTimeThatMakesNoSense() {
        #expect([.nan, .infinity, -1, 1e300, 83, 26100].map(timeText) == ["0:00", "0:00", "0:00", "0:00", "1:23", "7:15:00"])
    }

    /// A song changed while a seek is still landing: its player goes without saying the seek is done, which left
    /// the clock ignored, so every later song showed the old one's time and length.
    @Test func seekLeftBehindDoesNotStopTheClock() async throws {
        let file = try silence(seconds: 20)
        defer { try? FileManager.default.removeItem(at: file) }
        let player = makePlayer(file)
        for _ in 0..<20 {
            player.play([song("a", 999)])
            try await Task.sleep(for: .milliseconds(60))
            player.seek(to: 15)
        }
        player.play([song("b", 999)])
        // The queue says 999 s; only the clock's tick puts the file's own 20 s.
        try await wait { player.duration == 20 }
        #expect(player.duration == 20, "the clock is ignored: still \(player.position) of \(player.duration)")
        player.togglePlay()
    }

    /// Next shows the new song's own time and length at once, not the last one's until its first tick.
    @Test func nextShowsItsOwnTimeAtOnce() async throws {
        let file = try silence(seconds: 20)
        defer { try? FileManager.default.removeItem(at: file) }
        let player = makePlayer(file)
        player.play([song("a", 999), song("b", 777)])
        try await wait { player.duration == 20 && player.decks.allSatisfy { $0.currentItem != nil } }   // b is ready
        player.togglePlay()
        player.seek(to: 15)
        player.next()
        #expect(player.current?.videoID == "b")
        #expect(player.position == 0)
        #expect(player.duration == 777)
    }

    /// Crossfade is out of the app for now: Next is a cut, whatever is saved.
    @Test func nothingFadesWhileCrossfadeIsNotOffered() async throws {
        let file = try silence(seconds: 20)
        defer { try? FileManager.default.removeItem(at: file) }
        let player = makePlayer(file)
        #expect(!player.offersCrossfade)
        player.play([song("a", 20), song("b", 20)])
        try await wait { player.position > 0.2 && player.decks.allSatisfy { $0.currentItem != nil } }
        #expect(!player.fadeSettings.enabled)
        player.next()
        #expect(player.current?.videoID == "b" && player.fade == nil)
        player.togglePlay()
    }

    /// With no window in view the clock is said once a second, not ten times, and is still right when it's asked.
    @Test func theClockIsSaidLessWhileNobodyLooks() async throws {
        let file = try silence(seconds: 20)
        defer { try? FileManager.default.removeItem(at: file) }
        let player = makePlayer(file)
        var said = [true: 0, false: 0]
        for seen in [true, false] {
            player.isSeen = { seen }
            player.play([song("a", 20)])
            try await wait { player.position > 0.3 }
            let watching = Task { await observeChanges { player.position } _: { _ in said[seen, default: 0] += 1 } }
            let from = player.position
            try await wait { player.position > from + 2 }
            watching.cancel()
            #expect(player.position - from < 2.5, "asked, it's right")
        }
        player.togglePlay()
        #expect(said[true, default: 0] >= 12)
        #expect((1...4).contains(said[false, default: 0]))
    }

    private func wait(for done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    }

    private func makePlayer(_ file: URL) -> Player {
        let player = Player(resolve: { _ in .local(file, duration: 20, loudnessDb: nil) })
        player.volume = 0
        return player
    }

    private func song(_ id: String, _ seconds: Double) -> QueueItem {
        var item = QueueItem(videoID: id, title: id, artist: "")
        item.duration = seconds
        return item
    }

    private func silence(seconds: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let count = AVAudioFrameCount(8000 * seconds)
        let samples = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        samples.frameLength = count
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: samples)
        return url
    }
}
