import Foundation
import Testing
@testable import YTMKit
@testable import ytms

/// Most liked: the counts and their file, and the order, which changes once, when every count is in.
@MainActor struct LikeCountTests {
    private let url = URL.temporaryDirectory.appending(path: "ytms-likes-\(UUID().uuidString)/like-counts.json")

    private func track(_ id: String) -> Track {
        var track = Track(videoID: id, title: "Song \(id)", artists: [], album: nil, duration: nil,
                          thumbnails: [], isExplicit: false)
        track.setVideoID = "e\(id)"
        return track
    }

    /// The account's own playlist of those songs, with `counts` saved already.
    private func own(_ ids: [String], counts: [String: Int?] = [:]) throws -> (PlaylistSongs, Account) {
        try LikeCountCache(entries: counts.mapValues { .init(count: $0, fetchedAt: .now) }).write(to: url)
        let songs = PlaylistSongs(likeCacheURL: url), account = Account()
        show(ids, in: songs, account)
        return (songs, account)
    }

    private func show(_ ids: [String], in songs: PlaylistSongs, _ account: Account) {
        var page = CollectionPage(title: "Night Drive", subtitle: "", artists: [], summary: nil, thumbnails: [],
                                  isAlbum: false, tracks: [], continuation: nil)
        page.isEditable = true
        songs.show(ids.map(track), of: page, browseID: "VLPLnight", account: account, complete: true)
    }

    @Test func aCountIsGoodForADay() throws {
        var cache = LikeCountCache()
        cache.entries["fresh"] = .init(count: 12, fetchedAt: .now.addingTimeInterval(-3600))
        cache.entries["hidden"] = .init(count: nil, fetchedAt: .now)
        cache.entries["old"] = .init(count: 99, fetchedAt: .now.addingTimeInterval(-LikeCountCache.ttl - 60))
        try cache.write(to: url)
        #expect(Set(LikeCountCache.read(from: url).entries.keys) == ["fresh", "hidden"])
        try Data("not json".utf8).write(to: url)
        #expect(LikeCountCache.read(from: url).entries.isEmpty)
    }

    @Test func knownCountsSortAtOnce() throws {
        let (songs, account) = try own(["a", "b", "c", "d"], counts: ["a": nil, "b": 5, "c": 50, "d": nil])
        #expect(songs.likeCache.entries.isEmpty, "the file waits until Most liked is picked")
        songs.sortChoice = .mostLiked
        #expect(songs.displayedTracks.map(\.videoID) == ["c", "b", "a", "d"], "no count: last, in the page's order")
        show(["d", "a", "b"], in: songs, account)
        #expect(songs.displayedTracks.map(\.videoID) == ["b", "d", "a"])
        songs.sortChoice = .server(nil)
        #expect(songs.displayedTracks.map(\.videoID) == ["d", "a", "b"])
    }

    @Test func noRowMovesUntilEveryCountIsIn() async throws {
        let (songs, account) = try own(["a", "b", "c", "d"], counts: ["b": 5])
        songs.sortChoice = .mostLiked
        #expect(songs.displayedTracks.map(\.videoID) == ["a", "b", "c", "d"])
        let (asked, ask) = AsyncStream.makeStream(of: (String, CheckedContinuation<Int?, Never>).self)
        let counting = Task {
            await songs.loadLikes { id in
                let count = await withCheckedContinuation { ask.yield((id, $0)) }
                return count.map(YTMClient.LikeLookup.count) ?? .unavailable
            }
        }
        var answered = 0
        for await (id, answer) in asked {
            #expect(songs.displayedTracks.map(\.videoID) == ["a", "b", "c", "d"])
            #expect(songs.likesStatus?.hasSuffix("of 4") == true)
            answer.resume(returning: ["a": 1, "c": nil, "d": 50][id] ?? nil)
            answered += 1
            if answered == 3 { break }
        }
        await counting.value
        #expect(songs.displayedTracks.map(\.videoID) == ["d", "b", "a", "c"])
        #expect(songs.likesStatus == nil)
        #expect(LikeCountCache.read(from: url).entries.count == 4)
        withExtendedLifetime(account) {}
    }

    /// Undo puts songs back in the playlist's own order, whatever order is on show.
    @Test func undoWorksUnderMostLiked() throws {
        let (songs, account) = try own(["a", "b"], counts: ["a": 1, "b": 2]), undo = UndoManager()
        account.saver.undoManager = undo
        songs.moveToTop([track("b")])
        #expect(songs.tracks.map(\.videoID) == ["b", "a"])
        songs.sortChoice = .mostLiked
        #expect(!songs.canMove)
        undo.undo()
        #expect(songs.tracks.map(\.videoID) == ["a", "b"])
        #expect(songs.displayedTracks.map(\.videoID) == ["b", "a"])
    }

    @Test func oneThatFailsIsTriedAgainAndNotSaved() async throws {
        let (songs, account) = try own(["a", "b"])
        songs.sortChoice = .mostLiked
        await songs.loadLikes { id in
            if id == "a" { throw URLError(.notConnectedToInternet) }
            return .count(7)
        }
        #expect(songs.displayedTracks.map(\.videoID) == ["b", "a"])
        #expect(songs.likesStatus == "Some likes couldn’t be counted")
        #expect(LikeCountCache.read(from: url).entries.mapValues(\.count) == ["b": 7])
        await songs.loadLikes { _ in .count(9) }
        #expect(songs.displayedTracks.map(\.videoID) == ["a", "b"])
        #expect(songs.likesStatus == nil)
        withExtendedLifetime(account) {}
    }

    @Test func whatAnAnswerSays() {
        func answer(_ count: JSON?, id: String = "v") -> JSON {
            var response: [String: JSON] = ["videoDetails": ["videoId": .string(id)]]
            if let count { response["microformat"] = ["playerMicroformatRenderer": ["likeCount": count]] }
            return .object(response)
        }
        #expect(YTMClient.likeLookup(in: answer("42"), "v") == .count(42))
        #expect(YTMClient.likeLookup(in: answer(nil), "v") == .unavailable)
        #expect(YTMClient.likeLookup(in: answer("-1"), "v") == .unavailable)
        #expect(YTMClient.likeLookup(in: answer("7", id: "other"), "v") == .unavailable)
        #expect(YTMClient.likeLookup(in: ["playabilityStatus": ["status": "ERROR"]], "v") == .unavailable)
        #expect(YTMClient.likeLookup(in: ["playabilityStatus": ["status": "LOGIN_REQUIRED"]], "v") == .failed)
    }
}
