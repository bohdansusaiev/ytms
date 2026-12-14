import AppKit
import Testing
@testable import YTMKit
@testable import ytms

@MainActor struct SearchSuggesterTests {
    private func playlist(_ id: String) -> ShelfItem {
        .playlist(PlaylistCard(browseID: id, title: id, subtitle: "Playlist", thumbnails: []))
    }

    @Test func sectionsExcludePredictionsAndLocalDuplicates() {
        let local = [MusicHit(item: playlist("a"), inLibrary: true, downloaded: true),
                     MusicHit(item: playlist("b"), inLibrary: true, downloaded: false)]
        let found = SearchSuggestions(queries: ["prediction"], hits: ["a", "c", "b", "d", "e", "f"].map(playlist))
        let hits = SearchSuggester.onlineHits(found, excluding: local)
        let sections = SearchSuggester.response(context: SearchContext(), recent: ["past"], local: local,
                                                online: hits).itemSections
        #expect(sections.map(\.title) == ["Recent", "In Your Library", "YouTube Music"])
        #expect(sections.flatMap(\.items).map(\.representedValue) == [
            .search("past"), .hit(playlist("a")), .hit(playlist("b")),
            .hit(playlist("c")), .hit(playlist("d")), .hit(playlist("e")),
        ])
        let subtitles = sections.dropFirst().first?.items.map(\.secondaryTitle)
        #expect(subtitles == ["Playlist ↓", "Playlist"])
        #expect(SearchSuggester.allowsOnline(SearchContext()))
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
