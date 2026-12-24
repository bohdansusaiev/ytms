import AppKit
import SwiftUI
import YTMKit

/// One of `SongTable`'s rows. Chosen, it takes the Mac's selection colour as AppKit draws it: the accent
/// with white text while the table has the keyboard, grey otherwise.
struct SongTableRow: View {
    let track: Track
    /// The album's track number; nil in a playlist's table.
    let number: Int?
    let tracks: [Track]
    let source: String
    let isSelected: Bool
    /// The table has the keyboard, in the active window.
    let isEmphasized: Bool
    /// The rows chosen, when this is one of several: its menus act on them all.
    let menuTracks: [Track]?
    let click: () -> Void
    /// Chooses the row, or not, leaving the others: VoiceOver's Select.
    let toggle: () -> Void
    /// On the account's own playlist: the rows its menus move and take out. The row has a handle then, and drags.
    var shaping: PlaylistRowShaping?
    /// The row picked up: the songs that go with it.
    let drag: () -> [Track]
    /// The account's own playlist it's in, and whether its rows move (Manual ordering).
    var playlist: String?
    var moves = false
    /// The table has an Album column.
    var albums = true
    @Environment(Player.self) private var player
    @Environment(\.playOrigin) private var origin
    @Environment(\.page) private var page
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @AppStorage("accent") private var accent = AccentChoice.red
    @State private var hovering = false
    /// Its "…" stays once shown: its menu can be open with the pointer gone from the row. So do its links.
    @State private var wasHovered = false

    var body: some View {
        let isCurrent = player.current?.videoID == track.videoID
        let likes = shaping?.songs.sortsByLikes == true
        HStack(spacing: 12) {
            Columns(widths: SongTable.columns(numbered: number != nil, handles: shaping != nil, albums: albums,
                                              likes: likes)) {
                if let shaping {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.tertiary)
                        .opacity(shaping.songs.canMove ? 1 : 0)   // sorted: no handles, their column kept
                        .help("Drag to reorder")
                        .accessibilityHidden(true)
                }
                if let number {
                    ZStack(alignment: .trailing) {
                        Text(number, format: .number).monospacedDigit().foregroundStyle(.secondary)
                            .opacity(isCurrent ? 0 : 1)
                        if isCurrent { EqualizerBars(isPlaying: player.isPlaying) }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    titleCell(title(isCurrent))
                } else {
                    titleCell(HStack(spacing: 10) {
                        ArtworkView(url: track.thumbnails.url(atLeast: 80), size: .row)
                            .frame(width: SongTable.coverSize, height: SongTable.coverSize)
                            .playingBars(isCurrent, isPlaying: player.isPlaying)
                            .clipShape(.rect(cornerRadius: 5))
                        title(isCurrent)
                    })
                    artistLinks.foregroundStyle(.secondary)
                    if albums { albumLink.foregroundStyle(.secondary) }
                }
                if likes, let shaping { SongLikes(songs: shaping.songs, videoID: track.videoID) }
                HStack(spacing: 6) {
                    DownloadedBadge(videoID: track.videoID)
                    Text(track.duration.map(timeText) ?? "")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .lineLimit(1)
            // An AppKit button, a good part of what a row costs to build: only once the row needs it.
            if wasHovered || isCurrent || voiceOver {
                Menu {
                    menu.environment(\.playlistRowShaping, shaping)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .labelStyle(.iconOnly)
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .opacity(hovering || isCurrent ? 1 : 0)
            } else {
                Color.clear.frame(width: 24)
            }
        }
        .font(.system(size: SongTable.textSize))
        .padding(.horizontal, 10)
        .frame(height: SongTable.rowHeight(numbered: number != nil))
        .foregroundStyle(isSelected && isEmphasized ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(background(isCurrent), in: .rect(cornerRadius: 7))
        .contentShape(.rect)
        .onTapGesture(perform: click)
        .onRestingHover {
            hovering = $0
            if $0 { wasHovered = true }
        }
        .contextMenu { menu.environment(\.playlistRowShaping, shaping.map { PlaylistRowShaping(songs: $0.songs,
                                                                                              chosen: $0.chosen,
                                                                                              showsKeys: true) }) }
        .songDrag(from: playlist, moves: moves, drag)
    }

    /// Several rows chosen, this among them: theirs; otherwise this song's.
    @ViewBuilder private var menu: some View {
        if let menuTracks { SongsMenu(tracks: menuTracks) } else { SongMenu(track: track) }
    }

    private func background(_ isCurrent: Bool) -> AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(Color(nsColor: isEmphasized ? .selectedContentBackgroundColor
                                                             : .unemphasizedSelectedContentBackgroundColor))
        }
        return isCurrent ? AnyShapeStyle(.fill.tertiary) : hovering ? AnyShapeStyle(.fill.quaternary)
            : AnyShapeStyle(.clear)
    }

    private func play() {
        TrackActions.play(tracks, from: track, on: player, source: source, origin: origin)
    }

    /// The names are links once the pointer has been over the row, or for who gets about without one. As links they
    /// were a fifth of what a row costs to build, and a list that scrolls builds one or two each frame.
    private var hasLinks: Bool {
        wasHovered || voiceOver || switchControl || NSApp?.isFullKeyboardAccessEnabled == true
    }

    /// Each artist's name, opening their page; one without a page is plain text.
    @ViewBuilder private var artistLinks: some View {
        if hasLinks {
            linkedArtists
        } else {
            Text(track.artists.map(\.name).joined(separator: ", ")).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var linkedArtists: some View {
        HStack(spacing: 0) {
            ForEach(Array(track.artists.enumerated()), id: \.offset) { n, artist in
                if n > 0 { Text(", ") }
                if let id = artist.browseID, let item = artist.artistItem {
                    Button(artist.name) { page?.wrappedValue = .artist(id) }
                        .buttonStyle(RowLinkStyle())
                        .contextMenu { LibraryMenu(item: item) }
                } else {
                    Text(artist.name)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The album's name, opening its page.
    @ViewBuilder private var albumLink: some View {
        if hasLinks, let album = track.album, let id = album.browseID, let item = track.albumItem {
            Button(album.name) { page?.wrappedValue = .collection(id) }
                .buttonStyle(RowLinkStyle())
                .contextMenu { LibraryMenu(item: item) }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(track.album?.name ?? "").frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The title, for VoiceOver: a button that plays the song (as a click does), Select to choose the row
    /// or not, and whether it is.
    private func titleCell(_ content: some View) -> some View {
        content
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, play)
            .accessibilityAction(named: isSelected ? "Deselect" : "Select", toggle)
            .accessibilityActions {
                if let shaping {
                    Button("Move Up") { shaping.songs.moveUp(shaping.chosen) }
                    Button("Move Down") { shaping.songs.moveDown(shaping.chosen) }
                    Button("Remove from Playlist") { shaping.songs.remove(shaping.chosen) }
                }
            }
    }

    /// The playing song's title is in an accessible-contrast shade of the app accent, except on the selection's
    /// own accent, where all is white.
    private func title(_ isCurrent: Bool) -> some View {
        Text(track.title)
            .fontWeight(.medium)
            .foregroundStyle(isCurrent && !(isSelected && isEmphasized)
                ? AnyShapeStyle(accent.accessibleText(for: colorScheme)) : AnyShapeStyle(.primary))
    }
}
