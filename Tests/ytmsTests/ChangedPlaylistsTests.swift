import Foundation
import Testing
import YTMKit
@testable import ytms

@MainActor struct ChangedPlaylistsTests {
    private func card(_ id: String, songs: Int = 10) -> PlaylistCard {
        PlaylistCard(browseID: "VL" + id, title: id, subtitle: "Owner One • \(songs) songs", thumbnails: [],
                     isEditable: true)
    }

    /// The playlist a song went in or out of is first at once, the last one changed above the one before it.
    @Test func changedOnesGoFirst() {
        let lists = ["a", "b", "c", "d"].map { card($0) }
        var changed = ChangedPlaylists(listedByChange: true)
        changed.changed("VLc")
        changed.changed("VLd")
        changed.changed("VLc")
        changed.changed("VLgone")
        #expect(changed.first(in: lists).map(\.title) == ["c", "d", "a", "b"])
    }

    /// A list read just after can be behind; a minute on, YouTube Music's order is right.
    @Test func forAMinute() {
        let lists = ["a", "b"].map { card($0) }, now = Date.now
        var changed = ChangedPlaylists(listedByChange: true)
        changed.changed("VLb", at: now)
        #expect(changed.first(in: lists, at: now + 59).map(\.title) == ["b", "a"])
        #expect(changed.first(in: lists, at: now + 61) == lists)
    }

    /// Listed A to Z on YouTube Music: nothing moves.
    @Test func listedByNameStaysSo() {
        let lists = ["a", "b"].map { card($0) }
        var changed = ChangedPlaylists()
        changed.changed("VLb")
        #expect(changed.first(in: lists) == lists)
    }

    /// Read again, the count has the song added here in it: it isn't added twice. Until it does, it still is.
    @Test func countsOnce() {
        let account = Account(), saver = account.saver, before = card("a", songs: 10)
        saver.put([QueueItem(videoID: "v1", title: "One", artist: "Marsh")], backInto: before)
        #expect(saver.songCount(of: before) == 11)
        saver.listed([before], after: [before])
        #expect(saver.songCount(of: before) == 11, "YouTube Music is behind")
        let now = card("a", songs: 11)
        saver.listed([now], after: [before])
        #expect(saver.songCount(of: now) == 11)
    }
}
