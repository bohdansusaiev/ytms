import SwiftUI
import YTMKit

/// Explore, and the pages its buttons open (New releases, Charts, Moods & genres, one mood or
/// genre), as in the design: a heading, Explore's own buttons three across, songs as a numbered
/// chart two across, moods and genres as coloured chips, everything else as shelves.
struct BrowseView: View {
    let browseID: String
    let params: String?
    /// The heading, where the page has none of its own (Explore).
    let title: String?
    @State private var page: BrowsePage?
    @State private var error: String?
    @State private var columns = 6
    @Environment(Account.self) private var account
    private let kept: PageStore.Kept<BrowsePage>?
    private let era: Int

    init(browseID: String, params: String? = nil, title: String? = nil, kept: PageStore.Kept<BrowsePage>? = nil,
         era: Int = 0) {
        self.browseID = browseID
        self.params = params
        self.title = title
        self.kept = kept
        self.era = era
        _page = State(initialValue: kept?.page)
    }

    var body: some View {
        SteadyScrollView {
            // Not lazy: a page of a few shelves, as Search's.
            VStack(alignment: .leading, spacing: 24) {
                if let heading = title ?? page?.title {
                    Text(heading).font(.system(size: 28, weight: .heavy)).accessibilityAddTraits(.isHeader)
                }
                ForEach(page?.shelves ?? []) { shelf in
                    VStack(alignment: .leading) {
                        switch shelf.look {
                        case .buttons: ButtonShelf(shelf: shelf)
                        case .chart: ChartShelf(shelf: shelf)
                        case .cards: ShelfView(shelf: shelf, columns: columns)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)   // the width a lazy stack took: the columns go by it
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .shelfColumns($columns)
        .pageStatus {
            if let error {
                ContentUnavailableView("Couldn't load this page", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if page == nil {
                ProgressView()
            } else if page?.shelves.isEmpty == true {
                ContentUnavailableView("Nothing here yet", systemImage: "music.note")
            }
        }
        .task(id: [browseID, params]) { await load() }
    }

    private func load() async {
        guard page == nil || kept?.isFresh != true else { return }
        error = nil
        do {
            let new = try await ytm.browse(browseID, params: params)
            try Task.checkCancellation()
            account.pages.keep(.init(page: new, read: .now), as: .browse(browseID, params: params), era: era)
            if page?.shelves.says(theSameAs: new.shelves) != true { page = new }
        } catch is CancellationError {
        } catch where page != nil {   // last time's stays
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension Shelf {
    enum Look { case buttons, chart, cards }

    /// Buttons as chips, songs as a chart; videos, albums and the rest as cards.
    var look: Look {
        if items.allSatisfy({ $0.button != nil }) { return .buttons }
        let tracks = items.compactMap(\.track)
        return tracks.count == items.count && !tracks.allSatisfy(\.isVideo) ? .chart : .cards
    }
}
