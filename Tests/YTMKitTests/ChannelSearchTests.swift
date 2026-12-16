import Testing
@testable import YTMKit

/// The channel a search names, which YouTube Music's search leaves out: read from the links on the videos it finds.
struct ChannelSearchTests {
    private let id = "UCbDgBFAketcO26wz-pR6OKA"
    private let channel = ArtistCard(browseID: "UCbDgBFAketcO26wz-pR6OKA", name: "Anjunadeep",
                                     subtitle: "Channel • 1.13M subscribers", thumbnails: [])
    private let album = ShelfItem.album(AlbumCard(browseID: "MPREb", title: "Anjunadeep The Yearbook 2025",
                                                  subtitle: "Album", artists: [], thumbnails: [], isExplicit: false))

    /// Three of the five videos are Anjunadeep's.
    @Test func theChannelMostVideosAreBy() throws {
        let videos = try fixture("search_videos")
        for query in ["anjunadeep", "ANJUNA ", "Anjunadéep"] {
            #expect(Pages.channel(named: query, in: videos) == id, "\(query)")
        }
        #expect(Pages.channel(named: "anjunadeep edition", in: videos) == nil, "not its name")
        #expect(Pages.channel(named: "above", in: videos) == nil, "two videos of a channel's aren't enough")
        #expect(Pages.channel(named: "anjunadeep", in: .null) == nil)
    }

    @Test func itLeadsWhereItsWholeNameWasSearched() {
        let found = SearchResults(topResult: album, sections: [Shelf(title: nil, items: [])], continuation: nil)
        let named = found.adding(channel, searched: "anjunadeep ", filtered: false)
        #expect(named.topResult == .artist(channel))
        #expect(named.sections.flatMap(\.items) == [album], "the top result it took the place of isn't lost")

        let partly = found.adding(channel, searched: "anjuna", filtered: false)
        #expect(partly.topResult == album)
        #expect(partly.sections.flatMap(\.items) == [.artist(channel)])
    }

    /// Among Artists there's no top result; and an artist of the same name stays first.
    @Test func itTakesNoOneElsesPlace() {
        let artists = SearchResults(topResult: nil, sections: [], continuation: "more")
            .adding(channel, searched: "anjunadeep", filtered: true)
        #expect(artists.topResult == nil)
        #expect(artists.sections.flatMap(\.items) == [.artist(channel)])
        #expect(artists.continuation == "more")

        let artist = ShelfItem.artist(ArtistCard(browseID: "UCartist", name: "Anjunadeep", subtitle: "Artist",
                                                 thumbnails: []))
        let found = SearchResults(topResult: artist, sections: [], continuation: nil)
            .adding(channel, searched: "anjunadeep", filtered: false)
        #expect(found.topResult == artist)
        #expect(found.sections.flatMap(\.items) == [.artist(channel)])
    }
}
