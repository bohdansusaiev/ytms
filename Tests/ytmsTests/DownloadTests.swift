import Foundation
import Testing
import YTMKit
@testable import ytms

struct DownloadTests {
    @MainActor @Test func sharedOwnershipPreservesFiles() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer {
            Downloads.saving.sync {}
            try? FileManager.default.removeItem(at: folder)
        }
        let url = folder.appending(path: "downloads.json")
        let file = folder.appending(path: "song.m4a")
        let track = Track(videoID: "T1", title: "Song", artists: [], album: nil, duration: nil,
                          thumbnails: [], isExplicit: false)
        let album = DownloadItem(id: "A1", kind: .album, title: "Album", subtitle: "", videoIDs: ["T1"])
        var index = DownloadIndex()
        index.songs["T1"] = DownloadedSong(videoID: "T1", title: "Song", artist: "", file: file)
        try index.write(to: url)
        try Data([1]).write(to: file)
        let downloads = Downloads(indexURL: url)
        await downloads.load()
        downloads.download(album, tracks: [track])
        downloads.download(track)
        downloads.download(track)
        #expect(downloads.index.items.map(\.kind) == [.song, .album])
        #expect(downloads.index.songs == index.songs)
        #expect(downloads.progress.isEmpty)

        downloads.remove(videoID: "T1")
        #expect(downloads.index.items == [album])
        #expect(downloads.files(album) == [file])

        downloads.download(track)
        downloads.remove(album)
        #expect(downloads.index.items.map(\.kind) == [.song])
        #expect(downloads.index.songs == index.songs)

        downloads.download(album, tracks: [track])
        downloads.remove(videoID: "T1")
        downloads.remove(album)
        #expect(downloads.index.songs.isEmpty)
        #expect(downloads.index.items.isEmpty)
    }

    @Test func theIndexRoundTripsAndForgetsFilesDeletedInFinder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ytms-index-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let kept = folder.appending(path: "Kept.m4a"), deleted = folder.appending(path: "Deleted.m4a")
        try Data([1, 2, 3]).write(to: kept)

        var index = DownloadIndex()
        index.songs["a"] = DownloadedSong(videoID: "a", title: "Kept", artist: "Marsh", album: "Endless",
                                          artworkURL: URL(string: "https://lh3.googleusercontent.com/x=w120-h120"),
                                          duration: 241, file: kept, size: 3, loudnessDb: -2.5)
        index.songs["b"] = DownloadedSong(videoID: "b", title: "Deleted", artist: "Marsh", file: deleted, size: 9)
        index.songs["c"] = DownloadedSong(videoID: "c", title: "Queued", artist: "Bonobo")
        index.items = [
            DownloadItem(id: "MPREb_1", kind: .album, title: "Endless", subtitle: "Marsh", videoIDs: ["a", "b"]),
            DownloadItem(id: "b", kind: .song, title: "Deleted", subtitle: "Marsh", videoIDs: ["b"]),
            DownloadItem(id: "VLPL1", kind: .playlist, title: "Late night", subtitle: "", videoIDs: ["c"]),
        ]
        let url = folder.appending(path: "ytms/downloads.json")
        try index.write(to: url)
        #expect(DownloadIndex.read(from: url) == index)

        index.dropMissingFiles()
        #expect(Set(index.songs.keys) == ["a", "c"], "a song still downloading has no file yet, and stays")
        #expect(index.items.map(\.id) == ["MPREb_1", "VLPL1"], "a row left empty goes")
        #expect(index.items[0].videoIDs == ["a"])
        #expect(DownloadIndex.read(from: folder.appending(path: "missing.json")) == DownloadIndex())
    }

    @Test func rowsSayWhatTheyAre() {
        #expect(DownloadItem(id: "x", kind: .album, title: "Endless", subtitle: "Marsh",
                             videoIDs: (1...11).map(String.init)).summary == "Album · Marsh · 11 songs")
        #expect(DownloadItem(id: "x", kind: .playlist, title: "Mix", subtitle: "",
                             videoIDs: ["a"]).summary == "Playlist · 1 song")
        #expect(DownloadItem(id: "x", kind: .song, title: "Woven Song", subtitle: "Ólafur Arnalds",
                             videoIDs: ["x"]).summary == "Song · Ólafur Arnalds")
    }

    @Test func filesAreLaidOutByArtistAndAlbumWithSafeNames() {
        let folder = URL(filePath: "/Users/me/Music/ytms", directoryHint: .isDirectory)
        #expect(SongDownload.destination(in: folder, artist: "Queen", album: "A Night at the Opera",
                                         title: "Bohemian Rhapsody").path(percentEncoded: false)
                == "/Users/me/Music/ytms/Queen/A Night at the Opera/Bohemian Rhapsody.m4a")
        #expect(SongDownload.destination(in: folder, artist: "AC/DC", album: nil, title: "Back: In Black")
                    .path(percentEncoded: false) == "/Users/me/Music/ytms/AC_DC/Singles/Back_ In Black.m4a")

        #expect(SongDownload.safeName("  ..hidden  ") == "hidden")
        #expect(SongDownload.safeName("Line\none\t") == "Line one")
        #expect(SongDownload.safeName("../..") == "_..", "no climbing out of the folder")
        #expect(SongDownload.safeName("   ") == "Unknown")
        let long = SongDownload.safeName(String(repeating: "音", count: 120))   // 3 bytes each
        #expect(long.utf8.count <= 200 && long.allSatisfy { $0 == "音" })
    }

    @Test func olderVersionsCanReadATop10() throws {
        let item = TopSongsSnapshot.makeItem(artistID: "UC1", artistName: "Tycho", artworkURL: nil, tracks: [])
        let saved = try JSONEncoder().encode(item)
        let fields = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        #expect(fields["kind"] as? String == "playlist", "0.0.19 takes a list with an unknown kind for empty")
        #expect(try JSONDecoder().decode(DownloadItem.self, from: saved) == item)
    }

    /// ytms 0.0.11 and older saved an album row's plays and length as who it's by.
    @Test func wrongArtistsAreRepaired() throws {
        for (artist, isWrong) in [("1 play, 4:13", true), ("3:39", true), ("Queen, 2.7B plays, 1:05:55", true),
                                  ("Queen", false), ("Blink-182", false), ("Polo & Pan, 1:1", false), ("", false)] {
            let song = DownloadedSong(videoID: "a", title: "A", artist: artist)
            #expect(song.hasWrongArtist == isWrong, "\(artist)")
        }
        var index = DownloadIndex()
        for id in ["a", "b"] {
            index.songs[id] = DownloadedSong(videoID: id, title: id, artist: id == "a" ? "1 play, 4:13" : "Marsh")
            index.items.append(DownloadItem(id: id, kind: .song, title: id, subtitle: index.songs[id]?.artist ?? "",
                                            videoIDs: [id]))
        }
        #expect(index.wrongArtists.map(\.item.id) == ["a"], "a right one isn't asked for")
        #expect(index.wrongArtists.first?.songs == ["a"])
        index.setArtists(["a": [BrowseLink(name: "kiskadee", browseID: "UC1"),
                                BrowseLink(name: "Ren Ocean", browseID: "UC2")]])
        #expect(index.songs["a"]?.artist == "kiskadee, Ren Ocean")
        #expect(index.songs["a"]?.artists?.map(\.browseID) == ["UC1", "UC2"])
        #expect(index.wrongArtists.isEmpty, "asked for once")
        #expect(index.items.map(\.subtitle) == ["kiskadee, Ren Ocean", "Marsh"], "a right one stays")
    }

    @Test func anIndexThatCantBeReadIsKept() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "downloads.json")
        let newer = Data(#"{"songs":{},"items":[{"id":"x","kind":"hologram"}]}"#.utf8)
        try newer.write(to: url)
        #expect(DownloadIndex.read(from: url) == DownloadIndex())
        try DownloadIndex().write(to: url)
        #expect(try Data(contentsOf: folder.appending(path: "downloads.unreadable.json")) == newer)
    }

    @Test func cardsMadeUpForDownloadsOpenDownloads() {
        let top = TopSongsSnapshot.makeItem(artistID: "UC1", artistName: "Tycho", artworkURL: nil, tracks: [])
        #expect(top.card.page == .downloads)
        var index = DownloadIndex()
        index.songs["1"] = DownloadedSong(videoID: "1", title: "Old", artist: "No ID", file: URL(filePath: "/tmp/1.m4a"))
        #expect(index.searchable.filter(\.isArtist).map(\.page) == [.downloads])
        #expect(ShelfItem.artist(ArtistCard(browseID: "UC1", name: "Tycho", subtitle: "", thumbnails: [])).page
                == .artist("UC1"))
    }
}
