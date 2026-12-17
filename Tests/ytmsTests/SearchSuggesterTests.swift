import AppKit
import Testing
@testable import YTMKit
@testable import ytms

@MainActor struct SearchSuggesterTests {
    private func playlist(_ id: String) -> ShelfItem {
        .playlist(PlaylistCard(browseID: id, title: id, subtitle: "Playlist", thumbnails: []))
    }

    @Test func sectionsHaveAFewPredictionsAndNoDuplicates() {
        let local = [MusicHit(item: playlist("a"), inLibrary: true, downloaded: true),
                     MusicHit(item: playlist("b"), inLibrary: true, downloaded: false)]
        let found = SearchSuggestions(queries: ["Past", "p1", "p2", "p3", "p4", "p5"], hits: ["a", "c", "b", "d", "e", "f"].map(playlist))
        let hits = SearchSuggester.onlineHits(found, excluding: local)
        let sections = SearchSuggester.response(context: SearchContext(), recent: ["past"], local: local,
                                                typed: "p", queries: found.queries, online: hits).itemSections
        #expect(sections.map(\.title) == ["Recent", "In Your Library", nil, "YouTube Music"])
        #expect(sections.flatMap(\.items).map(\.representedValue) == [
            .search("past"), .hit(playlist("a")), .hit(playlist("b")),
            .search("p1"), .search("p2"), .search("p3"),
            .hit(playlist("c")), .hit(playlist("d")), .hit(playlist("e")),
        ])
        let subtitles = sections.dropFirst().first?.items.map(\.secondaryTitle)
        #expect(subtitles == ["Playlist ↓", "Playlist"])
        #expect(SearchSuggester.allowsOnline(SearchContext()))
    }

    @Test func whatsOnThisMacGoesUnderTheResultsPagesNames() {
        let local = [MusicHit(item: playlist("a"), inLibrary: true, downloaded: false),
                     MusicHit(item: playlist("b"), inLibrary: false, downloaded: true),
                     MusicHit(item: playlist("c"), inLibrary: false, downloaded: false, fromHistory: true)]
        let sections = SearchSuggester.response(context: SearchContext(), recent: [], local: local).itemSections
        #expect(sections.map(\.title) == ["In Your Library", "In Downloads", "In History"])
    }

    @Test func localScopes() {
        let local = [MusicHit(item: playlist("a"), inLibrary: true, downloaded: true)]
        for (scope, title) in [(SearchScope.library, "In Your Library"), (.downloads, "In Downloads"),
                               (.liked, "In Liked Songs")] {
            let context = SearchContext(scope: scope)
            #expect(!SearchSuggester.allowsOnline(context))
            let sections = SearchSuggester.response(context: context, recent: ["past"], local: local).itemSections
            #expect(sections.map(\.title) == ["Recent", title])
        }
    }
}
