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
    @Environment(\.pageMargins) private var margins
    @State private var startedLiked: Bool
    @State private var top: ShelfItem?
    @State private var pages = SearchPages()
    @State private var moreFailed = false
    @State private var historyError: String?
    @State private var loadingOnline = false
    @State private var onlineError: String?
    @State private var columns = 6
    @State private var hits: [MusicHit] = []
    /// What `hits` are for.
    @State private var searched: MusicQuery.Input?
    @State private var expandedPreviews: Set<SearchScope> = []
    @State private var expandedGroups: Set<SearchFilter> = []
    @State private var expandedData: [SearchFilter: ExpandedGroup] = [:]
    @State private var loadingGroups: Set<SearchFilter> = []

    init(query: String, context: Binding<SearchContext>) {
        self.query = query
        _context = context
        _startedLiked = State(initialValue: context.wrappedValue.scope == .liked)
    }

    private var availableScopes: [SearchScope] {
        var scopes: [SearchScope] = [.everywhere, .library, .downloads]
        if account.isSignedIn || context.scope == .history { scopes.append(.history) }
        if startedLiked || context.scope == .liked { scopes.append(.liked) }
        return scopes
    }

    private var activeQuery: MusicQuery {
        MusicQuery(query, context: context)
    }

    private var input: MusicQuery.Input {
        MusicQuery.Input(query: activeQuery, library: account.library.searchable, downloads: downloads.index,
                         liked: account.liked ?? [], history: account.library.history ?? [])
    }

    var body: some View {
        SteadyScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if context.scope == .everywhere {
                    everywhereContent
                } else if !hits.isEmpty {
                    hitSections(hits)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .topBar(spacing: 12) {
            controls
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
                .padding(margins)
        }
        .id(context)
        .shelfColumns($columns)
        .pageStatus { statusOverlay }
        .navigationTitle(query)
        .onChange(of: context.scope) { _, next in
            if next == .history && context.filter != .songs && context.filter != .videos { context.filter = nil }
            if next == .liked { startedLiked = true }
        }
        .task(id: context) { await loadOnline() }
        .task(id: [context.scope, account.identity, account.restrictedMode] as [AnyHashable]) {
            guard account.isSignedIn, context.scope == .history || context.scope == .everywhere else { return }
            historyError = nil
            do {
                try await account.library.loadHistory()
            } catch {
                if !Task.isCancelled { historyError = error.localizedDescription }
            }
        }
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
                    let filters: [SearchFilter] = context.scope == .history ? [.songs, .videos] : SearchFilter.allCases
                    ForEach(filters, id: \.self) { category in
                        categoryChip(category, title: category.title)
                    }
                }
            }
            .contentMargins(.horizontal, 0, for: .scrollContent)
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
        let previews = SearchPreview.sections(hits, filter: context.filter, columns: columns)
        let awaitsTop = loadingOnline && context.filter == nil && !hits.isEmpty

        if top != nil || awaitsTop { SearchTopResult(top: top) }
        ForEach(previews) { preview in
            let expanded = expandedPreviews.contains(preview.id)
            let limit = preview.context.filter == .songs || preview.context.filter == .videos ? 24 : 30
            let hasMore = preview.allHits.count > limit
            heading(preview.context.localSectionTitle, canExpand: preview.showAll != nil, expanded: expanded) {
                togglePreview(preview.id)
            }
            let shown = expanded ? Array(preview.allHits.prefix(limit)) : preview.hits
            let seeAll = expanded && hasMore ? preview.showAll : nil
            hitList(shown, seeAll: seeAll, seeAllTitle: preview.context.localSectionTitle,
                    isArtistGrid: preview.context.filter == .artists)
        }

        if let onlineError, !hits.isEmpty {
            Label("Offline — showing results from your library, downloads and history", systemImage: "wifi.slash")
                .font(.callout)
                .foregroundStyle(.secondary)
                .help(onlineError)
        } else if loadingOnline, !awaitsTop, !hits.isEmpty {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Searching YouTube Music…").font(.callout).foregroundStyle(.secondary)
            }
        }

        let visible = Set(previews.flatMap(\.hits).map(\.id))
        let results = pages.hits.filter { !visible.contains($0.id) }
        if context.filter != nil, !hits.isEmpty, !results.isEmpty {
            Text("YouTube Music").font(.title2.bold())
        }
        hitSections(results)
        if let continuation = pages.continuation {
            if moreFailed {
                Button("Couldn’t load more results. Try Again") { moreFailed = false }
            } else {
                SearchFooter { await loadMore(continuation) }.id(continuation)
            }
        }
    }

    @ViewBuilder private var statusOverlay: some View {
        if hits.isEmpty, pages.hits.isEmpty, top == nil, pages.continuation == nil {
            if context.scope == .history && !account.isSignedIn {
                ContentUnavailableView("Sign in to search your history", systemImage: "clock")
            } else if let error = context.scope == .history ? historyError : onlineError {
                ContentUnavailableView("Search failed", systemImage: "magnifyingglass",
                                       description: Text(error))
            } else if loadingOnline || searched != input
                        || context.scope == .history && account.library.history == nil {
                ProgressView()
            } else {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    @ViewBuilder
    private func hitSections(_ list: [MusicHit]) -> some View {
        if context.filter != nil {
            hitList(list)
        } else {
            ForEach(SearchHitGroup.grouped(list)) { group in
                let target = SearchContext(filter: group.kind)
                let canExpand = context.scope == .everywhere
                let expanded = canExpand && expandedGroups.contains(group.kind)
                let data = expandedData[group.kind]
                let closed = canExpand ? group.hits.closed(columns: columns) : group.hits
                let shown = expanded ? data?.hits ?? group.hits : closed
                let seeAll = expanded && (data?.hasMore == true) ? target : nil
                heading(group.title, canExpand: canExpand, expanded: expanded) { toggleGroup(group) }
                hitList(shown, seeAll: seeAll, seeAllTitle: group.title, isArtistGrid: group.kind == .artists)
                if expanded, loadingGroups.contains(group.kind) {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private func hitList(_ list: [MusicHit], seeAll: SearchContext? = nil, seeAllTitle: String = "",
                         isArtistGrid: Bool = false) -> some View {
        let tracks = list.compactMap(\.item.track)
        let matches = list.filter { $0.item.track == nil }
        let leadsOn = seeAll != nil && tracks.isEmpty
        // With See all's card after them, whole rows.
        let cards = leadsOn ? matches.prefix(max(1, (matches.count + 1) / columns) * columns - 1) : matches[...]
        if !cards.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: columns),
                      alignment: .leading, spacing: 18) {
                ForEach(cards) { hit in
                    PageLink(item: hit.item) {
                        CardView(item: hit.item)
                            .modifier(SubscribedBadge(item: hit.item))
                            .overlay(alignment: .topTrailing) {
                                if hit.downloaded {
                                    Image(systemName: "arrow.down.circle.fill")
                                        .foregroundStyle(.white)
                                        .padding(4)
                                        .background(.black.opacity(0.6), in: .circle)
                                        .padding(6)
                                        .accessibilityLabel("Downloaded")
                                }
                            }
                    }
                }
                if let seeAll, leadsOn {
                    SearchSeeAllCard(title: seeAllTitle, isArtist: isArtistGrid) {
                        withAnimation(.smooth) { context = seeAll }
                    }
                }
            }
        }
        if !tracks.isEmpty {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(tracks, id: \.videoID) { track in
                    VStack(spacing: 4) {   // one view with its line: a lazy stack wants rows of one height
                        Button { TrackActions.play(tracks, from: track, on: player) } label: {
                            TrackRow(track: track)
                        }
                        .buttonStyle(.plain)
                        .modifier(TrackActions(tracks: tracks, start: track))
                        Divider()
                    }
                }
            }
            if let seeAll {
                seeAllLink(title: seeAllTitle, target: seeAll)
            }
        }
    }
}

private extension SearchView {
    func heading(_ title: String, canExpand: Bool, expanded: Bool, toggle: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            if canExpand {
                Button(action: toggle) {
                    Text(expanded ? "Show less" : "See all")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 12)
                }
                .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))
                .accessibilityLabel(expanded ? "Show fewer results for \(title)" : "See all results for \(title)")
            }
        }
    }

    func seeAllLink(title: String, target: SearchContext) -> some View {
        Button("See all") { withAnimation(.smooth) { context = target } }
            .buttonStyle(.plain)
            .font(.callout)
            .foregroundStyle(.secondary)
            .accessibilityLabel("See all results for \(title)")
    }

    func togglePreview(_ scope: SearchScope) {
        withAnimation(.smooth) {
            if expandedPreviews.remove(scope) != nil { return }
            expandedPreviews.insert(scope)
        }
    }

    func toggleGroup(_ group: SearchHitGroup) {
        let kind = group.kind
        if expandedGroups.contains(kind) {
            withAnimation(.smooth) { _ = expandedGroups.remove(kind) }
            return
        }
        withAnimation(.smooth) { _ = expandedGroups.insert(kind) }
        guard expandedData[kind] == nil, !loadingGroups.contains(kind) else { return }
        loadingGroups.insert(kind)
        let currentQuery = query
        let seed = group.hits
        Task { await loadExpandedGroup(kind, query: currentQuery, seed: seed) }
    }

    func loadExpandedGroup(_ kind: SearchFilter, query: String, seed: [MusicHit]) async {
        defer { loadingGroups.remove(kind) }
        let limit = kind.expandedLimit
        let filteredQuery = MusicQuery(query, context: SearchContext(scope: .everywhere, filter: kind))
        var indexByID: [String: Int] = [:]
        var merged = seed
        for (idx, hit) in merged.enumerated() { indexByID[hit.id] = idx }
        var hasMore = false
        do {
            var nextPage = try await filteredQuery.online(using: ytm)
            while let page = nextPage, !Task.isCancelled {
                let items = page.sections.flatMap(\.items)
                for hit in filteredQuery.results(library: [], downloads: [], catalogue: items) {
                    if let existing = indexByID[hit.id] {
                        merged[existing] = hit
                    } else if merged.count < limit {
                        indexByID[hit.id] = merged.count
                        merged.append(hit)
                    } else {
                        hasMore = true
                    }
                }
                if merged.count >= limit {
                    if page.continuation != nil { hasMore = true }
                    break
                }
                guard let token = page.continuation else { break }
                nextPage = try await ytm.search(continuation: token)
            }
            guard !Task.isCancelled else { return }
            withAnimation(.smooth) { expandedData[kind] = ExpandedGroup(hits: merged, hasMore: hasMore) }
        } catch {
            if !Task.isCancelled {
                // What came shows, and See all leads to the page that says what's wrong and tries again.
                withAnimation(.smooth) { expandedData[kind] = ExpandedGroup(hits: merged, hasMore: true) }
            }
        }
    }

    func loadOnline() async {
        onlineError = nil
        pages = SearchPages()
        top = nil
        moreFailed = false
        expandedGroups = []
        expandedData = [:]
        loadingGroups = []
        loadingOnline = context.scope == .everywhere
        guard loadingOnline else { return }
        do {
            let page = try await activeQuery.online(using: ytm)
            guard !Task.isCancelled, let page else { return }
            top = page.topResult
            pages.append(page, for: activeQuery)
        } catch {
            guard !Task.isCancelled else { return }
            onlineError = error.localizedDescription
        }
        loadingOnline = false
    }

    func loadMore(_ token: String) async {
        do {
            let page = try await ytm.search(continuation: token)
            guard !Task.isCancelled, token == pages.continuation else { return }
            pages.append(page, for: activeQuery)
        } catch {
            if !Task.isCancelled { moreFailed = true }
        }
    }
}
