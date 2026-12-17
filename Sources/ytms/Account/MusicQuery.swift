import Foundation
import YTMKit

enum SearchScope: Hashable, Sendable {
    case everywhere, library, downloads, liked, history

    /// Where a hit on this Mac can be from, in the order they're shown.
    static let local: [SearchScope] = [.library, .downloads, .history]

    var label: String {
        switch self {
        case .history: String(localized: "History")
        case .everywhere: String(localized: "Everywhere")
        case .library: String(localized: "My Library")
        case .downloads: String(localized: "Downloads")
        case .liked: String(localized: "Liked Songs")
        }
    }
}

struct SearchContext: Hashable, Sendable {
    var scope: SearchScope
    var filter: SearchFilter?

    init(scope: SearchScope = .everywhere, filter: SearchFilter? = nil) {
        self.scope = scope
        self.filter = filter
    }

    init(for page: SidebarItem) {
        switch page {
        case .history: self.init(scope: .history)
        case .allSongs: self.init(scope: .library, filter: .songs)
        case .playlists: self.init(scope: .library, filter: .playlists)
        case .artists: self.init(scope: .library, filter: .artists)
        case .albums: self.init(scope: .library, filter: .albums)
        case .downloads: self.init(scope: .downloads)
        case .liked: self.init(scope: .liked, filter: .songs)
        default: self.init()
        }
    }

    var placeholder: String {
        switch (scope, filter) {
        case (.history, _): String(localized: "Search History")
        case (.downloads, _): String(localized: "Search Downloads")
        case (.liked, _): String(localized: "Search Liked Songs")
        case (.library, .artists): String(localized: "Search Library Artists")
        case (.library, .albums): String(localized: "Search Library Albums")
        case (.library, .songs): String(localized: "Search Library Songs")
        case (.library, .playlists): String(localized: "Search Library Playlists")
        case (.library, _): String(localized: "Search My Library")
        case (.everywhere, _): String(localized: "Songs, albums, artists")
        }
    }

    var localSectionTitle: String {
        switch scope {
        case .history: String(localized: "In History")
        case .downloads: String(localized: "In Downloads")
        case .liked: String(localized: "In Liked Songs")
        case .library, .everywhere: String(localized: "In Your Library")
        }
    }
}

struct MusicHit: Identifiable, Sendable {
    let item: ShelfItem
    let inLibrary: Bool
    let downloaded: Bool
    var fromHistory = false
    var id: String { item.id }
    /// Which of `SearchScope.local` it's shown under.
    var source: SearchScope { fromHistory ? .history : inLibrary ? .library : .downloads }
}

/// Scope limits the source. A category also limits the field searched to the displayed title or name.
struct MusicQuery: Equatable, Sendable {
    let text: String
    let filter: SearchFilter?
    let scope: SearchScope
    private let words: [String]

    init(_ text: String, filter: SearchFilter? = nil, scope: SearchScope = .everywhere) {
        words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        self.text = words.joined(separator: " ")
        self.filter = filter
        self.scope = scope
    }

    init(_ text: String, context: SearchContext) {
        self.init(text, filter: context.filter, scope: context.scope)
    }

    init(_ text: String, from page: SidebarItem) {
        self.init(text, context: SearchContext(for: page))
    }

    func online(using client: YTMClient) async throws -> SearchResults? {
        guard scope == .everywhere, !words.isEmpty else { return nil }
        return try await client.search(text, filter: filter)
    }

    /// What to search, and in what.
    struct Input: Equatable, Sendable {
        let query: MusicQuery
        let library: [ShelfItem]
        let downloads: DownloadIndex
        let liked: [Track]
        var history: [HistorySection] = []

        /// Off the main thread: going through thousands of songs takes tens of milliseconds.
        @concurrent func hits() async -> [MusicHit] {
            let includeHistory = query.scope == .everywhere || query.scope == .history
            return query.results(library: library, downloads: downloads.searchable, liked: liked,
                                 history: includeHistory ? history.flatMap { $0.items.map { .track($0.track) } } : [])
        }
    }

    /// Call with local data immediately and again as catalogue pages arrive. The catalogue is what YouTube Music found
    /// for these words, so all of it counts: it sees past a typo, and finds "artist title" among songs.
    func results(library: [ShelfItem], downloads: [ShelfItem], liked: [Track] = [],
                 history: [ShelfItem] = [], catalogue: [ShelfItem] = []) -> [MusicHit] {
        guard !words.isEmpty else { return [] }
        let saved = Set(library.map(\.id))
        let ready = Set(downloads.map(\.id))
        let sources: [(SearchScope, [ShelfItem])] = switch scope {
        case .everywhere: [(.library, library), (.downloads, downloads), (.history, history), (.everywhere, catalogue)]
        case .history: [(.history, history)]
        case .library: [(.library, library)]
        case .liked: [(.liked, liked.map(ShelfItem.track))]
        case .downloads: [(.downloads, downloads)]
        }
        var seen = Set<String>()
        return sources.flatMap { source, items in
            let isCatalogue = source == .everywhere
            let fromHistory = source == .history
            var exact: [MusicHit] = [], title: [MusicHit] = [], metadata: [MusicHit] = []
            for item in items where !seen.contains(item.id) && accepts(item) {
                let hit = MusicHit(item: item, inLibrary: saved.contains(item.id),
                                   downloaded: ready.contains(item.id), fromHistory: fromHistory)
                if item.title.compare(text, options: [.caseInsensitive, .diacriticInsensitive],
                                      locale: .current) == .orderedSame {
                    exact.append(hit)
                } else if words.allSatisfy({ item.title.localizedStandardContains($0) }) {
                    title.append(hit)
                } else if isCatalogue || filter == nil && matchesMetadata(item) {
                    metadata.append(hit)
                } else {
                    continue
                }
                seen.insert(item.id)
            }
            return exact + title + metadata
        }
    }

    private func matchesMetadata(_ item: ShelfItem) -> Bool {
        var fields = [item.title, item.subtitle]
        if case .track(let track) = item {
            fields += track.artists.map(\.name)
            if let album = track.album { fields.append(album.name) }
        }
        if case .album(let album) = item { fields += album.artists.map(\.name) }
        return words.allSatisfy { word in fields.contains { $0.localizedStandardContains(word) } }
    }

    private func accepts(_ item: ShelfItem) -> Bool {
        switch (filter, item) {
        case (_, .button): false
        case (nil, _): true
        case (.songs, .track(let t)): !t.isVideo && t.note == nil && t.isEpisode != true
        case (.videos, .track(let t)): t.isVideo && t.note == nil
        case (.albums, .album), (.artists, .artist): true
        case (.playlists, .playlist(let p)): !p.browseID.hasPrefix("MPSP")
        case (.podcasts, .playlist(let p)): p.browseID.hasPrefix("MPSP")
        default: false
        }
    }
}
