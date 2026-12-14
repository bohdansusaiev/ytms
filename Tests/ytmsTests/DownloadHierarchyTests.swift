import Foundation
import Testing
import YTMKit
@testable import ytms

struct DownloadHierarchyTests {
    private func sampleIndex() -> DownloadIndex {
        let file = URL(filePath: "/tmp/song.m4a")
        var index = DownloadIndex()
        index.songs["s1"] = DownloadedSong(videoID: "s1", title: "A Walk", artist: "Tycho", album: "Dive",
                                           file: file, size: 4_000,
                                           artists: [BrowseLink(name: "Tycho", browseID: "UC_TYCHO")],
                                           albumID: "MPRE_DIVE")
        index.songs["s2"] = DownloadedSong(videoID: "s2", title: "Hours", artist: "Tycho", album: "Dive",
                                           file: file, size: 5_000,
                                           artists: [BrowseLink(name: "Tycho", browseID: "UC_TYCHO")],
                                           albumID: "MPRE_DIVE")
        index.songs["s3"] = DownloadedSong(videoID: "s3", title: "Awake", artist: "Tycho", album: "Awake",
                                           file: file, size: 3_000,
                                           artists: [BrowseLink(name: "Tycho", browseID: "UC_TYCHO")],
                                           albumID: "MPRE_AWAKE")
        index.songs["s4"] = DownloadedSong(videoID: "s4", title: "Cirrus", artist: "Bonobo", album: "The North Borders",
                                           file: file, size: 6_000,
                                           artists: [BrowseLink(name: "Bonobo", browseID: "UC_BONOBO")],
                                           albumID: "MPRE_TNB")
        index.items = [
            DownloadItem(id: "VL_DOPE", kind: .playlist, title: "Dope", subtitle: "Me", videoIDs: ["s1", "s4"]),
            DownloadItem(id: "MPRE_DIVE", kind: .album, title: "Dive", subtitle: "Tycho", videoIDs: ["s1", "s2"]),
            DownloadItem(id: "s3", kind: .song, title: "Awake", subtitle: "Tycho", videoIDs: ["s3"]),
        ]
        return index
    }

    @Test func filtersAndSorting() {
        let index = sampleIndex()
        #expect(DownloadHierarchy.totalSongCount(in: index) == 4)
        #expect(DownloadHierarchy.totalSize(in: index) == 18_000)

        let byTitle = DownloadHierarchy.items(in: index, sort: .title)
        #expect(byTitle.map(\.title) == ["Awake", "Dive", "Dope"])

        let playlists = DownloadHierarchy.items(in: index, kind: .playlist, sort: .recent)
        #expect(playlists.map(\.id) == ["VL_DOPE"])

        let artistsBySize = DownloadHierarchy.artists(in: index, sort: .size)
        #expect(artistsBySize.map(\.name) == ["Tycho", "Bonobo"])
        #expect(artistsBySize.first?.videoIDs == ["s1", "s2", "s3"])

        let albums = DownloadHierarchy.albums(in: index, sort: .title)
        #expect(albums.map(\.title) == ["Awake", "Dive", "The North Borders"])
    }

    @Test func playlistScopedHierarchyPreservesContext() {
        let index = sampleIndex()
        let playlistNode = DownloadNode.playlist(id: "VL_DOPE", title: "Dope")
        #expect(DownloadHierarchy.videoIDs(for: playlistNode, in: index) == ["s1", "s4"])

        // Drilling into Tycho from inside playlist Dope shows ONLY Tycho's track in Dope (s1), not s2/s3.
        let scopedArtist = DownloadNode.artist(id: "UC_TYCHO", name: "Tycho", playlistID: "VL_DOPE")
        #expect(DownloadHierarchy.videoIDs(for: scopedArtist, in: index) == ["s1"])

        // Drilling into Dive from Tycho inside Dope shows ONLY s1.
        let scopedAlbum = DownloadNode.album(id: "MPRE_DIVE", title: "Dive", subtitle: "Tycho",
                                             playlistID: "VL_DOPE", artistID: "UC_TYCHO")
        #expect(DownloadHierarchy.videoIDs(for: scopedAlbum, in: index) == ["s1"])

        // Whereas drilling into Tycho at the root of Downloads shows all 3 Tycho tracks.
        let rootArtist = DownloadNode.artist(id: "UC_TYCHO", name: "Tycho", playlistID: nil)
        #expect(DownloadHierarchy.videoIDs(for: rootArtist, in: index) == ["s1", "s2", "s3"])
    }

    @Test func legacySongsWithoutAlbumIDDoNotDuplicateExplicitAlbum() {
        let file = URL(filePath: "/tmp/donut.m4a")
        var index = DownloadIndex()
        // Legacy song downloaded before albumID existed.
        index.songs["d1"] = DownloadedSong(videoID: "d1", title: "405 South", artist: "Daniel Koestner",
                                           album: "Donut County (Original Soundtrack)", file: file, size: 1000)
        index.items = [
            DownloadItem(id: "MPREb_DONUT", kind: .album, title: "Donut County (Original Soundtrack)",
                         subtitle: "Daniel Koestner", videoIDs: ["d1"]),
        ]
        let albums = DownloadHierarchy.albums(in: index, sort: .recent)
        #expect(albums.count == 1)
        #expect(albums.first?.id == "MPREb_DONUT")
    }

    @Test func legacySongsWithoutArtistIDMergeWithCanonicalArtist() {
        let file = URL(filePath: "/tmp/tycho.m4a")
        var index = DownloadIndex()
        index.songs["old"] = DownloadedSong(videoID: "old", title: "Dive", artist: "Tycho", file: file, size: 500)
        index.songs["new"] = DownloadedSong(videoID: "new", title: "Awake", artist: "Tycho", file: file, size: 600,
                                            artists: [BrowseLink(name: "Tycho", browseID: "UC_TYCHO")])
        let artists = DownloadHierarchy.artists(in: index, sort: .recent)
        #expect(artists.count == 1)
        #expect(artists.first?.id == "UC_TYCHO")
        #expect(artists.first?.videoIDs.count == 2)
        #expect(index.searchable.filter(\.isArtist).count == 1)
    }
}
