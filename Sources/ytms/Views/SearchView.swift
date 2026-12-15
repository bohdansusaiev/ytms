import SwiftUI
import YTMKit

/// Unified contextual search: scope (where) and category (what) are independent.
/// Local results (Library, Downloads, Liked) render immediately; catalogue results stream in asynchronously.
struct SearchView: View {
    let query: String
    @Binding var context: SearchContext
    @Environment(Account.self) private var account
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player
    @State private var startedLiked: Bool
    @State private var onlineResults: SearchResults?
    @State private var loadingOnline = false
    @State private var onlineError: String?
    @State private var columns = 6
    @State private var hits: [MusicHit] = []
    /// What `hits` are for.
    @State private var searched: MusicQuery.Input?

    init(query: String, context: Binding<SearchContext>) {
        self.query = query
        _context = context
        _startedLiked = State(initialValue: context.wrappedValue.scope == .liked)
    }

    private var availableScopes: [SearchScope] {
        startedLiked || context.scope == .liked
            ? [.everywhere, .library, .liked, .downloads]
            : [.everywhere, .library, .downloads]
    }

    private var activeQuery: MusicQuery {
        MusicQuery(query, context: context)
    }

    private var catalogueItems: [ShelfItem] {
        guard context.scope == .everywhere, let onlineResults else { return [] }
        return onlineResults.sections.flatMap(\.items).filter { $0.id != onlineResults.topResult?.id }
    }

    private var input: MusicQuery.Input {
        MusicQuery.Input(query: activeQuery, library: account.library.searchable, downloads: downloads.index,
                         liked: account.liked ?? [], catalogue: catalogueItems)
    }

    var body: some View {
        SteadyScrollView {
            VStack(alignment: .leading, spacing: 20) {
                controls
                if context.scope == .everywhere {
                    everywhereContent
                } else if !hits.isEmpty {
                    hitSections(hits, showMembershipBadges: false)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .shelfColumns($columns)
        .pageStatus { statusOverlay }
        .navigationTitle(query)
        .onChange(of: context.scope) { _, next in
            if next == .liked { startedLiked = true }
        }
        .task(id: [query, context.scope.label, context.filter?.rawValue ?? ""]) { await loadOnline() }
        .task(id: input) {
            let input = input
            let found = await input.hits()
            guard !Task.isCancelled else { return }
            hits = found
            searched = input
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Scope", selection: $context.scope) {
                ForEach(availableScopes, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    categoryChip(nil, title: String(localized: "All"))
                    ForEach(SearchFilter.allCases, id: \.self) { category in
                        categoryChip(category, title: category.rawValue.capitalized)
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func categoryChip(_ value: SearchFilter?, title: String) -> some View {
        let selected = context.filter == value
        return Button {
            context.filter = value
        } label: {
            Text(title)
                .font(.callout.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(selected ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.fill.tertiary),
                            in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var everywhereContent: some View {
        let personal = hits.filter { $0.inLibrary || $0.downloaded }
        let catalogue = hits.filter { !$0.inLibrary && !$0.downloaded }
        let awaitsTop = loadingOnline && context.filter == nil && !personal.isEmpty

        if onlineResults?.topResult != nil || awaitsTop { SearchTopResult(top: onlineResults?.topResult) }

        if !personal.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("In Your Library").font(.title2.bold())
                hitList(personal, showMembershipBadges: true)
            }
        }

        if let onlineError, !personal.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                Text("Offline — showing results from your library and downloads")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .help(onlineError)
        } else if loadingOnline, !awaitsTop, !personal.isEmpty {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Searching YouTube Music…").font(.callout).foregroundStyle(.secondary)
            }
        }

        if !catalogue.isEmpty {
            if !personal.isEmpty && context.filter != nil {
                VStack(alignment: .leading, spacing: 14) {
                    Text("YouTube Music").font(.title2.bold())
                    hitList(catalogue, showMembershipBadges: false)
                }
            } else {
                hitSections(catalogue, showMembershipBadges: false)
            }
        }
    }

    @ViewBuilder private var statusOverlay: some View {
        if hits.isEmpty, onlineResults?.topResult == nil {
            if let onlineError, context.scope == .everywhere {
                ContentUnavailableView("Search failed", systemImage: "magnifyingglass",
                                       description: Text(onlineError))
            } else if loadingOnline && context.scope == .everywhere || searched != input {
                ProgressView()
            } else {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    @ViewBuilder
    private func hitSections(_ list: [MusicHit], showMembershipBadges: Bool) -> some View {
        if context.filter != nil {
            hitList(list, showMembershipBadges: showMembershipBadges)
        } else {
            let groups = SearchHitGroup.grouped(list)
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.title).font(.title2.bold())
                    hitList(group.hits, showMembershipBadges: showMembershipBadges)
                }
            }
        }
    }

    @ViewBuilder
    private func hitList(_ list: [MusicHit], showMembershipBadges: Bool) -> some View {
        let trackHits = list.filter { $0.item.track != nil }
        let cardHits = list.filter { $0.item.track == nil }

        if !cardHits.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: columns),
                      alignment: .leading, spacing: 18) {
                ForEach(cardHits) { hit in
                    cardTile(hit, showMembershipBadges: showMembershipBadges)
                }
            }
        }

        if !trackHits.isEmpty {
            let tracks = trackHits.compactMap(\.item.track)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(trackHits) { hit in
                    if let track = hit.item.track {
                        Button { TrackActions.play(tracks, from: track, on: player) } label: {
                            HStack(spacing: 6) {
                                TrackRow(track: track)
                                if showMembershipBadges && hit.inLibrary {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .help("In Your Library")
                                        .accessibilityLabel("In Your Library")
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .modifier(TrackActions(tracks: tracks, start: track))
                        Divider()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cardTile(_ hit: MusicHit, showMembershipBadges: Bool) -> some View {
        let card = CardView(item: hit.item)
            .overlay(alignment: .topTrailing) {
                if showMembershipBadges && (hit.inLibrary || hit.downloaded) {
                    HStack(spacing: 4) {
                        if hit.inLibrary {
                            Image(systemName: "checkmark.circle.fill")
                                .help("In Your Library")
                                .accessibilityLabel("In Your Library")
                        }
                        if hit.downloaded {
                            Image(systemName: "arrow.down.circle.fill")
                                .help("Downloaded")
                                .accessibilityLabel("Downloaded")
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.6), in: .capsule)
                    .padding(6)
                }
            }

        PageLink(item: hit.item) { card }
    }

    private func loadOnline() async {
        onlineError = nil
        onlineResults = nil
        guard context.scope == .everywhere else {
            loadingOnline = false
            return
        }
        loadingOnline = true
        do {
            onlineResults = try await activeQuery.online(using: ytm)
            loadingOnline = false
        } catch is CancellationError {
            return
        } catch {
            onlineError = error.localizedDescription
            loadingOnline = false
        }
    }
}

/// Groups mixed search hits into display sections for the "All" category.
struct SearchHitGroup: Identifiable {
    enum Kind: String, CaseIterable {
        case artists, albums, playlists, songs, videos, podcasts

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

        static func of(_ item: ShelfItem) -> Kind? {
            switch item {
            case .artist: .artists
            case .album: .albums
            case .playlist(let p): p.browseID.hasPrefix("MPSP") ? .podcasts : .playlists
            case .track(let t): t.isVideo ? .videos : .songs
            case .button: nil
            }
        }
    }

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
        return Kind.allCases.compactMap { kind in
            guard let list = buckets[kind], !list.isEmpty else { return nil }
            return SearchHitGroup(kind: kind, hits: list)
        }
    }
}
