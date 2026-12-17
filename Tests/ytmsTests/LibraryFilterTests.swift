import Foundation
import Testing
import YTMKit
@testable import ytms

struct LibraryFilterTests {
    private let artistA = ShelfItem.artist(ArtistCard(browseID: "UC_A", name: "Artist A", subtitle: "10 songs",
                                                      thumbnails: []))
    private let artistB = ShelfItem.artist(ArtistCard(browseID: "UC_B", name: "Artist B", subtitle: "5 songs",
                                                      thumbnails: []))
    private let artistC = ShelfItem.artist(ArtistCard(browseID: "UC_C", name: "Artist C", subtitle: "",
                                                      thumbnails: []))
    private let savedAlbum = ShelfItem.album(AlbumCard(browseID: "MPRE_1", title: "Saved Album", subtitle: "A",
                                                       artists: [], thumbnails: [], isExplicit: false))
    private let songFromOtherAlbum = ShelfItem.track(Track(videoID: "V1", title: "Track 1",
                                                           artists: [BrowseLink(name: "Artist A", browseID: "UC_A")],
                                                           album: BrowseLink(name: "Derived Album",
                                                                             browseID: "MPRE_2"),
                                                           duration: 180, thumbnails: [], isExplicit: false))

    @Test func artistFilterCombinations() {
        let saved = [artistA, artistB]
        let subscribed = [artistB, artistC]
        #expect(LibraryFilter.artists(saved: saved, subscribed: subscribed,
                                      onlySubscribed: false, onlySaved: false) == [artistA, artistB, artistC])
        #expect(LibraryFilter.artists(saved: saved, subscribed: subscribed,
                                      onlySubscribed: true, onlySaved: false) == [artistB, artistC])
        #expect(LibraryFilter.artists(saved: saved, subscribed: subscribed,
                                      onlySubscribed: false, onlySaved: true) == [artistA, artistB])
        #expect(LibraryFilter.artists(saved: saved, subscribed: subscribed,
                                      onlySubscribed: true, onlySaved: true) == [artistB])
    }

    @Test func albumFilterAndSortRules() {
        #expect(LibraryFilter.albums(saved: [savedAlbum], songs: [songFromOtherAlbum],
                                     onlySaved: true).map(\.id) == ["aMPRE_1"])
        #expect(LibraryFilter.albums(saved: [savedAlbum], songs: [songFromOtherAlbum],
                                     onlySaved: false).map(\.id) == ["aMPRE_1", "aMPRE_2"])
        #expect(LibraryFilter.showsArtistSongCount(for: "Most songs"))
        #expect(LibraryFilter.showsArtistSongCount(for: "most songs"))
        #expect(!LibraryFilter.showsArtistSongCount(for: "Recently saved"))
        #expect(!LibraryFilter.showsArtistSongCount(for: "A to Z"))
        #expect(!LibraryFilter.showsArtistSongCount(for: nil))
        #expect(LibraryFilter.allowsDateGrouping(for: "Recently saved"))
        #expect(!LibraryFilter.allowsDateGrouping(for: "A to Z"))
        #expect(SearchContext(for: .allSongs) == SearchContext(scope: .library, filter: .songs))
        #expect(SearchContext(for: .playlists) == SearchContext(scope: .library, filter: .playlists))
    }

    @Test func sortingTakesInWhatIsntSaved() {
        func artist(_ name: String) -> ShelfItem {
            .artist(ArtistCard(browseID: name, name: name, subtitle: "", thumbnails: []))
        }
        func titles(_ order: String, saved: String, subscribed: Bool = false) -> String {
            LibraryFilter.artists(saved: saved.map { artist(String($0)) }, subscribed: "ZBD".map { artist(String($0)) },
                                  onlySubscribed: subscribed, sortTitle: order).map(\.title).joined()
        }
        #expect(titles("A to Z", saved: "ACEZ") == "ABCDEZ")
        #expect(titles("Z to A", saved: "ZECA") == "ZEDCBA")
        #expect(titles("Most songs", saved: "EZAC") == "EZACBD", "only YouTube Music knows the counts")
        #expect(titles("A to Z", saved: "ACEZ", subscribed: true) == "BDZ")
        #expect(LibraryFilter.albums(saved: [savedAlbum], songs: [songFromOtherAlbum], sortTitle: "A to Z")
            .map(\.title) == ["Derived Album", "Saved Album"])
    }

    @MainActor @Test func prospectiveSaveDatesAndGrouping() async {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let index = LibraryIndex(root: folder)
        let owner = Identity(account: "u1")
        await index.restore(owner, restricted: false)

        let calendar = Calendar(identifier: .gregorian)
        let day1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10))!
        let day2 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 14))!
        let day3 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 16))!

        let albumOld = savedAlbum
        let albumYesterday = ShelfItem.album(AlbumCard(browseID: "MPRE_Y", title: "Yesterday Album", subtitle: "",
                                                       artists: [], thumbnails: [], isExplicit: false))
        let albumToday = ShelfItem.album(AlbumCard(browseID: "MPRE_T", title: "Today Album", subtitle: "",
                                                   artists: [], thumbnails: [], isExplicit: false))

        // First sync establishes baseline without inventing historical dates.
        index.replace(.albums, with: [albumOld], asOf: nil, at: day1)
        #expect(index.savedDates.isEmpty)

        // Subsequent syncs record prospective dates only for newly added items.
        index.replace(.albums, with: [albumYesterday, albumOld], asOf: nil, at: day2)
        #expect(index.savedDates[albumOld.id] == nil)
        #expect(index.savedDates[albumYesterday.id] == day2)

        index.replace(.albums, with: [albumToday, albumYesterday, albumOld], asOf: nil, at: day3)
        #expect(index.savedDates[albumToday.id] == day3)

        let groups = LibraryDateGroup.grouped([albumToday, albumYesterday, albumOld],
                                              dates: index.savedDates, now: day3, calendar: calendar)
        #expect(groups.map(\.title) == ["Today", "Yesterday", "Earlier"])
        #expect(groups[0].items == [albumToday])
        #expect(groups[1].items == [albumYesterday])
        #expect(groups[2].items == [albumOld])
    }

    /// Days went by their date in GMT: in London the Sunday in March the clocks change and the Monday after both start
    /// on the 29th there, and the second one's albums were drawn blank.
    @Test func theDaysTheClocksChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let sunday = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 12)))
        let dates = [savedAlbum.id: sunday, artistA.id: sunday + 86400]
        let groups = LibraryDateGroup.grouped([savedAlbum, artistA], dates: dates, now: sunday, calendar: calendar)
        #expect(groups.map(\.items) == [[artistA], [savedAlbum]])
        #expect(Set(groups.map(\.id)).count == 2)
    }
}
