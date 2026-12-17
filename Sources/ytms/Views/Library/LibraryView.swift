import SwiftUI
import YTMKit

/// Library › Albums or Artists: heading, contextual filters, Sort by at the row's end, and a grid of cards
/// (round, centred ones for artists). The first page shows while the rest loads in behind it.
struct LibraryView: View {
    let section: LibrarySection
    let title: LocalizedStringResource
    @Environment(Account.self) private var account
    /// The first page: how it can be sorted, and how it is.
    @State private var page: LibraryPage?
    @State private var items: [ShelfItem] = []
    /// What Sort by shows: the page's own order once it has loaded, then the one picked.
    @State private var sort: LibrarySort?
    /// The order to load; nil for YouTube Music's.
    @State private var requested: LibrarySort?
    /// An order was picked on this visit: what's kept is in another one.
    @State private var resorted = false
    @State private var error: String?
    @State private var filterSubscribed = false
    /// On for Albums: without it, every album one of the library's songs is from shows too.
    @State private var filterSaved: Bool
    @State private var groupByDate = false
    /// The order last picked here, by its title; empty for YouTube Music's own. The page opens in
    /// it: YouTube Music doesn't reliably keep a pick (it can keep a stray one instead).
    @AppStorage private var picked: String

    init(section: LibrarySection, title: LocalizedStringResource) {
        self.section = section
        self.title = title
        _filterSaved = State(initialValue: section == .albums)
        _picked = AppStorage(wrappedValue: "", "librarySort." + section.rawValue)
    }

    private var activeSortTitle: String? {
        sort?.title ?? page?.sort?.title
    }

    private var hidesArtistSubtitle: Bool {
        section == .artists && !LibraryFilter.showsArtistSongCount(for: activeSortTitle)
    }

    private var allowsDateGrouping: Bool {
        section == .albums && LibraryFilter.allowsDateGrouping(for: activeSortTitle)
    }

    private var displayedItems: [ShelfItem] {
        let base = items.isEmpty ? (account.library.sections[section] ?? []) : items
        switch section {
        case .artists:
            return LibraryFilter.artists(saved: base,
                                         subscribed: account.library.sections[.subscriptions] ?? [],
                                         onlySubscribed: filterSubscribed,
                                         onlySaved: filterSaved,
                                         sortTitle: activeSortTitle)
        case .albums:
            return LibraryFilter.albums(saved: base,
                                        songs: account.library.sections[.songs] ?? [],
                                        onlySaved: filterSaved,
                                        sortTitle: activeSortTitle)
        default:
            return base
        }
    }

    var body: some View {
        let visible = displayedItems
        SteadyScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(.system(size: 28, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                controls
                if allowsDateGrouping && groupByDate {
                    let groups = LibraryDateGroup.grouped(visible, dates: account.library.savedDates)
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(group.title)
                                .font(.title3.bold())
                                .foregroundStyle(.secondary)
                            cardGrid(group.items)
                        }
                    }
                } else {
                    cardGrid(visible)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .pageStatus { statusOverlay(visible: visible) }
        .navigationTitle(title)
        .task(id: requested) { await load() }
        .task(id: account.identity) { await loadSupportingSections() }
        .onChange(of: sort, resort)
        .onChange(of: account.library.edits[section]) { items = [] }   // the index has the change, these don't
    }

    private var controls: some View {
        HStack(spacing: 16) {
            if section == .artists {
                Toggle("Subscribed", isOn: $filterSubscribed)
                    .toggleStyle(.checkbox)
                Toggle("Saved to library", isOn: $filterSaved)
                    .toggleStyle(.checkbox)
            } else if section == .albums {
                Toggle("Saved to library", isOn: $filterSaved)
                    .toggleStyle(.checkbox)
                if allowsDateGrouping {
                    Toggle("Group by date", isOn: $groupByDate)
                        .toggleStyle(.checkbox)
                }
            }
            Spacer(minLength: 0)
            if let sorts = page?.sorts, !sorts.isEmpty {
                LibrarySortPicker(sorts: sorts, title: \.title, selection: $sort)
            }
        }
    }

    private func cardGrid(_ list: [ShelfItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 18)], alignment: .leading, spacing: 22) {
            ForEach(list) { item in
                PageLink(item: item) {
                    CardView(item: item,
                             alignment: item.isArtist ? .center : .leading,
                             hidesSubtitle: hidesArtistSubtitle)
                }
            }
        }
    }

    @ViewBuilder
    private func statusOverlay(visible: [ShelfItem]) -> some View {
        if !account.isSignedIn {
            ContentUnavailableView("Sign in to see your library", systemImage: "person.crop.circle",
                                   description: Text("Use the account button in the toolbar."))
        } else if let error, visible.isEmpty {
            ContentUnavailableView("Couldn't load this page", systemImage: "wifi.exclamationmark",
                                   description: Text(error))
        } else if page == nil && visible.isEmpty {
            ProgressView()
        } else if visible.isEmpty {
            ContentUnavailableView("Nothing here yet", systemImage: "music.note")
        }
    }

    /// A sort picked in the menu loads the page in it; the page naming its own order, or the one
    /// already loading, doesn't.
    private func resort() {
        guard let sort, sort != (requested ?? page?.sort) else { return }
        picked = sort.title
        resorted = true
        requested = sort
    }

    private func load() async {
        guard account.isSignedIn else { return }
        await account.libraryEditsDone()
        let edits = account.library.edits[section]
        let first: LibraryPage
        do {
            first = try await ytm.library(section, sort: requested)
        } catch {
            guard !Task.isCancelled else { return }   // another sort took over
            page = nil
            items = []
            self.error = error.localizedDescription
            return
        }
        if requested == nil, let wanted = first.sorts.first(where: { $0.title == picked }), wanted != first.sort {
            requested = wanted   // reloads in the order picked last time
            return
        }
        error = nil
        page = first
        sort = first.sort
        guard account.library.edits[section] == edits else { return }
        // What's kept from last time shows until all of it has come: cut to its first page, a page that's scrolled down
        // would jump up.
        let showsKept = !resorted && account.library.sections[section]?.isEmpty == false
        var all = first.items
        if !showsKept { items = all }
        var token = first.continuation
        // ponytail: up to 50 more pages, one after another, as CollectionView; load on scroll if
        // bigger libraries show up. One failing leaves what came.
        for _ in 0..<50 {
            guard let next = token, let more = try? await ytm.library(continuation: next), !Task.isCancelled
            else { break }
            guard account.library.edits[section] == edits else { return }
            all = (all + more.items).uniqued(by: \.id)   // one can come on two pages: a blank card
            if !showsKept { items = all }
            token = more.continuation
        }
        // Only a whole library goes in the index: what a short one lacks would count as newly saved the next time.
        if token == nil, !Task.isCancelled {
            account.library.replace(section, with: all, asOf: edits)
            items = []
        }
    }

    /// Ensures the companion section needed for union/intersection filters is populated.
    private func loadSupportingSections() async {
        guard account.isSignedIn else { return }
        let companion: LibrarySection? = switch section {
        case .artists: .subscriptions
        case .albums: .songs
        default: nil
        }
        guard let companion, account.library.sections[companion] == nil else { return }
        let edits = account.library.edits[companion]
        guard let loaded = try? await ytm.libraryItems(companion), !Task.isCancelled else { return }
        account.library.replace(companion, with: loaded, asOf: edits)
    }
}
