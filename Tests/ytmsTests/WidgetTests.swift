import Foundation
import Testing
import WidgetShared
@testable import ytms

/// What the desktop widgets are sent, and when it's worth sending again.
@MainActor
struct WidgetTests {
    @Test func showsTheSongAndTheFourAfterIt() {
        let player = Player(resolve: { _ in throw CancellationError() })
        player.volume = 0
        player.play((1...7).map { n in
            QueueItem(videoID: "v\(n)", title: "Song \(n)", artist: "Artist",
                      artworkURL: n == 2 ? nil : URL(string: "https://lh3.googleusercontent.com/\(n)=w120-h120"))
        }, startingAt: 1)
        let (snapshot, songs) = DesktopWidgets.state(player, Account())
        #expect(snapshot.song?.title == "Song 2" && snapshot.isPlaying)
        #expect(snapshot.song?.cover == nil, "no artwork, no cover to look for")
        #expect(snapshot.upNext.map(\.title) == ["Song 3", "Song 4", "Song 5", "Song 6"])
        #expect(snapshot.upNext[0].cover == "v3.jpg")
        #expect(snapshot.upNext[0].id == player.queue[2].id.uuidString, "what Up Next's button plays")
        #expect(snapshot.isLiked == nil, "signed out: no Like button")
        #expect(songs.map(\.videoID) == ["v1", "v2", "v3", "v4", "v5", "v6"], "the covers to save, the one before too")

        let idle = DesktopWidgets.state(Player(resolve: { _ in throw CancellationError() }), Account())
        #expect(idle.snapshot.song == nil && idle.songs.isEmpty, "Nothing playing")
    }

    @Test func reloadsForChangesButNotForTheClock() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let shown = WidgetSnapshot(song: .init(id: "1", title: "Song", artist: "Artist"), isPlaying: true,
                                   position: 10, duration: 200, date: start)
        var ticked = shown
        (ticked.position, ticked.date) = (11.5, start + 1.5)
        #expect(!ticked.needsReload(from: shown), "playback's own ticks")
        ticked.position = 60
        #expect(ticked.needsReload(from: shown), "a seek")
        var liked = shown
        liked.isLiked = true
        #expect(liked.needsReload(from: shown))
        var paused = shown
        paused.isPlaying = false
        #expect(paused.needsReload(from: shown))
        #expect(shown.needsReload(from: nil), "the first one")
        #expect(shown.position(at: start + 5) == 15 && paused.position(at: start + 5) == 10)
    }

    /// The widget's timeline: each Up Next song from when the one before ends, so it changes on time.
    @Test func upcomingSongsStartWhenTheOneBeforeEnds() {
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        let next = WidgetSnapshot.Song(id: "b", title: "B", artist: "", duration: 200, isLiked: true)
        let last = WidgetSnapshot.Song(id: "c", title: "C", artist: "", duration: nil)
        let playing = WidgetSnapshot(song: .init(id: "a", title: "A", artist: ""), isPlaying: true, position: 60,
                                     duration: 100, date: now, isLiked: false, upNext: [next, last])
        let entries = playing.upcoming()
        #expect(entries.map { $0.song?.id } == ["a", "b", "c"])
        #expect(entries[1].date == now.addingTimeInterval(40) && entries[1].position == 0 && entries[1].isLiked == true)
        #expect(entries[2].date == now.addingTimeInterval(240) && entries[2].upNext.isEmpty)
        var paused = playing
        paused.isPlaying = false
        #expect(paused.upcoming() == [paused])
        var repeating = playing
        repeating.repeatsSong = true
        let again = repeating.upcoming()
        #expect(again.allSatisfy { $0.song?.id == "a" && $0.upNext == [next, last] }, "Repeat One: the same song, from its start")
        #expect(again.map { $0.date.timeIntervalSince(now) } == [0, 40, 140, 240, 340] && again[1].position == 0)
    }
}
