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

    /// Each of a song's artists, and its album, open their page. With Keyboard navigation on they're links from the start.
    @Test func aRowsNamesOpenTheirPages() async throws {
        try await TestWindow.with(Self.duets, tabsEverywhere: true) { ytms in
            for (name, page) in [("Artist 2", "UCArtist 2"), ("Guest 2", "UCGuest 2"), ("Album", "MPREb_Album")] {
                try await ytms.press(name, on: "liked")
                #expect(FakeYouTube.asked.contains("browse " + page))
            }
        }
    }

    /// The row under the pointer has its "…", and its names are links; one that scrolled away under it isn't still marked
    /// when it comes back.
    @Test(.enabled("this macOS doesn't hear the pretend pointer") { await PretendPointer.isHeard() },
          arguments: [false, true]) func aRowPointedAtShowsWhatItOffers(tabsEverywhere: Bool) async throws {
        try await TestWindow.with(Self.duets, tabsEverywhere: tabsEverywhere) { ytms in
            @MainActor func shown(_ role: String, _ name: String = "") async throws -> [String] {
                try await ytms.pageElements.all.filter { $0.role == role && $0.label.hasPrefix(name) }.map { $0.label }
            }
            try await ytms.open("liked")
            let links = try await shown("Button", "Artist "), menus = try await shown("MenuButton").count
            #expect(links.isEmpty == !tabsEverywhere, "without it only text, for speed")
            try await ytms.point(at: ytms.pageElements.control("Song 2"))
            #expect(try await shown("Button", "Artist ") == (tabsEverywhere ? links : ["Artist 2"]),
                    "\(ytms.pointerNews)")
            #expect(try await shown("Button", "Guest ").contains("Guest 2"))
            #expect(try await shown("MenuButton").count == menus + 1, "the row's …")

            let page = try #require(ytms.page)
            try await ytms.scroll(page, to: 1)
            try await ytms.point(at: nil)
            try await ytms.scroll(page, to: 0)
            #expect(try await shown("MenuButton").count == menus)
            try await ytms.press("Guest 2")
            #expect(FakeYouTube.asked.contains("browse UCGuest 2"))
        }
    }

    /// 200 liked songs of two artists each, "Artist 2, Guest 2", every name with a page.
    private static let duets: FakeYouTube.Library = {
        var made = library(of: 200)
        made.liked = made.songs.enumerated().map { n, song in
            var song = song
            (song.artist, song.links) = ("Artist \(n + 1), Guest \(n + 1)", true)
            return song
        }
        return made
    }()

    /// In the narrowest window, Up Next open, the choices on Search and Downloads held the bar wider than the window.
    @Test func theBarFitsTheNarrowestWindow() async throws {
        try await TestWindow.with(Self.small, size: NSSize(width: 980, height: 700)) { ytms in
            try await ytms.ask(["upNext": true])
            for page in ["downloads", "search"] {
                if page == "search" { try await ytms.ask(["query": "queen"]) } else { try await ytms.open(page) }
                let account = try await ytms.elements.control("Account")
                #expect(ytms.window.frame.maxX - account.frame.maxX == 16, "\(page)")
            }
        }
    }

    /// There, an artist's Top songs were squeezed to a letter a line beside the latest video, and the head's buttons
    /// made the page wider than its room: its top and its end were out of reach.
    @Test func anArtistFitsTheNarrowestWindow() async throws {
        try await TestWindow.with(Self.small, size: NSSize(width: 980, height: 700)) { ytms in
            try await ytms.ask(["upNext": true])
            try await ytms.open("UC1")
            let page = try #require(ytms.page), elements = try await ytms.pageElements
            let songs = try #require(elements.all.first { $0.label == "Top songs" })
            #expect(songs.frame.height < 30, "on one line")
            #expect(try elements.control("Radio").frame.maxX <= elements.control("See all").frame.maxX)
            let height = page.documentView?.frame.height
            try await ytms.resize(NSSize(width: 980, height: 3400))   // as tall as it really is, with room for all of it
            #expect(page.documentView?.frame.height == height)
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
