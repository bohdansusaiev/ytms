import SwiftUI
import YTMKit

/// Home: mood chips, then shelves; more shelves load as you reach the end.
struct HomeView: View {
    let owner: HomeFeed.Owner
    @State private var chips: [MoodChip]
    @State private var chip: MoodChip?
    @State private var shelves: [Shelf]
    @State private var continuation: String?
    @State private var error: String?
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    /// Cards across, from the width: six in a 1280-pt window (988 pt of page).
    @State private var columns = 6

    /// Opens on `feed`, the last one read, if there is one.
    init(owner: HomeFeed.Owner, feed: HomeFeed?) {
        self.owner = owner
        _chips = State(initialValue: feed?.chips ?? [])
        _shelves = State(initialValue: feed?.shelves ?? [])
        _continuation = State(initialValue: feed?.continuation)
    }

    /// Requests go as `owner` by now: at launch, ytms may still be signing back in.
    private var isReady: Bool { account.identity == owner.identity }

    var body: some View {
        SteadyScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if !chips.isEmpty { chipRow }
                // Kept on this Mac, so it's there at once; with nothing played yet, it isn't.
                if !recent.isEmpty {
                    ShelfView(shelf: Shelf(title: "Recently played", items: recent), eyebrow: greeting,
                              columns: columns, cardsOnly: true, startsRadio: true)
                    if shelves.isEmpty { feedStatus.frame(maxWidth: .infinity).padding(.top, 40) }
                }
                ForEach(shelves) { shelf in
                    let first = recent.isEmpty && shelf.id == shelves.first?.id
                    ShelfView(shelf: shelf, eyebrow: first ? greeting : nil, columns: columns, startsRadio: true)
                        .task(id: isReady) { if shelf.id == shelves.last?.id { await loadMore() } }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .shelfColumns($columns)
        .pageStatus {
            if recent.isEmpty, shelves.isEmpty { feedStatus }   // with Recently played up, it goes under it
        }
        .navigationTitle(chip?.title ?? "Home")
        .task(id: [chip, isReady] as [AnyHashable]) { await load() }
    }

    private var recent: [ShelfItem] { chip == nil ? player.recent.items : [] }

    /// Home's feed loading, or why it didn't.
    @ViewBuilder private var feedStatus: some View {
        if let error {
            ContentUnavailableView("Couldn't load Home", systemImage: "wifi.exclamationmark", description: Text(error))
        } else if shelves.isEmpty {
            ProgressView()
        }
    }

    private var chipRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.params) { item in
                    Toggle(item.title, isOn: $chip[selects: item])
                        .toggleStyle(ChipStyle())
                }
            }
        }
        .scrollIndicators(.never)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    private func load() async {
        error = nil
        let kept = chip == nil ? account.library.homeFeed(of: owner) : nil
        shelves = kept?.shelves ?? []
        continuation = kept?.continuation
        guard isReady, kept?.isFresh != true else { return }
        do {
            let page = try await ytm.home(chip: chip)
            try Task.checkCancellation()   // another account's or chip's by now
            if chip == nil {
                chips = page.chips
                let feed = HomeFeed(chips: page.chips, shelves: page.shelves, continuation: page.continuation)
                account.library.keepHome(feed, of: owner)
            }
            // Lay out the incoming shelves without animating the nested grids' placement.
            shelves = page.shelves
            continuation = page.continuation
        } catch {
            self.error = error.localizedDescription   // seen only with no shelves up: a kept feed stays
        }
    }

    private func loadMore() async {
        guard isReady, let token = continuation, let last = shelves.last?.id else { return }
        continuation = nil
        do {
            let page = try await ytm.home(continuation: token)
            guard shelves.last?.id == last else { return }   // another feed since: a chip's, or read again
            shelves += page.shelves
            continuation = page.continuation
            if chip == nil, var kept = account.library.homeFeed(of: owner) {
                kept.shelves = shelves
                kept.continuation = continuation
                account.library.keepHome(kept, of: owner)
            }
        } catch {
            guard shelves.last?.id == last else { return }
            continuation = token   // tried again when the last shelf next appears
        }
    }
}

extension Optional where Wrapped: Hashable {
    /// Whether this holds `value`; setting true selects it, false clears it. For one-of-many toggles.
    subscript(selects value: Wrapped) -> Bool {
        get { self == value }
        set { self = newValue ? value : nil }
    }
}

/// A mood chip: a soft capsule, filled with the text colour while it's chosen.
private struct ChipStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .fontWeight(.medium)
                .padding(.horizontal, 13)
                .frame(height: 28)
                .foregroundStyle(configuration.isOn ? AnyShapeStyle(Color.canvas) : AnyShapeStyle(TextOnGlass()))
                .background(configuration.isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.fill.tertiary), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}
