import Foundation
import Testing
@testable import YTMKit
@testable import ytms

struct MusicQueryTests {
    private let song = Track(videoID: "1", title: "405 South",
                             artists: [BrowseLink(name: "Daniel Koestner", browseID: "UC1")],
                             album: BrowseLink(name: "Donut County", browseID: "MPRE1"),
                             duration: 160, thumbnails: [], isExplicit: false)

    @Test func strictFieldsAndContext() async throws {
        let items = [ShelfItem.track(song)]
        #expect(MusicQuery("daniel donut").results(library: items, downloads: []).count == 1)
        #expect(MusicQuery("daniel", filter: .songs).results(library: items, downloads: []).isEmpty)
        #expect(MusicQuery("South 405", filter: .songs).results(library: items, downloads: []).count == 1)
        let liked = MusicQuery("south", from: .liked)
        #expect(liked.results(library: items, downloads: []).isEmpty)
        #expect(liked.results(library: [], downloads: [], liked: [song]).count == 1)
        let local = MusicQuery("South", from: .downloads)
        #expect(local.results(library: items, downloads: [], catalogue: items).isEmpty)
        #expect(try await local.online(using: ytm) == nil)
    }

    @Test func whatYouTubeMusicFoundAllCounts() {
        let other = Track(videoID: "2", title: "Halo", artists: [BrowseLink(name: "Beyoncé", browseID: "UC2")],
                          album: nil, duration: 200, thumbnails: [], isExplicit: false)
        for filter in [nil, SearchFilter.songs] {
            let query = MusicQuery("beyonse halo", filter: filter)
            #expect(query.results(library: [], downloads: [], catalogue: [.track(other)]).map(\.id) == ["t2"])
            #expect(query.results(library: [.track(other)], downloads: []).isEmpty, "the library goes by the words")
        }
    }

    @Test func anEpisodeIsNotASong() {
        var episode = song
        episode.isEpisode = true
        let query = MusicQuery(song.title, filter: .songs, scope: .history)
        #expect(query.results(library: [], downloads: [], history: [.track(song)]).count == 1)
        #expect(query.results(library: [], downloads: [], history: [.track(episode)]).isEmpty)
        #expect(Track(QueueItem(episode)).isEpisode == true, "and stays one in the queue")
    }

    @Test func playlistPrecedence() {
        let mine = ShelfItem.playlist(PlaylistCard(browseID: "VL1", title: "Dope", subtitle: "", thumbnails: []))
        let other = ShelfItem.playlist(PlaylistCard(browseID: "VL2", title: "Dope", subtitle: "", thumbnails: []))
        let hits = MusicQuery("dope", filter: .playlists).results(library: [mine], downloads: [mine],
                                                                   catalogue: [other, mine])
        #expect(hits.map(\.item) == [mine, other])
        #expect(hits.map(\.downloaded) == [true, false])
        #expect(hits.map(\.inLibrary) == [true, false])
    }

    @Test func groupedDownloads() throws {
        var downloads = DownloadIndex()
        var row = DownloadedSong(song)
        row.file = URL(filePath: "/tmp/405.m4a")
        downloads.songs["1"] = row
        downloads.songs["2"] = DownloadedSong(videoID: "2", title: "Two", artist: "Daniel Two")
        let legacy = Data(#"{"videoID":"3","title":"Three","artist":"Daniel, Jr."}"#.utf8)
        var old = try JSONDecoder().decode(DownloadedSong.self, from: legacy)
        old.file = row.file
        downloads.songs["3"] = old
        downloads.songs["4"] = DownloadedSong(videoID: "4", title: "Four", artist: old.artist, file: row.file)
        let hits = MusicQuery("daniel", filter: .artists).results(library: [], downloads: downloads.searchable)
        #expect(hits.map(\.item.title) == ["Daniel Koestner", "Daniel, Jr."])
        #expect(hits.first?.id == "rUC1")
    }

    @MainActor @Test func cacheIsolationAndRefresh() async {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let index = LibraryIndex(root: folder)
        let owner = Identity(account: "a")
        await index.restore(owner, restricted: false)
        index.replace(.songs, with: [.track(song), .track(song)], asOf: nil)
        #expect(index.searchable.map(\.id) == ["aMPRE1", "t1"], "a saved song's album can be found too")
        let a = ShelfItem.artist(ArtistCard(browseID: "A", name: "A", subtitle: "", thumbnails: []))
        let b = ShelfItem.artist(ArtistCard(browseID: "B", name: "B", subtitle: "", thumbnails: []))
        await index.refresh { section in
            switch section {
            case .songs: throw YTMError.signedOut
            case .artists: return [a]
            case .subscriptions: return [b, a]
            default: return []
            }
        }.value
        #expect(index.failed == [.songs])
        #expect(index.searchable.filter(\.isArtist) == [a, b])
        await index.restore(Identity(account: "a", pageID: "channel"), restricted: false)
        #expect(index.sections.isEmpty)
        await index.restore(owner, restricted: true)
        #expect(index.sections.isEmpty)
        await index.restore(owner, restricted: false)
        #expect(index.sections[.songs] == [.track(song)])
        index.forget(account: "a")
        #expect(index.sections.isEmpty)
        await index.restore(owner, restricted: false)
        #expect(index.sections.isEmpty)
    }

    @MainActor @Test func aFreshLibraryIsntLoadedAgain() async {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let owner = Identity(account: "a")
        let first = LibraryIndex(root: folder)
        await first.restore(owner, restricted: false)
        first.replace(.songs, with: [.track(song)], asOf: nil)
        await first.restore(owner, restricted: false)   // waits for the write

        let relaunched = LibraryIndex(root: folder)
        await relaunched.restore(owner, restricted: false)
        await relaunched.refresh(olderThan: 3600) { _ in [] }.value
        #expect(relaunched.sections[.songs] == [.track(song)], "loaded a moment ago")
        #expect(relaunched.sections[.albums] == [], "never loaded")
        await relaunched.refresh { _ in [] }.value
        #expect(relaunched.sections[.songs] == [])
    }

    @Test func hitsOffTheMainThreadAreTheSame() async {
        var downloads = DownloadIndex()
        downloads.songs["1"] = DownloadedSong(song)
        downloads.songs["1"]?.file = URL(filePath: "/tmp/405.m4a")
        let query = MusicQuery("south")
        let hits = await MusicQuery.Input(query: query, library: [.track(song)], downloads: downloads, liked: []).hits()
        #expect(hits.map(\.id) == ["t1"])
        #expect(hits.first?.downloaded == true)
    }

    @Test func searchContextAndGrouping() {
        #expect(SearchContext(for: .home) == SearchContext(scope: .everywhere, filter: nil))
        #expect(SearchContext(for: .downloads) == SearchContext(scope: .downloads, filter: nil))
        #expect(SearchContext(for: .artists) == SearchContext(scope: .library, filter: .artists))
        #expect(SearchContext(for: .albums) == SearchContext(scope: .library, filter: .albums))
        #expect(SearchContext(for: .liked) == SearchContext(scope: .liked, filter: .songs))
        #expect(SearchContext(for: .downloads).placeholder == "Search Downloads")
        #expect(SearchContext(for: .artists).placeholder == "Search Library Artists")
        #expect(SearchContext(for: .downloads).localSectionTitle == "In Downloads")
        #expect(SearchContext(for: .liked).localSectionTitle == "In Liked Songs")
        #expect(SearchContext(for: .home).localSectionTitle == "In Your Library")

        let artist = ShelfItem.artist(ArtistCard(browseID: "UC1", name: "Daniel Koestner", subtitle: "",
                                                 thumbnails: []))
        let album = ShelfItem.album(AlbumCard(browseID: "MPRE1", title: "Donut County", subtitle: "",
                                              artists: [], thumbnails: [], isExplicit: false))
        let groups = SearchHitGroup.grouped([
            MusicHit(item: .track(song), inLibrary: true, downloaded: true),
            MusicHit(item: album, inLibrary: true, downloaded: false),
            MusicHit(item: artist, inLibrary: true, downloaded: false),
        ])
        #expect(groups.map(\.kind) == [.artists, .albums, .songs])
    }
}

extension MusicQueryTests {
    @MainActor @Test func switchingWhileARequestIsInFlight() async {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let index = LibraryIndex(root: folder)
        await index.restore(Identity(account: "a"), restricted: false)
        let (started, signal) = AsyncStream.makeStream(of: CheckedContinuation<[ShelfItem], Never>.self)
        let request = index.refresh { _ in
            await withCheckedContinuation { signal.yield($0) }
        }
        for await pending in started {
            await index.restore(Identity(account: "b"), restricted: false)
            pending.resume(returning: [.track(song)])
            break
        }
        await request.value
        #expect(index.sections.isEmpty)
        await index.restore(Identity(account: "b"), restricted: false)
        #expect(index.sections.isEmpty)
    }
}

extension MusicQueryTests {
    @Test func historySearchAndSourcePrecedence() {
        let item = ShelfItem.track(song)
        let query = MusicQuery("south daniel")
        let history = query.results(library: [], downloads: [], history: [item], catalogue: [item])
        #expect(history.map(\.fromHistory) == [true])
        let saved = query.results(library: [item], downloads: [item], history: [item])
        #expect(saved.map(\.fromHistory) == [false])
        #expect(saved.first?.inLibrary == true)
        let scoped = MusicQuery("south", from: .history)
        #expect(scoped.scope == .history)
        #expect(scoped.results(library: [item], downloads: [item]).isEmpty)
        #expect(scoped.results(library: [], downloads: [], history: [item]).map(\.id) == ["t1"])
    }

    @Test func pagesStopOnRepeatedTokensAndSkipOverlappingRows() {
        let item = ShelfItem.track(song)
        let album = ShelfItem.album(AlbumCard(browseID: "MPRE1", title: "Donut County", subtitle: "",
                                               artists: [], thumbnails: [], isExplicit: false))
        let page = SearchResults(topResult: nil, sections: [Shelf(title: nil, items: [item])], continuation: "next")
        let query = MusicQuery("south", filter: .songs)
        var pages = SearchPages()
        pages.append(page, for: query)
        #expect(pages.continuation == "next")
        pages.append(page, for: query)
        #expect(pages.continuation == nil)
        #expect(pages.hits.map(\.id) == ["t1"])
        var all = SearchPages()
        all.append(SearchResults(topResult: album, sections: [Shelf(title: nil, items: [album, item])],
                                 continuation: "ignored"), for: MusicQuery("south"))
        #expect(all.continuation == nil)
        #expect(all.hits.map(\.id) == ["t1"])
    }
}

extension MusicQueryTests {
    @Test func whatsYoursShowsARowOfCardsThenFiveSongs() {
        func hit(_ n: Int, song: Bool, inLibrary: Bool = true) -> MusicHit {
            let item: ShelfItem = song
                ? .track(Track(videoID: "\(n)", title: "Match", artists: [], album: nil, duration: nil, thumbnails: [],
                               isExplicit: false))
                : .playlist(PlaylistCard(browseID: "VL\(n)", title: "Match", subtitle: "", thumbnails: []))
            return MusicHit(item: item, inLibrary: inLibrary, downloaded: true)
        }
        let hits = (0..<7).map { hit($0, song: false) } + (0..<7).map { hit($0, song: true) }
            + [hit(9, song: false, inLibrary: false)]
        let sections = SearchPreview.sections(hits, filter: nil, columns: 4)
        #expect(sections.map(\.id) == [.library, .downloads])
        #expect(sections.first?.hits.map(\.id) == ["pVL0", "pVL1", "pVL2", "pVL3", "t0", "t1", "t2", "t3", "t4"])
        #expect(sections.first?.showAll == SearchContext(scope: .library))
        #expect(sections.last?.showAll == nil, "all of it shows")
        #expect(SearchPreview.sections(hits, filter: .playlists, columns: 4).first?.showAll?.filter == .playlists)
    }
}
