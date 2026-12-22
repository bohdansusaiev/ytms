import SwiftUI
import YTMKit

/// Playlists: Liked Songs, then every playlist the account has, its own and the ones it saved, as a grid of covers.
/// They're the sidebar's, already here: the page and its orders ask YouTube Music for nothing.
struct PlaylistsView: View {
    @Environment(Account.self) private var account
    @Environment(Player.self) private var player
    @Environment(\.page) private var page
    @Environment(\.newPlaylist) private var newPlaylist
    /// The order last picked here, by its title; nil for YouTube Music's. The key has no dot: with one, a pick
    /// doesn't reach the page.
    @AppStorage("playlistsOrder") private var picked: String?
    /// The playlist whose songs are on their way, from its play button. Another one's button takes over.
    @State private var starting: (id: String, task: Task<Void, Never>)?

    /// With the count where the account's own playlists have theirs, once it's known.
    private var likedSongs: PlaylistCard {
        let count = account.liked.map { AttributedString(localized: "^[\($0.count) song](inflect: true)") }
        return PlaylistCard(browseID: "VLLM", title: String(localized: "Liked Songs"),
                            subtitle: count.map { String($0.characters) } ?? String(localized: "Auto playlist"),
                            thumbnails: [])
    }

    /// YouTube Music's order, which only it knows, and the two by name.
    private var sorts: [String] {
        [account.playlistOrder ?? "Recently saved", "A to Z", "Z to A"].uniqued(by: \.self)
    }

    private var sort: String? { picked.flatMap { sorts.contains($0) ? $0 : nil } ?? sorts.first }

    var body: some View {
        let playlists = account.playlists
        SteadyScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if account.isSignedIn, !playlists.isEmpty {
                    controls(count: playlists.count)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 18, alignment: .top)],
                              alignment: .leading, spacing: 22) {
                        card(likedSongs)
                        ForEach(LibraryFilter.sorted(playlists.map { .playlist($0) }, by: sort)) { item in
                            if case .playlist(let playlist) = item { card(playlist) }
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .pageStatus { status }
        .navigationTitle("Playlists")
    }

    private var header: some View {
        HStack {
            Text("Playlists")
                .font(.system(size: 28, weight: .heavy))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if account.isSignedIn {
                Button("New Playlist", systemImage: "plus") { newPlaylist?.wrappedValue = NewPlaylistRequest() }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .fontWeight(.semibold)
            }
        }
    }

    private func controls(count: Int) -> some View {
        HStack(spacing: 16) {
            Spacer()
            Text("^[\(count) playlist](inflect: true)").foregroundStyle(.secondary).monospacedDigit()
            LibrarySortPicker(sorts: sorts, title: \.self, selection: Binding { sort } set: { picked = $0 })
        }
    }

    private func card(_ playlist: PlaylistCard) -> some View {
        PlaylistCoverCard(playlist: playlist, isStarting: starting?.id == playlist.browseID) { play(playlist) }
    }

    @ViewBuilder private var status: some View {
        if !account.isSignedIn {
            ContentUnavailableView("Sign in to see your library", systemImage: "person.crop.circle",
                                   description: Text("Use the account button in the toolbar."))
        } else if account.playlists.isEmpty {
            if account.isLoadingLibrary || account.isRefreshingPlaylists {
                ProgressView()
            } else {
                ContentUnavailableView {
                    Label("No playlists yet", systemImage: "music.note.list")
                } description: {
                    Text("Make one with New Playlist. Made one on your phone or the web? Refresh to see it here.")
                } actions: {
                    Button("Refresh Playlists") { Task { await account.refreshPlaylists() } }
                }
            }
        }
    }

    /// Plays it without opening its page: from its first songs, a long one's rest joining as they come.
    private func play(_ playlist: PlaylistCard) {
        starting?.task.cancel()
        let id = playlist.browseID
        starting = (id, Task {
            defer { if starting?.id == id, !Task.isCancelled { starting = nil } }
            do {
                if id == likedSongs.browseID {
                    if account.liked == nil { try await account.loadLiked() }
                    playLiked()
                } else {
                    let target = try await ytm.open(playlist: id)
                    try Task.checkCancellation()
                    target.perform(.play, on: player) { page?.wrappedValue = $0 }   // an empty one opens
                }
            } catch YTMError.gone {
                GonePage(player: player, account: account, page: nil).leave(id)
            } catch {
                if !Task.isCancelled { account.fail("play \(id)", error) }
            }
        })
    }

    private func playLiked() {
        guard let songs = account.liked, let first = songs.first else {
            page?.wrappedValue = .liked
            return
        }
        // As Liked Songs' own Play records it.
        let liked = PlaylistCard(browseID: "VLLM", title: String(localized: "Liked Songs"),
                                 subtitle: String(localized: "Auto playlist"), thumbnails: first.thumbnails)
        player.play(songs.map(QueueItem.init), from: liked.title, recording: .playlist(liked))
    }
}

/// A playlist's card with a play button on its cover: under the pointer, with the keyboard on it, while its songs
/// load, or always with VoiceOver or Switch Control. The rest of the card opens the playlist.
private struct PlaylistCoverCard: View {
    let playlist: PlaylistCard
    let isStarting: Bool
    let play: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var hovering = false
    /// Its play button is made once it could be wanted, and stays, to fade out: one on every card slows scrolling.
    @State private var wasHovered = false
    @FocusState private var focused: Bool

    private var showsPlay: Bool { hovering || focused || isStarting || voiceOver || switchControl }

    var body: some View {
        PageLink(item: .playlist(shown)) { CardView(item: .playlist(shown), lifts: false) }
            .overlay(alignment: .top) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)   // the cover's place
                    .overlay(alignment: .bottomTrailing) {
                        if wasHovered || showsPlay || NSApp?.isFullKeyboardAccessEnabled == true {
                            playButton.padding(8)
                        }
                    }
            }
            .modifier(CardHover())
            .onRestingHover {
                hovering = $0
                if $0 { wasHovered = true }
            }
    }

    private var playButton: some View {
        Button("Play \(playlist.title)", systemImage: "play.fill", action: play)
            .labelStyle(.iconOnly)
            .font(.system(size: 14))
            .opacity(isStarting ? 0 : 1)
            .overlay { if isStarting { ProgressView().controlSize(.small) } }
            .buttonStyle(GlyphButtonStyle(size: 36, onGlass: showsPlay))   // glass on every card's is slow
            .focused($focused)
            .opacity(showsPlay ? 1 : 0)
    }

    /// One of the account's own says how many songs it has, not whose it is too: they're all theirs.
    private var shown: PlaylistCard {
        guard playlist.isEditable, let count = playlist.subtitle.split(separator: " • ").last else { return playlist }
        return PlaylistCard(browseID: playlist.browseID, title: playlist.title, subtitle: String(count),
                            thumbnails: playlist.thumbnails, isEditable: true)
    }
}
