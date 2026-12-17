import SwiftUI
import YTMKit

/// An artist's or a channel's Videos, as in the design (A). Under Top songs, with the newest beside them: the next
/// four as 16:9 cards in a row. With no Top songs: the newest big, the next four two by two beside it. See all opens
/// every one of them: as a playlist where YouTube Music has one (an artist's), else under these (a channel's).
struct ArtistVideos: View {
    let shelf: Shelf
    let source: String
    /// The newest is beside Top songs, so only the next ones are here.
    let besideSongs: Bool
    /// Square cards across the page, as its other shelves have.
    let columns: Int
    @Environment(Player.self) private var player
    @Environment(\.playOrigin) private var origin
    @Environment(\.page) private var page
    @State private var isOpen = false
    /// The shelf's videos, and after them those only its `discography` has.
    @State private var loaded: [ShelfItem]?

    /// The newest and the next four: what's shown before See all.
    private static let lead = 5

    var body: some View {
        let videos = (loaded ?? shelf.items).compactMap(\.track)
        let next = Array(videos.prefix(Self.lead).dropFirst())
        if !besideSongs || !next.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                if besideSongs {
                    VStack(alignment: .leading, spacing: 12) {
                        header(shelf.title ?? "Videos")
                        cards(next, in: videos, across: 4)
                    }
                } else {
                    HStack(alignment: .top, spacing: 24) {
                        LatestVideo(videos: videos, source: source, startsRadio: shelf.playsAlone,
                                    heading: .system(size: 22, weight: .bold))
                            .frame(maxWidth: .infinity)
                        if !next.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                header(shelf.title ?? "Videos")
                                cards(next, in: videos, across: 2)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                if isOpen {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18),
                                             count: ShelfView.wideColumns(of: columns)),
                              alignment: .leading, spacing: 18) {
                        ForEach(videos.dropFirst(Self.lead)) { card($0, in: videos) }
                    }
                }
            }
            .task(id: isOpen) { await loadRest() }
        }
    }

    private func header(_ title: String) -> some View {
        HStack {
            Text(title).font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if shelf.fullList != nil || shelf.discography != nil || shelf.items.count > Self.lead {
                Button(action: seeAll) {
                    Text(isOpen ? "Show less" : "See all")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 12)
                }
                .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))
                .controlSize(.small)
            }
        }
    }

    private func cards(_ next: [Track], in videos: [Track], across: Int) -> some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 14) {
            ForEach(0..<(next.count + across - 1) / across, id: \.self) { row in
                let cells = Array(next.dropFirst(row * across).prefix(across))
                GridRow(alignment: .top) {
                    ForEach(cells) { card($0, in: videos) }
                    ForEach(cells.count..<across, id: \.self) { _ in   // a short row keeps the cards' width
                        Color.clear.gridCellUnsizedAxes(.vertical)
                    }
                }
            }
        }
    }

    private func card(_ video: Track, in videos: [Track]) -> some View {
        Button { play(video, in: videos) } label: {
            CardView(item: .track(video), aspectRatio: 16 / 9)
        }
        .buttonStyle(.plain)
        .modifier(TrackActions(tracks: videos, start: video))
    }

    private func seeAll() {
        if let all = shelf.fullList {
            page?.wrappedValue = .collection(all)
        } else {
            withAnimation(.smooth) { isOpen.toggle() }
        }
    }

    /// If it fails, the shelf's own ten stay open: Show less and See all ask again.
    private func loadRest() async {
        guard isOpen, loaded == nil else { return }
        try? await shelf.loadRest(onto: shelf.items) { loaded = $0 }
    }

    private func play(_ video: Track, in videos: [Track]) {
        if shelf.playsAlone {
            TrackActions.playRadio(from: video, on: player)
        } else {
            TrackActions.play(videos, from: video, on: player, source: source, origin: origin)
        }
    }
}
