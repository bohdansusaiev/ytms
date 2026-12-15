import Testing
@testable import YTMKit
@testable import ytms

/// An artist's page: Videos first under Top songs; a channel's: Videos after its Latest episodes, which are neither
/// its Videos nor Top songs.
struct ArtistSectionsTests {
    private func shelf(_ title: String, _ items: [ShelfItem]) -> Shelf { Shelf(title: title, items: items) }

    private func track(_ id: String, video: Bool = false, note: String? = nil) -> ShelfItem {
        var t = Track(videoID: id, title: id, artists: [], album: nil, duration: nil, thumbnails: [], isExplicit: false,
                      isVideo: video)
        t.note = note
        return .track(t)
    }

    private func page(_ shelves: [Shelf], channel: Bool) -> ArtistPage {
        ArtistPage(name: "A", banner: [], portrait: [], shelves: shelves, songsPlaylist: nil, radio: nil, audience: nil,
                   channelID: nil, subscribers: nil, isSubscribed: false, bio: nil, views: nil, isChannel: channel)
    }

    private let album = ShelfItem.album(AlbumCard(browseID: "MPREb", title: "Home", subtitle: "Album", artists: [],
                                                  thumbnails: [], isExplicit: false))

    @Test func artistVideosComeFirstUnderTopSongs() {
        let artist = page([shelf("Top songs", [track("s")]), shelf("Albums", [album]),
                           shelf("Videos", [track("v", video: true)])], channel: false)
        #expect(artist.topSongs?.map(\.videoID) == ["s"])
        #expect(artist.sections.map(\.title) == ["Videos", "Albums"])
    }

    @Test func channelVideosComeAfterItsEpisodes() {
        let channel = page([shelf("Latest episodes", [track("e", video: true, note: "11K views • Nov 26")]),
                            shelf("Podcasts", [album]), shelf("Videos", [track("v", video: true)]),
                            shelf("Playlists", [album])], channel: true)
        #expect(channel.topSongs == nil)
        #expect(channel.videos?.title == "Videos", "not its episodes")
        #expect(channel.sections.map(\.title) == ["Latest episodes", "Videos", "Podcasts", "Playlists"])
    }

    /// As YouTube Music: a channel's Videos (links without a list) play one at a time with their radio; an artist's,
    /// with a playlist of them all, play as that list.
    @Test func videosWithoutAListPlayAlone() {
        let channel = shelf("Videos", [track("v", video: true)])
        let artist = Shelf(title: "Videos", items: [track("v", video: true)],
                           seeAll: SeeAll(browseID: "VLOLAK5uy_videos", params: nil))
        #expect(channel.playsAlone)
        #expect(!artist.playsAlone)
    }

    /// Only an artist's albums and singles page is loaded by See all in place: not a playlist of everything, which
    /// opens, nor Home's, Explore's and an artist's other pages.
    @Test func seeAllLoadsOnlyAnArtistsDiscography() {
        func shelf(_ id: String) -> Shelf {
            Shelf(title: "Albums", items: [album], seeAll: SeeAll(browseID: id, params: "p"))
        }
        #expect(shelf("MPADUCartist").discography == SeeAll(browseID: "MPADUCartist", params: "p"))
        for id in ["VLOLAK5uy_videos", "UCartist", "MPLAUCartist", "FEmusic_new_releases_albums"] {
            #expect(shelf(id).discography == nil)
        }
        #expect(Shelf(title: "Albums", items: [album]).discography == nil)
    }

    @Test func aChannelWithOnlyVideosLeadsWithThem() {
        let channel = page([shelf("Videos", [track("v", video: true)])], channel: true)
        #expect(channel.sections.map(\.title) == ["Videos"])
    }
}
