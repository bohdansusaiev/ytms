import AppKit
import SwiftUI
import YTMKit

/// Library › Downloads: full-width adaptive music collection with category filters, sorting,
/// storage overflow menu, and hierarchical drill-down (Playlist › Artist › Album › Tracks).
struct DownloadsView: View {
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player
    @State private var filter: DownloadFilter = .all
    @State private var sort: DownloadSort = .recent
    @State private var path: [DownloadNode] = []
    @State private var confirmsRemoval = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !path.isEmpty {
                    breadcrumbs
                    if let current = path.last {
                        DownloadsDetailView(node: current) { path.append($0) }
                    }
                } else {
                    controls
                    rootContent
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .keepsPlace()
        .pageStatus {
            if downloads.index.items.isEmpty && downloads.index.songs.isEmpty {
                ContentUnavailableView("No downloads yet", systemImage: "arrow.down.circle",
                                       description: Text("Download a song, an album or a playlist from its menu."))
            }
        }
        .confirmationDialog("Remove all downloads?", isPresented: $confirmsRemoval) {
            Button("Remove All", role: .destructive) {
                path.removeAll()
                downloads.removeAll()
            }
        } message: {
            Text("Their files go to the Trash. Songs still play when you're online.")
        }
        .navigationTitle("Downloads")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Downloads")
                .font(.system(size: 28, weight: .heavy))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !downloads.index.songs.isEmpty {
                Text(DownloadHierarchy.summaryText(in: downloads.index))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var breadcrumbs: some View {
        HStack(spacing: 6) {
            Button("Downloads") { path.removeAll() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            ForEach(Array(path.enumerated()), id: \.element.id) { index, node in
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                if index == path.count - 1 {
                    Text(node.title).fontWeight(.semibold)
                } else {
                    Button(node.title) { path = Array(path.prefix(index + 1)) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.callout)
        .lineLimit(1)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Filter", selection: $filter) {
                ForEach(DownloadFilter.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Text("Sort by")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Picker("Sort by", selection: $sort) {
                        ForEach(DownloadSort.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Spacer()
                overflowMenu
            }
        }
    }

    private var overflowMenu: some View {
        Menu {
            Button("Show Downloads Folder in Finder", systemImage: "folder", action: revealFolder)
            Divider()
            Button("Remove All Downloads…", systemImage: "trash", role: .destructive) {
                confirmsRemoval = true
            }
            .disabled(downloads.index.items.isEmpty && downloads.index.songs.isEmpty)
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .menuIndicator(.hidden)
        .labelStyle(.iconOnly)
        .controlSize(.small)
    }

    @ViewBuilder private var rootContent: some View {
        switch filter {
        case .all:
            let items = DownloadHierarchy.items(in: downloads.index, sort: sort)
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    DownloadRow(item: item, onOpen: openAction(for: item))
                }
            }
        case .songs:
            let songs = DownloadHierarchy.songs(in: downloads.index, sort: sort)
            let tracks = songs.map(\.track)
            LazyVStack(spacing: 0) {
                ForEach(tracks) { track in
                    Button {
                        TrackActions.play(tracks, from: track, on: player, source: "Downloads")
                    } label: {
                        TrackRow(track: track)
                    }
                    .buttonStyle(.plain)
                    .modifier(TrackActions(tracks: tracks, start: track))
                    Divider()
                }
            }
        case .albums:
            let albums = DownloadHierarchy.albums(in: downloads.index, sort: sort)
            LazyVStack(spacing: 0) {
                ForEach(albums) { album in
                    DownloadsAlbumRow(album: album) {
                        path.append(.album(id: album.id, title: album.title, subtitle: album.subtitle,
                                           playlistID: nil, artistID: nil))
                    }
                }
            }
        case .artists:
            let artists = DownloadHierarchy.artists(in: downloads.index, sort: sort)
            LazyVStack(spacing: 0) {
                ForEach(artists) { artist in
                    DownloadsArtistRow(artist: artist) {
                        path.append(.artist(id: artist.id, name: artist.name, playlistID: nil))
                    }
                }
            }
        case .playlists:
            let playlists = DownloadHierarchy.items(in: downloads.index, kind: .playlist, sort: sort)
            LazyVStack(spacing: 0) {
                ForEach(playlists) { item in
                    DownloadRow(item: item, onOpen: openAction(for: item))
                }
            }
        }
    }

    private func openAction(for item: DownloadItem) -> (() -> Void)? {
        switch item.kind {
        case .playlist:
            return { path.append(.playlist(id: item.id, title: item.title)) }
        case .topSongs:
            return { path.append(.topSongs(id: item.id, title: item.title)) }
        case .album:
            return { path.append(.album(id: item.id, title: item.title, subtitle: item.subtitle,
                                        playlistID: nil, artistID: nil)) }
        case .song:
            return nil
        }
    }

    private func revealFolder() {
        let folder = UserDefaults.standard.string(forKey: "downloadFolder")
            .map { URL(filePath: $0, directoryHint: .isDirectory) } ?? Downloads.defaultFolder
        NSWorkspace.shared.open(folder)
    }
}
