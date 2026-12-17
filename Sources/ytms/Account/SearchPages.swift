import YTMKit

/// A new query or category starts a new sequence. Overlapping pages never repeat rows.
struct SearchPages {
    private(set) var hits: [MusicHit] = []
    private(set) var continuation: String?
    private var tokens = Set<String>()
    private var seen = Set<String>()

    mutating func append(_ page: SearchResults, for query: MusicQuery) {
        if let top = page.topResult { seen.insert(top.id) }
        let items = page.sections.flatMap(\.items)
        for hit in query.results(library: [], downloads: [], catalogue: items) where seen.insert(hit.id).inserted {
            hits.append(hit)
        }
        continuation = nil
        if query.filter != nil, let token = page.continuation, tokens.insert(token).inserted {
            continuation = token
        }
    }
}

extension [MusicHit] {
    /// A section before See all: one full row of cards, then the first five songs.
    func closed(columns: Int) -> [MusicHit] {
        Array(filter { $0.item.track == nil }.prefix(columns)) + filter { $0.item.track != nil }.prefix(5)
    }
}

/// What's on this Mac already, by where it's from. Each leads to a scope that has all of its matches.
struct SearchPreview: Identifiable {
    let context: SearchContext
    let hits: [MusicHit]
    let allHits: [MusicHit]
    let showAll: SearchContext?
    var id: SearchScope { context.scope }

    static func sections(_ hits: [MusicHit], filter: SearchFilter?, columns: Int) -> [SearchPreview] {
        let groups = Dictionary(grouping: hits, by: \.source)
        return SearchScope.local.compactMap { scope in
            guard let matches = groups[scope] else { return nil }
            let context = SearchContext(scope: scope, filter: filter), closed = matches.closed(columns: columns)
            return SearchPreview(context: context, hits: closed, allHits: matches,
                                 showAll: matches.count > closed.count ? context : nil)
        }
    }
}
