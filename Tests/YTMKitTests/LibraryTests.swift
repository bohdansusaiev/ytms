import Foundation
import Testing
@testable import YTMKit

/// The signed-in library pages, against real responses scrubbed of the account's library: names,
/// ids and pictures replaced, lists cut to a few items.
@Suite struct LibraryParsing {
    @Test func albums() throws {
        let page = Pages.library(try fixture("library_albums"))
        #expect(page.sorts.map(\.title) == ["Recently saved", "A to Z", "Z to A"])
        #expect(page.sort?.title == "Recently saved")
        #expect(page.sorts[1].token == "4qmFsgIoEhRGRW11c2ljX2xpa2VkX2FsYnVtcxoQZ2dNR0tnUUlBUkFBb0FZQg%3D%3D")
        #expect(page.continuation == nil)
        #expect(page.items.count == 3)
        guard case .album(let album) = page.items.first else { Issue.record("not an album"); return }
        #expect(album.browseID == "MPREb_fixture1")
        #expect(album.title == "Album One")
        #expect(album.subtitle == "Artist One · 2001", "the kind goes; the rest is joined as the Library shows it")
        #expect(album.artists == [BrowseLink(name: "Artist One", browseID: "UCfixture1")])
        #expect(!album.thumbnails.isEmpty)
    }

    /// A Sort by choice's reload: the page again, as a `sectionListContinuation`, in its new order.
    @Test func sorted() throws {
        let page = Pages.library(try fixture("library_albums_sorted"))
        #expect(page.sort?.title == "A to Z")
        #expect(page.sorts.count == 3)
        #expect(page.items.map(\.albumTitle) == ["Album One", "Album Two"])
    }

    @Test func artists() throws {
        let page = Pages.library(try fixture("library_artists"))
        #expect(page.sorts.map(\.title) == ["Recently saved", "A to Z", "Z to A", "Most songs"])
        #expect(page.sort?.title == "Most songs")
        #expect(page.continuation == "SCRUBBED_CONTINUATION_TOKEN")
        #expect(page.items.count == 3)
        guard case .artist(let artist) = page.items.first else { Issue.record("not an artist"); return }
        #expect(artist.browseID == "UCfixture1", "the library's page of them (MPLAUC…) gives way to theirs")
        #expect(artist.name == "Artist One")
        #expect(artist.subtitle == "10 songs")
        #expect(!artist.thumbnails.isEmpty)

        let more = Pages.library(try fixture("library_artists_continuation"))
        #expect(more.items.count == 2)
        #expect(more.sorts.isEmpty)
        #expect(more.continuation == "SCRUBBED_CONTINUATION_TOKEN")
    }

    @Test func playlists() throws {
        let page = Pages.library(try fixture("library_playlists"))
        let ids = page.items.compactMap { item -> String? in if case .playlist(let p) = item { p.browseID } else { nil } }
        #expect(ids == ["VLLM", "VLPLfixture1", "VLPLfixture2"], "New playlist opens no page: skipped")
        #expect(page.continuation == "SCRUBBED_CONTINUATION_TOKEN")
        guard case .playlist(let mine) = page.items[1] else { Issue.record("not a playlist"); return }
        #expect(mine.title == "Playlist One")
        #expect(mine.subtitle == "Owner One • 10 songs")

        let more = Pages.library(try fixture("library_playlists_continuation"))
        #expect(more.items.count == 2)
        #expect(more.continuation == "SCRUBBED_CONTINUATION_TOKEN")

        let twice = Pages.playlistCards(page.items + [page.items[1]])
        #expect(twice.map(\.browseID) == ids, "one that comes on two pages is listed once, where it came first")
    }
}

private extension ShelfItem {
    var albumTitle: String? { if case .album(let a) = self { a.title } else { nil } }
}

extension LibraryParsing {
    @Test func checkedSections() throws {
        let artists = try fixture("library_artists")
        #expect(try Pages.checkedLibrary(artists, section: .subscriptions).items.count == 3)
        #expect(try Pages.checkedLibrary(fixture("library_playlists"), section: .playlists).items.count == 3)
        #expect(throws: YTMError.self) { try Pages.checkedLibrary(artists, section: .songs) }
        #expect(throws: YTMError.self) { try Pages.checkedLibrary(.null, section: .songs) }
    }

    @Test func wrappedSongs() throws {
        // Exercise a recorded song shelf in the library's item-section envelope.
        let shelf = try #require(try fixture("search_songs").first("musicShelfRenderer"))
        let block = JSON.object(["musicShelfRenderer": shelf])
        let wrapper = JSON.object(["itemSectionRenderer": .object(["contents": .array([block])])])
        let page = JSON.object(["continuationContents": .object(["sectionListContinuation": .object([
            "contents": .array([wrapper])
        ])])])
        let songs = try Pages.checkedLibrary(page, section: .songs)
        #expect(!songs.items.isEmpty)
        #expect(songs.continuation != nil)
    }

    @Test func appendContinuationAndEmptyLibrary() throws {
        let playlistCard = try #require(try fixture("library_playlists").first("gridRenderer")?["items"].array.last)
        let appended = JSON.object(["onResponseReceivedActions": .array([
            .object(["appendContinuationItemsAction": .object(["continuationItems": .array([playlistCard])])])
        ])])
        let more = try Pages.checkedLibrary(appended, section: .playlists)
        #expect(more.items.count == 1)

        let empty = JSON.object(["contents": .object(["singleColumnBrowseResultsRenderer": .object([
            "tabs": .array([.object(["tabRenderer": .object(["content": .object([
                "sectionListRenderer": .object(["contents": .array([])])
            ])])])])
        ])])])
        let emptyPage = try Pages.checkedLibrary(empty, section: .playlists)
        #expect(emptyPage.items.isEmpty)
    }

    @Test func songLibraryTokens() {
        let menuItem: JSON = .object(["toggleMenuServiceItemRenderer": .object([
            "defaultIcon": .object(["iconType": .string("BOOKMARK_BORDER")]),
            "defaultServiceEndpoint": .object(["feedbackEndpoint": .object(["feedbackToken": .string("ADD_TOKEN")])]),
            "toggledIcon": .object(["iconType": .string("BOOKMARK")]),
            "toggledServiceEndpoint": .object(["feedbackEndpoint": .object(["feedbackToken": .string("REM_TOKEN")])]),
        ])])
        let video: JSON = .object([
            "videoId": .string("vid123"),
            "menu": .object(["menuRenderer": .object(["items": .array([menuItem])])]),
        ])
        let wrapped: JSON = .object(["playlistPanelVideoWrapperRenderer": .object([
            "primaryRenderer": .object(["playlistPanelVideoRenderer": video])
        ])])
        let response: JSON = .object(["contents": .object(["singleColumnMusicWatchNextResultsRenderer": .object([
            "tabbedRenderer": .object(["watchNextTabbedResultsRenderer": .object([
                "tabs": .array([.object(["tabRenderer": .object(["content": .object([
                    "musicQueueRenderer": .object(["content": .object([
                        "playlistPanelRenderer": .object(["contents": .array([wrapped])])
                    ])])
                ])])])])
            ])])
        ])])])
        #expect(Pages.songLibraryToken(response, videoID: "vid123", add: true) == "ADD_TOKEN")
        #expect(Pages.songLibraryToken(response, videoID: "vid123", add: false) == "REM_TOKEN")
        #expect(Pages.songLibraryToken(response, videoID: "its video", add: true) == "ADD_TOKEN")
        #expect(Pages.songLibraryToken(["contents": "nope"], videoID: "vid123", add: true) == nil)
    }
}
