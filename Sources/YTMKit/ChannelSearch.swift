import Foundation

/// The channel a search names: a label's, a show's, a venue's ("anjunadeep", "boiler room"). YouTube Music's search
/// leaves them out, under any filter (its Profiles are listeners' accounts), but the videos it finds say whose they
/// are, so a search full of one channel's videos leads to it.
extension YTMClient {
    /// Nil where the videos aren't mostly from a channel of that name, or it's an artist's, whom the search finds.
    func channel(named query: String) async throws -> ArtistCard? {
        let videos = try await call("search", ["query": .string(query), "params": .string(SearchFilter.videos.params)])
        guard let id = Pages.channel(named: query, in: videos) else { return nil }
        let page = try await artist(id)
        guard page.isChannel else { return nil }
        let subtitle = ["Channel", page.subscribers.map { "\($0) subscribers" }].compactMap(\.self)
        return ArtistCard(browseID: id, name: page.name, subtitle: subtitle.joined(separator: " • "),
                          thumbnails: page.portrait)
    }
}

extension Pages {
    /// The channel most of the found videos are by, of those with every word of `query` in their name. At least three
    /// of the twenty: one alone is anybody's upload ("Jazz Horizon" for "jazz").
    static func channel(named query: String, in v: JSON) -> String? {
        let words = query.split(whereSeparator: \.isWhitespace)
        let tab = v["contents"]["tabbedSearchResultsRenderer"]["tabs"][0]["tabRenderer"]
        let links = tab["content"]["sectionListRenderer"]["contents"].array
            .flatMap { $0["musicShelfRenderer"]["contents"].array }
            .flatMap { $0["musicResponsiveListItemRenderer"]["flexColumns"].array }
            .flatMap { $0["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"].array }
            .filter { run in
                guard pageType(run["navigationEndpoint"]) == "MUSIC_PAGE_TYPE_USER_CHANNEL",
                      let name = run["text"].string else { return false }
                return words.allSatisfy { name.localizedStandardContains($0) }
            }
            .compactMap(browseID)
        let counts = Dictionary(links.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.filter { $0.value >= 3 }.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }
}

extension SearchResults {
    /// With the channel the search names, first. It's the top result where that's its whole name, but for an artist of
    /// the same name, and only in an unfiltered search, as filtered ones have none.
    func adding(_ channel: ArtistCard, searched query: String, filtered: Bool) -> SearchResults {
        func isNamed(_ name: String) -> Bool {
            name.compare(query.trimmingCharacters(in: .whitespaces),
                         options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        let artistIsTop = if case .artist(let artist)? = topResult { isNamed(artist.name) } else { false }
        let leads = !filtered && isNamed(channel.name) && !artistIsTop
        let first = leads ? topResult : .artist(channel)
        return SearchResults(topResult: leads ? .artist(channel) : topResult,
                             sections: (first.map { [Shelf(title: nil, items: [$0])] } ?? []) + sections,
                             continuation: continuation)
    }
}
