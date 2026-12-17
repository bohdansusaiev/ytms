import SwiftUI
import YTMKit

/// Detail view for a drilled-in Downloads hierarchy node:
/// Playlist -> (All tracks | By Artist -> Album -> Tracks)
/// Artist   -> (All tracks | Albums -> Tracks)
/// Album    -> Tracks
struct DownloadsDetailView: View {
    let node: DownloadNode
    let push: (DownloadNode) -> Void
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player

    private var scopedVideoIDs: [String] {
        DownloadHierarchy.videoIDs(for: node, in: downloads.index)
    }

    private var songs: [DownloadedSong] {
        DownloadHierarchy.songs(in: downloads.index, videoIDs: scopedVideoIDs, sort: .recent)
    }

    private var tracks: [Track] {
        songs.map(\.track)
    }

    private var totalBytes: Int64 {
        songs.compactMap(\.size).reduce(0, +)
    }

    private var subtitle: String {
        let count = songs.count == 1 ? String(localized: "1 song") : String(localized: "\(songs.count) songs")
        guard totalBytes > 0 else { return count }
        return "\(count) · \(totalBytes.formatted(.byteCount(style: .file)))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            nestedSections
            tracksSection
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(node.title).font(.title2.bold())
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Play", systemImage: "play.fill", action: playAll)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(tracks.isEmpty)
            Button("Shuffle", systemImage: "shuffle", action: shuffleAll)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .disabled(tracks.isEmpty)
        }
        .controlSize(.regular)
    }

    @ViewBuilder private var nestedSections: some View {
        switch node {
        case .playlist(let playlistID, _):
            let artists = DownloadHierarchy.artists(in: downloads.index, within: scopedVideoIDs, sort: .title)
            if artists.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Artists").font(.headline).foregroundStyle(.secondary)
                    LazyVStack(spacing: 0) {
                        ForEach(artists) { artist in
                            DownloadsArtistRow(artist: artist) {
                                push(.artist(id: artist.id, name: artist.name, playlistID: playlistID))
                            }
                        }
                    }
                }
            }
        case .artist(let artistID, _, let playlistID):
            let albums = DownloadHierarchy.albums(in: downloads.index, within: scopedVideoIDs, sort: .title)
            if !albums.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Albums").font(.headline).foregroundStyle(.secondary)
                    LazyVStack(spacing: 0) {
                        ForEach(albums) { album in
                            DownloadsAlbumRow(album: album) {
                                push(.album(id: album.id, title: album.title, subtitle: album.subtitle,
                                            playlistID: playlistID, artistID: artistID))
                            }
                        }
                    }
                }
            }
        case .album, .topSongs:
            EmptyView()
        }
    }

    private var tracksSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tracks").font(.headline).foregroundStyle(.secondary)
            LazyVStack(spacing: 0) {
                ForEach(tracks) { track in
                    Button {
                        TrackActions.play(tracks, from: track, on: player, source: node.title)
                    } label: {
                        TrackRow(track: track)
                    }
                    .buttonStyle(.plain)
                    .modifier(TrackActions(tracks: tracks, start: track))
                    Divider()
                }
            }
        }
    }

    private func playAll() {
        guard let first = tracks.first else { return }
        TrackActions.play(tracks, from: first, on: player, source: node.title)
    }

    private func shuffleAll() {
        guard let start = tracks.indices.randomElement() else { return }
        player.isShuffled = true
        player.play(tracks.map(QueueItem.init), startingAt: start, from: node.title,
                    recording: .track(tracks[start]))
    }
}

struct DownloadsArtistRow: View {
    let artist: DownloadedArtistGroup
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                ArtworkView(url: artist.artworkURL)
                    .frame(width: 38, height: 38)
                    .clipShape(.circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text(artist.name).fontWeight(.medium)
                    let count = artist.videoIDs.count
                    Text(count == 1 ? "1 song" : "\(count) songs")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if artist.totalSize > 0 {
                    Text(artist.totalSize, format: .byteCount(style: .file))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 6)
            .frame(height: 50)
            .contentShape(.rect)
            .modifier(RowHighlight(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .contextMenu {
            LibraryMenu(item: .artist(ArtistCard(browseID: artist.id, name: artist.name, subtitle: "", thumbnails: [])))
        }
    }
}

struct DownloadsAlbumRow: View {
    let album: DownloadedAlbumGroup
    let open: () -> Void
    @Environment(Downloads.self) private var downloads

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                ArtworkView(url: album.artworkURL)
                    .frame(width: 38, height: 38)
                    .clipShape(.rect(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(album.title).fontWeight(.medium)
                    let count = album.videoIDs.count
                    let songs = count == 1 ? "1 song" : "\(count) songs"
                    Text([album.subtitle, songs].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if album.totalSize > 0 {
                    Text(album.totalSize, format: .byteCount(style: .file))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 6)
            .frame(height: 50)
            .contentShape(.rect)
            .modifier(RowHighlight(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .contextMenu {
            LibraryMenu(item: .downloadedAlbum(album.id, album.title, album.subtitle, album.artworkURL))
            if let explicit = album.explicitItem {
                Button("Remove Download", systemImage: "trash") { downloads.remove(explicit) }
            }
        }
    }
}
