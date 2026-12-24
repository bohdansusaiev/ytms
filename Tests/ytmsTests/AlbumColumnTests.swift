import Testing
import YTMKit
@testable import ytms

@MainActor struct AlbumColumnTests {
    /// 98 music videos and 2 songs had a column blank on 98 rows, and titles cut short beside it.
    @Test(arguments: [(98, 2, false), (3, 0, false), (0, 3, true), (3, 1, true), (4, 1, false), (0, 0, false)])
    func onlyWhenEnoughSongsNameTheirs(videos: Int, songs: Int, shows: Bool) {
        let tracks = (0..<videos + songs).map { n in
            Track(videoID: "\(n)", title: "\(n)", artists: [],
                  album: n < videos ? nil : BrowseLink(name: "A", browseID: "MPREb_1"),
                  duration: nil, thumbnails: [], isExplicit: false)
        }
        #expect(SongTable.showsAlbums(tracks) == shows)
    }
}
