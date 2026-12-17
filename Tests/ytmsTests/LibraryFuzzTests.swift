import Foundation
import Testing
@testable import TestSupport
@testable import YTMKit
@testable import ytms

/// What the library's pages, Downloads and search do to their lists, some of it each time a page draws or a key is
/// typed: nothing is lost or there twice, it's in the order asked for, and a library ten times as big takes about ten
/// times as long.
struct LibraryFuzzTests {
    // MARK: - The library's pages

    @Test(arguments: Fuzz.seeds(60))
    func artists(seed: UInt64) {
        var fuzz = Fuzz(seed: seed)
        let saved = fuzz.artists(), subscribed = fuzz.artists(), sort = fuzz.sort()
        let onlySubscribed = fuzz.chance(50), onlySaved = fuzz.chance(50)
        let shown = LibraryFilter.artists(saved: saved, subscribed: subscribed, onlySubscribed: onlySubscribed,
                                          onlySaved: onlySaved, sortTitle: sort)
        let kept = saved.filter { !onlySubscribed || subscribed.map(\.id).contains($0.id) }
        let others = subscribed.filter { !onlySaved && !kept.map(\.id).contains($0.id) }
        expect(shown, are: kept + others, by: onlySaved ? nil : sort)   // only saved: YouTube Music's own order
    }

    @Test(arguments: Fuzz.seeds(60))
    func albums(seed: UInt64) {
        var fuzz = Fuzz(seed: seed)
        let songs = fuzz.songs(fuzz.int(0...60)), saved = fuzz.songs(20).compactMap(\.albumItem).uniqued(by: \.id)
        let sort = fuzz.sort(), onlySaved = fuzz.chance(30)
        let shown = LibraryFilter.albums(saved: saved, songs: songs.map(ShelfItem.track), onlySaved: onlySaved,
                                         sortTitle: sort)
        var all = saved
        for album in songs.compactMap(\.albumItem) where !onlySaved && !all.map(\.id).contains(album.id) {
            all.append(album)
        }
        expect(shown, are: all, by: onlySaved ? nil : sort)
    }

    @Test(arguments: Fuzz.seeds(60))
    func dates(seed: UInt64) throws {
        var fuzz = Fuzz(seed: seed)
        let items = fuzz.songs(fuzz.int(0...80)).map(ShelfItem.track)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: fuzz.pick([
            "Europe/London", "Asia/Kolkata", "America/St_Johns", "Atlantic/Azores", "Pacific/Apia", "GMT",
        ])))
        // Days next to each other, at times over Europe's change of the clocks: from 24 March 2026, or any other.
        let start = Date(timeIntervalSince1970: 1_774_310_400 + Double(fuzz.pick([0, fuzz.int(0...364)])) * 86400)
        let now = start + Double(fuzz.int(0...10 * 86400))
        var dates: [String: Date] = [:]
        for item in items where fuzz.chance(80) { dates[item.id] = start + Double(fuzz.int(0...10 * 86400)) }

        let groups = LibraryDateGroup.grouped(items, dates: dates, now: now, calendar: calendar)
        #expect(Set(groups.map(\.id)).count == groups.count, "two days alike: \(groups.map(\.id))")
        let days = items.map { item in dates[item.id].map { calendar.startOfDay(for: $0) } }
        let order = Set(days).sorted { ($0 ?? .distantPast) > ($1 ?? .distantPast) }
        #expect(groups.map(\.items) == order.map { day in zip(items, days).filter { $1 == day }.map(\.0) })
        let today = calendar.startOfDay(for: now)
        #expect(groups.map { $0.title == String(localized: "Today") } == order.map { $0 == today })
    }

    @Test(arguments: Fuzz.seeds(60))
    func changedPlaylists(seed: UInt64) {
        var fuzz = Fuzz(seed: seed)
        let lists = (0..<fuzz.int(0...12)).map { n in
            PlaylistCard(browseID: "VL\(n)", title: fuzz.name(), subtitle: "", thumbnails: [])
        }
        var changed = ChangedPlaylists(listedByChange: true), last: [String: Int] = [:]
        let start = Date.now, now = 100
        for second in (0...now) where fuzz.chance(10) {
            let id = "VL\(fuzz.int(0...14))"   // one the list doesn't have yet, at times
            changed.changed(id, at: start + Double(second))
            last[id] = second
        }
        let top = lists.filter { now - last[$0.browseID, default: -1000] < 60 }
            .sorted { last[$0.browseID]! > last[$1.browseID]! }
        #expect(changed.first(in: lists, at: start + Double(now)) == top + lists.filter { !top.contains($0) })
    }

    // MARK: - Search

    @Test(arguments: Fuzz.seeds(60))
    func search(seed: UInt64) async {
        var fuzz = Fuzz(seed: seed)
        let songs = fuzz.songs(40), downloads = fuzz.downloads(of: fuzz.songs(40))
        let library = fuzz.artists() + songs.compactMap(\.albumItem).uniqued(by: \.id) + songs.map(ShelfItem.track)
        let liked = fuzz.songs(20), played = fuzz.songs(20)
        let history = [HistorySection(title: "Today", items: played.map { HistoryItem(track: $0, feedbackToken: nil) })]
        let query = MusicQuery(fuzz.typed(), filter: fuzz.pick([nil, .songs, .albums, .artists, .playlists]),
                               scope: fuzz.pick([.everywhere, .everywhere, .library, .downloads, .liked, .history]))
        let hits = await MusicQuery.Input(query: query, library: library, downloads: downloads, liked: liked,
                                          history: history).hits()

        let local = downloads.searchable
        let sources: [[ShelfItem]] = switch query.scope {
        case .everywhere: [library, local, played.map(ShelfItem.track)]
        case .library: [library]
        case .downloads: [local]
        case .liked: [liked.map(ShelfItem.track)]
        case .history: [played.map(ShelfItem.track)]
        }
        // The very words, then those with the words in the title, then, where no kind is asked for, in who it's by.
        var found: [ShelfItem] = []
        for items in sources {
            let ranks = items.map { rank($0, for: query) }
            for best in 0...2 { found += zip(items, ranks).filter { $1 == best }.map(\.0) }
        }
        #expect(hits.map(\.id) == found.uniqued(by: \.id).map(\.id), "“\(query.text)” in \(query.scope)")
        #expect(hits.allSatisfy { hit in hit.inLibrary == library.contains { $0.id == hit.id } })
        #expect(hits.allSatisfy { hit in hit.downloaded == local.contains { $0.id == hit.id } })
        let groups = SearchHitGroup.grouped(hits)
        #expect(groups.flatMap(\.hits).map(\.id).sorted() == hits.map(\.id).sorted(), "a kind is left out")
    }

    /// How well `item` answers: 0 best, nil not at all.
    private func rank(_ item: ShelfItem, for query: MusicQuery) -> Int? {
        let words = query.text.split(separator: " ")
        func isIn(_ fields: [String]) -> Bool {
            words.allSatisfy { word in fields.contains { $0.localizedStandardContains(word) } }
        }
        guard !words.isEmpty, query.filter == nil || query.filter == SearchFilter.of(item) else { return nil }
        if query.text.compare(item.title, options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            == .orderedSame { return 0 }
        if words.allSatisfy({ item.title.localizedStandardContains($0) }) { return 1 }
        let by = item.track.map { $0.artists.map(\.name) + [$0.album?.name ?? ""] } ?? []
        return query.filter == nil && isIn([item.title, item.subtitle] + by) ? 2 : nil
    }

    // MARK: - Downloads

    @Test(arguments: Fuzz.seeds(60))
    func downloads(seed: UInt64) {
        var fuzz = Fuzz(seed: seed)
        let index = fuzz.downloads(of: fuzz.songs(fuzz.int(0...60))), sort = fuzz.pick(DownloadSort.allCases)
        let all = DownloadHierarchy.songs(in: index, sort: sort)
        #expect(all.map(\.videoID).sorted() == index.songs.keys.sorted(), "each song once")
        #expect(DownloadHierarchy.items(in: index, sort: sort).map(\.id).sorted() == index.items.map(\.id).sorted())

        let playlist = index.items.first { $0.kind == .playlist }, scope = fuzz.chance(50) ? playlist : nil
        let songs = scope?.videoIDs.compactMap { index.songs[$0] } ?? all
        let artists = DownloadHierarchy.artists(in: index, within: scope?.videoIDs, sort: sort)
        let albums = DownloadHierarchy.albums(in: index, within: scope?.videoIDs, sort: sort)
        let size = { (ids: [String]) in ids.reduce(0) { $0 + (index.songs[$1]?.size ?? 0) } }
        let held = Set(songs.map(\.videoID))
        for (ids, kind) in [(artists.map(\.id), "artists"), (albums.map(\.id), "albums")] {
            #expect(Set(ids).count == ids.count, "\(kind) twice")
        }
        for (ids, total) in artists.map({ ($0.videoIDs, $0.totalSize) }) + albums.map({ ($0.videoIDs, $0.totalSize) }) {
            #expect(Set(ids).count == ids.count && held.isSuperset(of: ids) && !ids.isEmpty)
            #expect(total == size(ids))
        }
        for song in songs {
            let by = (song.artists ?? []).filter { !$0.name.isEmpty }, under = artists.filter {
                $0.videoIDs.contains(song.videoID)
            }
            #expect(Set(by.compactMap(\.browseID)).isSubset(of: under.map(\.id)) && under.isEmpty == by.isEmpty,
                    "\(by.map(\.name)) aren't all there")
            let isOnOne = albums.contains { $0.videoIDs.contains(song.videoID) }
            #expect(isOnOne || song.album?.isEmpty != false, "\(song.album ?? "") is lost")
        }
        switch sort {
        case .recent: break
        case .title: expectInOrder(all.map(\.title), albums.map(\.title), artists.map(\.name))
        case .artist: expectInOrder(all.map(\.artist), albums.map(\.subtitle), artists.map(\.name))
        case .size:
            for sizes in [all.map { $0.size ?? 0 }, albums.map(\.totalSize), artists.map(\.totalSize)] {
                #expect(sizes == sizes.sorted(by: >))
            }
        }

        // A row opens on the songs it says it has.
        for artist in artists {
            let node = DownloadNode.artist(id: artist.id, name: artist.name, playlistID: scope?.id)
            #expect(Set(DownloadHierarchy.videoIDs(for: node, in: index)) == Set(artist.videoIDs))
            for album in DownloadHierarchy.albums(in: index, within: artist.videoIDs, sort: sort) {
                let node = DownloadNode.album(id: album.id, title: "", subtitle: "", playlistID: scope?.id,
                                              artistID: artist.id)
                #expect(Set(DownloadHierarchy.videoIDs(for: node, in: index)) == Set(album.videoIDs))
            }
        }
    }

    // MARK: - Speed

    /// What a page works out from a library of `count` songs, with few or many artists, albums and days among them.
    struct Work: Sendable, CustomTestStringConvertible {
        let testDescription: String
        /// Makes the library, and gives what to time.
        let on: @Sendable (_ count: Int, _ groups: Int) -> () -> Void

        init(_ name: String, on: @escaping @Sendable (_ count: Int, _ groups: Int) -> () -> Void) {
            testDescription = name
            self.on = on
        }

        static let all = [
            Work("artists") { count, _ in
                let half = (0..<count / 2).map { artist($0) }, others = (count / 4..<count * 3 / 4).map { artist($0) }
                return { _ = LibraryFilter.artists(saved: half, subscribed: others, sortTitle: "A to Z") }
            },
            Work("subscribed artists") { count, _ in
                let saved = (0..<count).map { artist($0) }
                return { _ = LibraryFilter.artists(saved: saved, subscribed: saved.reversed(), onlySubscribed: true) }
            },
            Work("albums") { count, groups in
                let songs = songs(count, groups), saved = songs.prefix(count / 2).compactMap(\.albumItem)
                let items = songs.map(ShelfItem.track)
                return { _ = LibraryFilter.albums(saved: saved.uniqued(by: \.id), songs: items, sortTitle: "A to Z") }
            },
            Work("dates") { count, groups in
                let items = songs(count, groups).map(ShelfItem.track)
                let dates = Dictionary(uniqueKeysWithValues: items.enumerated().map { n, item in
                    (item.id, Date(timeIntervalSince1970: Double(n % groups) * 86400))
                })
                return { _ = LibraryDateGroup.grouped(items, dates: dates) }
            },
            Work("search") { count, groups in
                let songs = songs(count, groups), items = songs.map(ShelfItem.track), query = MusicQuery("song 7")
                return { _ = SearchHitGroup.grouped(query.results(library: items, downloads: items, history: items)) }
            },
            Work("downloads to search") { count, groups in
                let index = downloads(count, groups)
                return { _ = index.searchable }
            },
            Work("downloaded songs") { count, groups in
                let index = downloads(count, groups)
                return { _ = DownloadHierarchy.songs(in: index, sort: .title) }
            },
            Work("downloads by size") { count, groups in
                let index = downloads(count, groups)
                return { _ = DownloadHierarchy.items(in: index, sort: .size) }
            },
            Work("downloaded artists") { count, groups in
                let index = downloads(count, groups)
                return { _ = DownloadHierarchy.artists(in: index, sort: .size) }
            },
            Work("downloaded albums") { count, groups in
                let index = downloads(count, groups)
                return { _ = DownloadHierarchy.albums(in: index, sort: .size) }
            },
        ]

        private static func artist(_ n: Int) -> ShelfItem {
            .artist(ArtistCard(browseID: "UC\(n)", name: "Artist \(n * 7919 % 10007)", subtitle: "", thumbnails: []))
        }

        private static func songs(_ count: Int, _ groups: Int) -> [Track] {
            (0..<count).map { n in
                let group = n % groups
                return Track(videoID: "s\(n)", title: "Song \(n * 7919 % 10007)",
                             artists: [BrowseLink(name: "Artist \(group)", browseID: "UC\(group)")],
                             album: BrowseLink(name: "Album \(group)", browseID: "MPRE\(group)"), duration: 180,
                             thumbnails: [], isExplicit: false)
            }
        }

        /// Half in playlists of a hundred, half each on its own.
        private static func downloads(_ count: Int, _ groups: Int) -> DownloadIndex {
            var index = DownloadIndex()
            let ids = songs(count, groups).map { track in
                index.songs[track.videoID] = DownloadedSong(track)
                index.songs[track.videoID]?.file = URL(filePath: "/tmp/song.m4a")
                index.songs[track.videoID]?.size = 1
                return track.videoID
            }
            index.items = stride(from: 0, to: count / 2, by: 100).map { n in
                DownloadItem(id: "VL\(n)", kind: .playlist, title: "List \(n)", subtitle: "",
                             videoIDs: Array(ids[n..<min(n + 100, count)]))
            } + ids[(count / 2)...].map { DownloadItem(id: $0, kind: .song, title: $0, subtitle: "", videoIDs: [$0]) }
            return index
        }
    }

    /// Ten times the library takes ten times as long, a little more with sorting; sixty, where each song is looked for
    /// among the rest. Only this thread's own work is timed, the quickest of a few runs, and more of them if it looks
    /// bad: the machine is busy with other tests, and not all its cores are as fast.
    @Test(arguments: Work.all, [false, true])
    func tenTimesTheLibrary(work: Work, manyGroups: Bool) {
        let few = work.on(400, manyGroups ? 400 : 1), many = work.on(4000, manyGroups ? 4000 : 1)
        func time(_ run: () -> Void) -> Double {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            run()
            return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
        }
        var small = Double.infinity, big = Double.infinity
        for run in 1...10 where run <= 3 || big > 30 * small {
            small = min(small, time(few))
            big = min(big, time(many))
        }
        #expect(big < 30 * small, "\(Int(big / small)) times as long")
    }

    // MARK: - Rules

    private func expect(_ shown: [ShelfItem], are items: [ShelfItem], by sort: String?) {
        switch sort {
        case "A to Z": expectInOrder(shown.map(\.title))
        case "Z to A": expectInOrder(shown.reversed().map(\.title))
        default: #expect(shown.map(\.id) == items.map(\.id), "in YouTube Music's order, the rest after")
        }
        #expect(shown.map(\.id).sorted() == items.map(\.id).sorted())
    }

    private func expectInOrder(_ lists: [String]...) {
        for names in lists {
            let pairs = zip(names, names.dropFirst())
            #expect(pairs.allSatisfy { $0.localizedStandardCompare($1) != .orderedDescending }, "\(names)")
        }
    }
}

// MARK: - Made-up libraries

private extension Fuzz {
    mutating func sort() -> String? { pick([nil, "Recently saved", "A to Z", "Z to A", "Most songs"]) }

    /// Names as people give them: the same one in another case or with its accents off, numbers, none at all.
    mutating func name() -> String {
        let words = ["Ólafur", "olafur", "BEYONCÉ", "beyonce", "東京", "The", "the", "10", "9", "🎵", "Straße", "İzmir",
                     "Mix", "(Live)", "é", "", " "]
        return (0..<int(1...3)).map { _ in pick(words) }.joined(separator: " ")
    }

    /// What someone looks for: a word or two, whole or not.
    mutating func typed() -> String {
        (0..<int(0...2)).map { _ in String(name().split(separator: " ").first?.prefix(int(1...8)) ?? "") }
            .joined(separator: pick([" ", "  "]))
    }

    /// Each once, as the library has them.
    mutating func artists() -> [ShelfItem] {
        Array(0..<30).shuffled(using: &self).prefix(int(0...30)).map { n in
            .artist(ArtistCard(browseID: "UC\(n)", name: name(), subtitle: "", thumbnails: []))
        }
    }

    /// Some of a hundred songs, each once, by a few artists and on a few albums.
    mutating func songs(_ count: Int) -> [Track] {
        Array(0..<100).shuffled(using: &self).prefix(count).map { n in
            let artists = (0..<int(0...3)).map { _ in link("UC") }
            return Track(videoID: "s\(n)", title: name(), artists: artists, album: chance(80) ? link("MPRE") : nil,
                         duration: 180, thumbnails: [], isExplicit: false, isVideo: chance(20))
        }
    }

    /// At times a name alone, as older versions saved it.
    private mutating func link(_ kind: String) -> BrowseLink {
        let n = int(0...9)
        return BrowseLink(name: chance(80) ? "\(kind) \(n)" : name(), browseID: chance(80) ? "\(kind)\(n)" : nil)
    }

    /// `songs` downloaded: on their own, as albums and in playlists, some not there yet.
    mutating func downloads(of songs: [Track]) -> DownloadIndex {
        var index = DownloadIndex()
        for track in songs {
            var song = DownloadedSong(track)
            if chance(80) { song.file = URL(filePath: "/tmp/\(track.videoID).m4a"); song.size = Int64(int(1...5)) }
            index.songs[track.videoID] = song
        }
        for n in 0..<int(0...12) where !songs.isEmpty {
            let some = songs.shuffled(using: &self).prefix(int(1...12)), first = some[some.startIndex]
            let album = first.album?.browseID
            let item = switch int(1...3) {
            case 1 where album != nil:
                DownloadItem(id: album!, kind: .album, title: first.album!.name, subtitle: name(),
                             videoIDs: songs.filter { $0.album?.browseID == album }.map(\.videoID))
            case 2:
                DownloadItem(id: first.videoID, kind: .song, title: first.title, subtitle: "",
                             videoIDs: [first.videoID])
            default:
                DownloadItem(id: "VL\(n)", kind: .playlist, title: name(), subtitle: "",
                             videoIDs: some.map(\.videoID))
            }
            index.items.append(item)
        }
        index.items = index.items.uniqued(by: \.id)
        return index
    }
}
