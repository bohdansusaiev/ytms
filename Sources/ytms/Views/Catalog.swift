import SwiftUI
import YTMKit

/// The one YouTube Music client the app shares; in Restricted Mode from its first request when
/// Settings › Account has it on.
/// For the country the Mac is set to: its charts and what's new there. In English, as pages are read by its words.
let ytm = YTMClient(gl: Locale.current.region?.identifier ?? "US",
                    restrictedMode: UserDefaults.standard.bool(forKey: "restrictedMode"),
                    visitors: VisitorStore(load: { UserDefaults.standard.data(forKey: "visitor") },
                                           save: { UserDefaults.standard.set($0, forKey: "visitor") }))

extension [Thumbnail] {
    /// The smallest thumbnail at least `pixels` wide, else the largest there is.
    func url(atLeast pixels: Int) -> URL? {
        let sorted = self.sorted { $0.width < $1.width }
        return (sorted.first { $0.width >= pixels } ?? sorted.last)?.url
    }
}

extension QueueItem {
    init(_ track: Track) {
        self.init(videoID: track.videoID, title: track.title,
                  artist: track.artists.map(\.name).joined(separator: ", "),
                  artistID: track.artists.lazy.compactMap(\.browseID).first,
                  albumID: track.album?.browseID, album: track.album?.name,
                  artworkURL: track.thumbnails.url(atLeast: 120),
                  duration: track.duration, isVideo: track.isVideo, isEpisode: track.isEpisode)
    }
}

extension Track {
    /// A queued song as a track, as far as the queue knows it: for dragging the one that's playing.
    init(_ item: QueueItem) {
        self.init(videoID: item.videoID, title: item.title,
                  artists: [BrowseLink(name: item.artist, browseID: item.artistID)],
                  album: item.album.map { BrowseLink(name: $0, browseID: item.albumID) }, duration: item.duration,
                  thumbnails: item.artworkURL.map { [Thumbnail(url: $0, width: 120, height: 120)] } ?? [],
                  isExplicit: false, isVideo: item.isVideo)
        isEpisode = item.isEpisode
    }
}

extension ShelfItem {
    var track: Track? { if case .track(let t) = self { t } else { nil } }

    /// What Recently played keeps for a play from here that starts with `start`: from an album, the
    /// song, which is what you'd come back for; a playlist or an artist itself.
    func played(starting start: Track) -> ShelfItem {
        if case .album = self { .track(start) } else { self }
    }

    var title: String {
        switch self {
        case .track(let t): t.title
        case .album(let a): a.title
        case .playlist(let p): p.title
        case .artist(let a): a.name
        case .button(let b): b.title
        }
    }

    var subtitle: String {
        switch self {
        case .track(let t): t.note ?? t.artists.map(\.name).joined(separator: ", ")
        case .album(let a): a.subtitle
        case .playlist(let p): p.subtitle
        case .artist(let a): a.subtitle
        case .button: ""
        }
    }

    var thumbnails: [Thumbnail] {
        switch self {
        case .track(let t): t.thumbnails
        case .album(let a): a.thumbnails
        case .playlist(let p): p.thumbnails
        case .artist(let a): a.thumbnails
        case .button: []
        }
    }

    var isArtist: Bool { if case .artist = self { true } else { false } }
    var button: BrowseButton? { if case .button(let b) = self { b } else { nil } }

    /// The page a card opens; nil for songs, which play.
    var page: SidebarItem? {
        switch self {
        case .playlist(let p) where DownloadID.isLocal(p.browseID): .downloads
        case .artist(let a) where DownloadID.isLocal(a.browseID): .downloads
        case .album(let a): .collection(a.browseID)
        case .playlist(let p): p.browseID == "VLLM" ? .liked : .collection(p.browseID)
        case .artist(let a): .artist(a.browseID)
        case .button(let b): .browse(b.browseID, params: b.params)
        case .track: nil
        }
    }
}

/// A card that opens its album, playlist or artist; from Now Playing's Related tab, Now Playing steps aside for it.
struct PageLink<Label: View>: View {
    let item: ShelfItem
    @ViewBuilder let label: Label
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying

    var body: some View {
        Button(action: open) { label }
            .buttonStyle(.plain)
            .contextMenu { LibraryMenu(item: item) }
    }

    private func open() {
        guard let target = item.page else { return }
        showsNowPlaying?.wrappedValue = false
        page?.wrappedValue = target
    }
}

extension EnvironmentValues {
    /// The album, playlist or artist a page plays from, for Recently played; nil where songs play on their own.
    @Entry var playOrigin: ShelfItem?
}

/// Plays `tracks` from `start`, and puts the song menu on right-click; `start` drags, onto a playlist.
struct TrackActions: ViewModifier {
    let tracks: [Track]
    let start: Track

    func body(content: Content) -> some View {
        content
            .contextMenu { SongMenu(track: start) }
            .songDrag { [start] }
    }

    /// Clicking the song that's playing pauses or resumes it, as its bars show; it doesn't start over.
    /// It goes into Recently played as `origin` (an album's as the song), or as itself on its own.
    static func play(_ tracks: [Track], from start: Track, on player: Player, source: String? = nil,
                     origin: ShelfItem? = nil) {
        if player.current?.videoID == start.videoID { return player.togglePlay() }
        player.play(tracks.map(QueueItem.init), startingAt: tracks.firstIndex(of: start) ?? 0, from: source,
                    recording: origin?.played(starting: start) ?? .track(start))
    }

    /// Plays `start` with songs like it after it, as YouTube Music's Home does: its radio, which
    /// Autoplay keeps going. The song starts at once; its radio fills Up Next when it comes.
    static func playRadio(from start: Track, on player: Player) {
        if player.current?.videoID == start.videoID { return player.togglePlay() }
        let seed = QueueItem(start)
        player.play([seed], from: "\(start.title) Radio", recording: .track(start))
        Task { await player.playRadio(from: seed) }
    }
}

/// A square card (round for artists) with a title and subtitle under it. A video's 16:9 picture
/// sits in the square over a blurred copy of itself, with its length in the corner.
struct CardView: View {
    let item: ShelfItem
    /// A fixed width; nil fills the grid column.
    var size: CGFloat?
    /// Width over height of the picture: square, or 16:9 for a video shown big.
    var aspectRatio: CGFloat = 1
    /// The title and subtitle's: centred under the Library's round artists.
    var alignment: HorizontalAlignment = .leading
    /// Hides the subtitle line (used for Library Artists when not sorted by Most songs).
    var hidesSubtitle = false
    /// Off where something over the card lifts with it: then the two go in one `CardHover`.
    var lifts = true

    var body: some View {
        VStack(alignment: alignment, spacing: 5) {
            Color.clear
                .aspectRatio(aspectRatio, contentMode: .fit)
                .overlay { art }
                .clipShape(item.isArtist ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 8)))
            VStack(alignment: alignment, spacing: 5) {
                // A wide card's title has two lines: episodes differ only at its end ("… 621 with Anyasa").
                Text(item.title).fontWeight(.semibold).lineLimit(aspectRatio > 1 ? 2 : 1)
                if !hidesSubtitle {
                    Text(item.subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1).padding(.top, -3)
                }
            }
            // As tall with one line as with two: a lazy grid of every video keeps guessing at rows that differ.
            .frame(minHeight: aspectRatio > 1 ? 49 : nil, alignment: .top)
        }
        .frame(width: size)
        .modifier(CardHover(isOn: lifts))
    }

    @ViewBuilder private var art: some View {
        let url = item.thumbnails.url(atLeast: 400)
        // A video's own 16:9 picture: YouTube Music often lists it as a square crop.
        if let track = item.track, track.isVideo {
            let url = URL(string: "https://i.ytimg.com/vi/\(track.videoID)/mqdefault.jpg")
            // Each layer bounded by Color.clear: a filled image draws past its own frame. Both layers share
            // one download and decode (Covers), the blurred backdrop flattened for 120 Hz scrolling.
            ZStack {
                Color.clear
                    .overlay { ArtworkView(url: url, size: .card) }
                    .scaleEffect(1.3)
                    .blur(radius: 16)
                    .brightness(-0.25)
                    .drawingGroup()
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { ArtworkView(url: url, size: .card) }
                    .clipped()
            }
            .background(.black)
            .overlay(alignment: .bottomTrailing) {
                if let duration = item.track?.duration {
                    Text(timeText(duration))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.black.opacity(0.65), in: .rect(cornerRadius: 5))
                        .padding(6)
                }
            }
        } else if url == nil, item.page == .liked {
            LikedSongsCover()
        } else {
            // A row's artist picture (the Library's) is at most 120 px: ask for the card's size.
            ArtworkView(url: item.isArtist ? url?.artwork(size: 400) : url, size: .card)
        }
    }
}

/// Lifts a card a little under the pointer, with a springy settle.
struct CardHover: ViewModifier {
    var isOn = true
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let lifted = isOn && hovering && !reduceMotion
        content
            // Only the card's own frame takes the pointer (and clicks): its filled picture runs past
            // it, invisibly once clipped, and stole the hover from the card before.
            .contentShape(.rect)
            .scaleEffect(lifted ? 1.025 : 1)
            .offset(y: lifted ? -3 : 0)
            .animation(.spring(duration: 0.45, bounce: 0.4), value: hovering)
            .onRestingHover { hovering = $0 }
    }
}

/// One song as a row: cover (with bars while it plays), title, artist and album, length.
struct TrackRow: View {
    let track: Track
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("accent") private var accent = AccentChoice.red

    var body: some View {
        let isCurrent = player.current?.videoID == track.videoID
        HStack(spacing: 11) {
            ArtworkView(url: track.thumbnails.url(atLeast: 80), size: .row)
                .frame(width: 40, height: 40)
                .playingBars(isCurrent, isPlaying: player.isPlaying)
                .clipShape(.rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .fontWeight(.medium)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(accent.accessibleText(for: colorScheme))
                                               : AnyShapeStyle(.primary))
                Text(([track.artists.map(\.name).joined(separator: ", ")] + [track.album?.name].compactMap { $0 })
                        .joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if track.isExplicit {
                Image(systemName: "e.square.fill").foregroundStyle(.secondary).accessibilityLabel("Explicit")
            }
            DownloadedBadge(videoID: track.videoID)
            if let duration = track.duration {
                Text(timeText(duration)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
        .contentShape(.rect)
        .modifier(RowHighlight(isCurrent: isCurrent))
    }
}

extension Shelf {
    /// The playlist (`VL…`) of everything the shelf has, which its See all opens; nil where it only
    /// unfolds.
    var fullList: String? {
        guard let id = seeAll?.browseID, id.hasPrefix("VL") else { return nil }
        return id
    }

    /// The page of everything an artist's or a channel's shelf has the first ten of: every album or single (`MPAD…`),
    /// or a channel's videos, playlists or episodes (its own `UC…`, with params). See all unfolds it in place. Other
    /// pages (Home's, Explore's) aren't loaded: theirs unfolds what's here.
    var discography: SeeAll? {
        seeAll.flatMap { page in
            page.browseID.hasPrefix("MPAD") || page.browseID.hasPrefix("UC") && page.params != nil ? page : nil
        }
    }

    /// Adds the rest of the `discography` to `items`, showing each page as it comes. What's in `items` already isn't
    /// added twice.
    @MainActor func loadRest(onto items: [ShelfItem], show: ([ShelfItem]) -> Void) async throws {
        guard let discography else { return }
        var items = items, token: String?
        // ponytail: up to 50 pages of a hundred, one after another, as LibraryView; load on scroll if an artist
        // has more (Bach's singles are 34).
        for _ in 0..<50 {
            let page = try await ytm.discography(discography, continuation: token)
            try Task.checkCancellation()
            items = (items + page.items).uniqued(by: \.id)
            show(items)
            token = page.continuation
            if token == nil { break }
        }
    }

    // ponytail: told by See all, not by each link's playlistId; read the links if a shelf ever disagrees.
    /// Videos that YouTube Music plays one at a time, with their radio after (Autoplay), as their links carry no
    /// list: a channel's Videos, Live performances, Latest episodes. An artist's Videos, with a playlist of all of
    /// them, play as that list.
    var playsAlone: Bool { fullList == nil }
}

/// A Home shelf in one of three looks: songs as rows three across (Quick picks) with Play All,
/// mixes as wide cards, anything else as one row of square cards that See All opens out, or opens
/// as the playlist of all of them (an artist's Videos).
struct ShelfView: View {
    let shelf: Shelf
    /// A small line above the title (Home's greeting).
    var eyebrow: String?
    var columns = 6
    /// Cards whatever it holds: not Quick picks' rows, nor mixes' wide cards (Recently played).
    var cardsOnly = false
    /// A song clicked here plays with its radio after it, not with the shelf's other songs (Home's).
    var startsRadio = false
    /// Videos as 16:9 cards, fewer across (an artist's Live performances, a channel's Latest episodes).
    var wide = false
    @Environment(Player.self) private var player
    @Environment(\.playOrigin) private var origin
    @Environment(\.page) private var page
    @State private var unfolding = Unfolding.closed
    /// The shelf's items, and after them those only its `discography` has, as they load.
    @State private var loaded: [ShelfItem]?
    @State private var isComplete = false

    private enum Unfolding {
        /// `cutShort`: opened out, but the rest failed to load, so See all is offered again.
        case closed, open, cutShort
    }

    private var items: [ShelfItem] { loaded ?? shelf.items }
    private var hasMore: Bool { shelf.discography != nil && !isComplete }
    private var perRow: Int { wide ? Self.wideColumns(of: columns) : columns }

    /// Cards across a page `width` wide: one per 160 pt, but no more than the 10 a shelf mostly holds,
    /// so on a wide screen they grow instead of leaving the row's end empty.
    nonisolated static func columns(across width: CGFloat) -> Int {
        min(10, max(3, Int((width + 18) / 160)))
    }

    /// 16:9 cards across, where there'd be `columns` square ones.
    static func wideColumns(of columns: Int) -> Int { max(2, columns * 2 / 3) }

    var body: some View {
        let tracks = shelf.items.compactMap(\.track)
        let songs = !cardsOnly && !tracks.isEmpty && tracks.count == shelf.items.count && !tracks.allSatisfy(\.isVideo)
        VStack(alignment: .leading, spacing: songs ? 6 : 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    if let eyebrow {
                        Text(eyebrow).font(.callout).textCase(.uppercase).kerning(0.7).foregroundStyle(.secondary)
                    }
                    if let title = shelf.title {
                        Text(title).font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
                    }
                }
                Spacer()
                if songs {
                    Button("Play All", systemImage: "play.fill") {
                        player.play(tracks.map(QueueItem.init), from: shelf.title, recording: origin)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                } else if !isMixes, shelf.fullList != nil || hasMore || items.count > perRow {
                    Button(action: seeAll) {
                        Text(unfolding == .open ? "Show less" : "See all")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 12)
                    }
                    .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))   // plain glass: not the accent
                }
            }
            .controlSize(.small)
            if songs {
                songRows(tracks)
            } else if isMixes {
                mixes
            } else {
                cards(tracks)
                    .task(id: unfolding) { await loadRest() }
            }
        }
    }

    private func seeAll() {
        if let fullList = shelf.fullList {
            page?.wrappedValue = .collection(fullList)
        } else {
            withAnimation(.smooth) { unfolding = unfolding == .open ? .closed : .open }
        }
    }

    /// Opened out, the rest of the `discography`, each page shown as it comes. Show less, or leaving the page, stops
    /// it; See all then starts it over, as what's here already isn't added twice.
    private func loadRest() async {
        guard unfolding == .open, hasMore else { return }
        do {
            try await shelf.loadRest(onto: items) { loaded = $0 }
            isComplete = true
        } catch {
            if !Task.isCancelled { unfolding = .cutShort }
        }
    }

    /// A song clicked here: with its radio on Home, else with the shelf's songs.
    private func play(_ track: Track, in tracks: [Track]) {
        if startsRadio {
            TrackActions.playRadio(from: track, on: player)
        } else {
            TrackActions.play(tracks, from: track, on: player, source: shelf.title, origin: origin)
        }
    }

    /// Mixed for you: playlists named "… Mix".
    private var isMixes: Bool {
        !cardsOnly && shelf.items.allSatisfy { item in
            if case .playlist(let p) = item { p.title.localizedCaseInsensitiveContains("mix") } else { false }
        }
    }

    private func songRows(_ tracks: [Track]) -> some View {
        ScrollView(.horizontal) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(52), spacing: 0), count: min(3, tracks.count)),
                      spacing: 16) {
                ForEach(tracks) { track in
                    Button {
                        play(track, in: tracks)
                    } label: {
                        TrackRow(track: track)
                    }
                    .buttonStyle(.plain)
                    .modifier(TrackActions(tracks: tracks, start: track))
                    .containerRelativeFrame(.horizontal, count: 3, spacing: 16)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.never)
    }

    private var mixes: some View {
        let count = max(2, columns - 1)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: count), spacing: 16) {
            ForEach(shelf.items.prefix(count)) { item in
                PageLink(item: item) { MixCard(item: item) }
            }
        }
    }

    private func cards(_ tracks: [Track]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: perRow),
                  alignment: .leading, spacing: 18) {
            ForEach(unfolding == .closed ? Array(items.prefix(perRow)) : items) { item in
                VStack {   // one view per item, whichever kind: keeps the lazy grid's fast path
                    if let track = item.track {
                        Button {
                            play(track, in: tracks)
                        } label: {
                            CardView(item: item, aspectRatio: wide ? 16 / 9 : 1)
                        }
                        .buttonStyle(.plain)
                        .modifier(TrackActions(tracks: tracks, start: track))
                    } else {
                        PageLink(item: item) { CardView(item: item) }
                    }
                }
            }
        }
    }
}
