import AppKit
import Testing
import YTMKit
@testable import TestSupport
@testable import ytms

/// What people do, by clicking the window's own controls.
extension WindowTests {
    @Test func theSidebarGoesEverywhereAndBackComesBack() async throws {
        try await TestWindow.with(Self.small) { ytms in
            let pages = ["Explore", "Playlists", "Songs", "Liked Songs", "Albums", "Artists", "History", "Downloads"]
            for page in pages {
                try await ytms.press(page)
                #expect(try await ytms.title == page)
            }
            for page in pages.dropLast().reversed() {
                try await ytms.press("Back")
                #expect(try await ytms.title == page, "Back from the page after it")
            }
            try await ytms.press("Forward")
            #expect(try await ytms.title == "Playlists")
        }
    }

    @Test func aCardOpensItsPage() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.open("playlists")
            try await ytms.pageElements.control("Playlist 2").press()
            try await ytms.settle()
            #expect(FakeYouTube.asked.contains("browse VLPL2"))
            #expect(try await ytms.title == "The Hits: '70s")
            try await ytms.press("Back")
            #expect(try await ytms.title == "Playlists")
        }
    }

    /// Replies coming in crashed ytms 0.0.26: the thread was read while it was being changed.
    @Test func aCommentsRepliesOpenUnderIt() async throws {
        try await TestWindow.with(Self.small, signedIn: false) { _ in   // as the comments were recorded
            let comment = try #require(try await ytm.comments("comments").comments.first)
            let comments = SongComments()
            await comments.toggleReplies(comment)
            let thread = try #require(comments.threads[comment.id])
            #expect(thread.replies.map(\.author) == ["@listener1", "@listener2"])
            #expect(thread.continuation != nil && !thread.isLoading)
            await comments.moreReplies(comment.id)
            #expect(comments.threads[comment.id]?.replies == thread.replies, "the same two again are listed once")
        }
    }

    /// The button said the Top 10 was downloaded when none of it was.
    @Test func aTop10ThatFailedCanBeAskedForAgain() async throws {
        try await TestWindow.with(Self.small) { ytms in   // its download folder isn't there
            try await ytms.open("UC1")
            try await ytms.press("Download Top 10")
            _ = try await ytms.pageElements.control("Download Top 10")
            try await ytms.open("downloads")
            _ = try await ytms.pageElements.control("Queen — Top 10")
        }
    }

    /// The pick reaches the page at once (with a dot in the setting's name, it didn't).
    @Test func sortingPlaylistsOrdersTheCovers() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.open("playlists")
            @MainActor func covers() async throws -> [String] {
                try await ytms.pageElements.all.map { $0.label }.filter { $0.hasPrefix("Playlist ") }
            }
            let listed = try await covers()
            #expect(listed.count == 6)
            UserDefaults.standard.set("Z to A", forKey: "playlistsOrder")
            try await ytms.settle()
            #expect(try await covers() == listed.reversed())
        }
    }

    /// In the order picked last time, all of them come, however many pages they're on. (The pick itself is macOS's menu,
    /// which a test can't open.)
    @Test(arguments: ["albums", "artists"]) func theLibraryOpensInTheOrderPicked(page: String) async throws {
        var library = Self.small
        library.pageSize = 2
        try await TestWindow.with(library) { ytms in
            let name = page == "albums" ? "Album " : "Artist "
            @MainActor func cards() async throws -> [String] {
                try await ytms.open(page)
                return try await ytms.pageElements.all.filter { $0.role == "Button" && $0.label.hasPrefix(name) }.map { $0.label }
            }
            let saved = try await cards()
            #expect(saved.count == (page == "albums" ? library.albums : library.artists).count)
            try await ytms.open("downloads")
            let section: LibrarySection = page == "albums" ? .albums : .artists
            UserDefaults.standard.set("Z to A", forKey: "librarySort." + section.rawValue)
            #expect(try await cards() == saved.reversed())
        }
    }

    /// What a save did, with its Undo, is said over Now Playing too.
    @Test func undoIsThereInNowPlaying() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.press("Song 1", on: "songs")
            try await ytms.press("Open Now Playing")
            let song = try #require(ytms.player.current)
            ytms.account.saver.show(PlaylistChange(kind: .added, songs: [song], playlist: "Playlist 1"))
            _ = try await ytms.elements.control("Undo")
            #expect(try await !ytms.elements.all.contains { $0.label == "Liked Songs" }, "the sidebar is behind it")
        }
    }

    @Test func clickingASongPlaysTheListFromThere() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.press("Song 2", on: "songs")
            #expect(ytms.player.current?.videoID == "song2")
            #expect(ytms.player.queue.map(\.videoID) == ["song1", "song2", "song3", "song4", "song5"])
            try await ytms.press("Next")
            #expect(ytms.player.current?.videoID == "song3")
            _ = try await ytms.elements.control("Song 3, Artist 1")   // the bar says what's playing
            try await ytms.ask(["upNext": true])
            let upNext = try await ytms.elements.all.map { $0.label }
            #expect(upNext.contains { $0.hasPrefix("Song 5") })
        }
    }

    /// A song's artist and album open their pages once the pointer has been on its row. The row that scrolls away under it
    /// isn't still marked when it comes back.
    @Test func aRowsNamesOpenTheirPages() async throws {
        var library = Self.library(of: 200)
        library.liked = library.songs.map { song in
            var song = song
            song.links = true
            return song
        }
        try await TestWindow.with(library) { ytms in
            @MainActor func shown(_ role: String, _ name: String = "") async throws -> [Element] {
                try await ytms.pageElements.all.filter { $0.role == role && $0.label.hasPrefix(name) }
            }
            try await ytms.open("liked")
            #expect(try await shown("Button", "Artist ").isEmpty, "only text, for speed")
            let menus = try await shown("MenuButton").count
            try await ytms.point(at: ytms.pageElements.control("Song 2"))
            #expect(try await shown("Button", "Artist ").map { $0.label } == ["Artist 2"])
            #expect(try await shown("MenuButton").count == menus + 1, "the row's …")

            let page = try #require(ytms.page)
            try await ytms.scroll(page, to: 1)
            try await ytms.point(at: nil)
            try await ytms.scroll(page, to: 0)
            #expect(try await shown("MenuButton").count == menus)

            try await ytms.press("Artist 2")
            #expect(FakeYouTube.asked.contains("browse UCArtist 2"))
            try await ytms.open("liked")
            try await ytms.point(at: ytms.pageElements.control("Song 3"))
            try await ytms.press("Album")
            #expect(FakeYouTube.asked.contains("browse MPREb_Album"))
        }
    }

    /// Each click goes on to the next: off, all, one, off. In the bar and in Now Playing, which say so.
    @Test func repeatGoesRoundItsThreeStates() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.press("Song 1", on: "songs")
            for nowPlaying in [false, true] {
                if nowPlaying { try await ytms.press("Open Now Playing") }
                #expect(try await ytms.elements.control("Repeat").value == "Off")
                for repeats in [Repeat.all, .one, .off] {
                    try await ytms.press("Repeat")
                    #expect(ytms.player.repeats == repeats)
                    #expect(try await ytms.elements.control("Repeat").value == repeats.name)
                }
            }
        }
    }

    @Test func likeFillsAtOnceAndReachesYouTube() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.press("Song 1", on: "songs")   // not among the liked ones
            #expect(!ytms.account.likedIDs.contains("song1"))
            try await ytms.press("Like")
            #expect(ytms.account.likedIDs.contains("song1"))
            #expect(FakeYouTube.asked.contains("like/like song1"))
            try await ytms.press("Remove from Liked Songs")
            #expect(!ytms.account.likedIDs.contains("song1"))
        }
    }

    /// A playlist YouTube Music lists on two pages shows once: twice, it left a blank row.
    @Test func aPlaylistListedTwiceShowsOnce() async throws {
        var library = Self.small
        library.playlists.append(library.playlists[0])
        library.pageSize = 3
        try await TestWindow.with(library) { ytms in
            let rows = try await ytms.elements.all.filter { $0.role == "Button" && $0.label == "Playlist 1" }
            #expect(rows.count == 1)
            #expect(ytms.account.playlists.count == 6)
        }
    }

    /// A page opens with what it had last time and loads it again behind it. Scrolled down by then, it stays there.
    @Test(arguments: libraryPages) func reloadingKeepsThePlace(page: String) async throws {
        var library = Self.library(of: 300)
        library.pageSize = 50
        try await TestWindow.with(library) { ytms in
            try await ytms.open(page)
            try await ytms.open("downloads")
            NotificationCenter.default.post(name: .devUI, object: nil, userInfo: ["page": page])
            ytms.window.layoutIfNeeded()
            let view = try #require(ytms.page)
            try await unlessStuck("\(page) shows what it had") {
                while (view.documentView?.frame.height ?? 0) < 3000 {
                    try await Task.sleep(for: .milliseconds(1))
                    ytms.window.layoutIfNeeded()
                }
            }
            try await ytms.scroll(view, to: 0.8)
            let hidden = (view.documentView?.frame.height ?? 0) - view.contentView.bounds.height
            #expect(view.contentView.bounds.minY > hidden * 0.7, "it jumped up")
        }
    }
}
