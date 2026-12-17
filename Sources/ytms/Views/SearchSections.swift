import SwiftUI
import YTMKit

struct ExpandedGroup {
    let hits: [MusicHit]
    let hasMore: Bool
}

struct SearchFooter: View {
    let load: () async -> Void
    @State private var visible = false

    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .onScrollVisibilityChange { visible = $0 }
            .task(id: visible) {
                if visible { await load() }
            }
    }
}

struct SearchSeeAllCard: View {
    let title: String
    let isArtist: Bool
    let action: () -> Void

    var body: some View {
        let shape = isArtist ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 8))
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "arrow.right")
                                .font(.title2.weight(.medium))
                            Text("See all")
                                .font(.callout.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .background(.fill.tertiary, in: shape)
                    .clipShape(shape)
                Text(" ").fontWeight(.semibold).hidden()
                Text(" ").font(.callout).padding(.top, -3).hidden()
            }
            .modifier(CardHover())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("See all results for \(title)")
    }
}

/// Groups mixed search hits into display sections for the "All" category.
struct SearchHitGroup: Identifiable {
    typealias Kind = SearchFilter
    private static let order: [Kind] = [.artists, .albums, .playlists, .songs, .videos, .podcasts]

    let kind: Kind
    let hits: [MusicHit]
    var id: Kind { kind }
    var title: String { kind.title }

    static func grouped(_ hits: [MusicHit]) -> [SearchHitGroup] {
        var buckets: [Kind: [MusicHit]] = [:]
        for hit in hits {
            guard let kind = Kind.of(hit.item) else { continue }
            buckets[kind, default: []].append(hit)
        }
        return order.compactMap { kind in
            guard let list = buckets[kind], !list.isEmpty else { return nil }
            return SearchHitGroup(kind: kind, hits: list)
        }
    }
}

extension SearchFilter {
    var expandedLimit: Int {
        switch self {
        case .songs, .videos: 24
        case .artists, .albums, .playlists, .podcasts: 30
        }
    }

    var title: String {
        switch self {
        case .artists: String(localized: "Artists")
        case .albums: String(localized: "Albums")
        case .playlists: String(localized: "Playlists")
        case .songs: String(localized: "Songs")
        case .videos: String(localized: "Videos")
        case .podcasts: String(localized: "Podcasts")
        }
    }

    static func of(_ item: ShelfItem) -> SearchFilter? {
        switch item {
        case .artist: .artists
        case .album: .albums
        case .playlist(let p): p.browseID.hasPrefix("MPSP") ? .podcasts : .playlists
        case .track(let t): t.isEpisode == true ? .podcasts : (t.isVideo ? .videos : .songs)
        case .button: nil
        }
    }
}
