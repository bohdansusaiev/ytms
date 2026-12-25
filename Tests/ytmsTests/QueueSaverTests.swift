import Testing
@testable import YTMKit
@testable import ytms

/// What's playing is saved as it plays, not only at quit.
@MainActor
struct QueueSaverTests {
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
}

private func song(_ id: String) -> QueueItem { QueueItem(videoID: id, title: id, artist: "") }
