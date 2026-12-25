import SwiftUI
import YTMKit

/// Pure snapshot selection helper for an artist's Top 10 download.
enum TopSongsSnapshot {
    static func itemID(for artistID: String) -> String { DownloadID.topSongs + artistID }

    /// Preserves ranking order, deduplicates by video ID, and takes up to `limit` tracks.
    /// Uses `expanded` only when the displayed shelf has fewer than `limit` tracks and `expanded` is non-empty.
    static func select(displayed: [Track], expanded: [Track]?, limit: Int = 10) -> [Track] {
        let source = (displayed.count < limit && !(expanded?.isEmpty ?? true)) ? (expanded ?? displayed) : displayed
        var seen = Set<String>()
        var result: [Track] = []
        for track in source where seen.insert(track.videoID).inserted {
            result.append(track)
            if result.count == limit { break }
        }
        return result
    }

    static func makeItem(artistID: String, artistName: String, artworkURL: URL?,
                         tracks: [Track]) -> DownloadItem {
        DownloadItem(id: itemID(for: artistID), kind: .topSongs,
                     title: "\(artistName) — Top 10", subtitle: artistName,
                     artworkURL: artworkURL, videoIDs: tracks.map(\.videoID))
    }
}

/// An artist's Top songs, with Download Top 10 and See all opening every song of theirs as a playlist.
struct ArtistTopSongs: View {
    let artistID: String
    let tracks: [Track]
    /// Every song of theirs (`VL…`).
    let allSongs: String?
    let source: String
    let artworkURL: URL?
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads
    @Environment(\.playOrigin) private var origin
    @Environment(\.page) private var page
    @State private var resolvingTop10 = false

    private var snapshotID: String { TopSongsSnapshot.itemID(for: artistID) }
    private var snapshotItem: DownloadItem? { downloads.index.items.first { $0.id == snapshotID } }
    private var snapshotProgress: Double? { snapshotItem.flatMap { downloads.progress(of: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Top songs").font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if !tracks.isEmpty {
                    downloadTop10Button
                }
                if allSongs != nil {
                    Button(action: seeAll) {
                        Text("See all").font(.callout.weight(.semibold)).padding(.horizontal, 12)
                    }
                    .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))
                }
            }
            ForEach(tracks) { track in
                Button { play(track) } label: { ArtistSongRow(track: track) }
                    .buttonStyle(.plain)
                    .modifier(TrackActions(tracks: tracks, start: track))
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var downloadTop10Button: some View {
        if resolvingTop10 {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Preparing…").font(.callout.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .foregroundStyle(.secondary)
        } else if let item = snapshotItem, downloads.contains(item: item.id) {
            Menu {
                Button("Show in Downloads", systemImage: "arrow.down.to.line") {
                    page?.wrappedValue = .downloads
                }
                Divider()
                Button(snapshotProgress == nil ? "Remove Top 10 Download" : "Cancel Top 10 Download",
                       systemImage: "trash", role: .destructive) {
                    downloads.remove(item)
                }
            } label: {
                HStack(spacing: 6) {
                    if let share = snapshotProgress {
                        ProgressRing(progress: share)
                            .frame(width: 14, height: 14)
                        Text(share, format: .percent.precision(.fractionLength(0)))
                            .font(.callout.weight(.semibold).monospacedDigit())
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Top 10").font(.callout.weight(.semibold))
                    }
                }
                .padding(.horizontal, 12)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))
            .help(snapshotProgress == nil ? "Top 10 downloaded" : "Downloading Top 10")
        } else {
            Button(action: startTop10Download) {
                Label("Download Top 10", systemImage: "arrow.down.circle")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
            }
            .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))
        }
    }

    private func startTop10Download() {
        guard !resolvingTop10 else { return }
        if tracks.count >= 10 || allSongs == nil {
            let picked = TopSongsSnapshot.select(displayed: tracks, expanded: nil)
            let item = TopSongsSnapshot.makeItem(artistID: artistID, artistName: source,
                                                 artworkURL: artworkURL, tracks: picked)
            downloads.download(item, tracks: picked)
            return
        }
        guard let playlistID = allSongs else { return }
        resolvingTop10 = true
        Task {
            defer { resolvingTop10 = false }
            let expanded = try? await ytm.collection(playlistID).tracks
            let picked = TopSongsSnapshot.select(displayed: tracks, expanded: expanded)
            guard !picked.isEmpty else { return }
            let item = TopSongsSnapshot.makeItem(artistID: artistID, artistName: source,
                                                 artworkURL: artworkURL, tracks: picked)
            downloads.download(item, tracks: picked)
        }
    }

    private func seeAll() {
        if let allSongs { page?.wrappedValue = .collection(allSongs) }
    }

    private func play(_ track: Track) {
        TrackActions.play(tracks, from: track, on: player, source: source, origin: origin)
    }
}
