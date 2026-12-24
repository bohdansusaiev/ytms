import SwiftUI
import YTMKit

/// A song in an artist's Top songs: cover, title, length.
struct ArtistSongRow: View {
    let track: Track
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("accent") private var accent = AccentChoice.standard

    var body: some View {
        let isCurrent = player.current?.videoID == track.videoID
        HStack(spacing: 12) {
            ArtworkView(url: track.thumbnails.url(atLeast: 68), size: .row)
                .frame(width: 34, height: 34)
                .playingBars(isCurrent, isPlaying: player.isPlaying)
                .clipShape(.rect(cornerRadius: 5))
            Text(track.title)
                .fontWeight(.medium)
                .foregroundStyle(isCurrent ? AnyShapeStyle(accent.accessibleText(for: colorScheme))
                                           : AnyShapeStyle(.primary))
                .lineLimit(1)
            Spacer(minLength: 8)
            DownloadedBadge(videoID: track.videoID)
            if let duration = track.duration {
                Text(timeText(duration)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 46)
        .contentShape(.rect)
        .modifier(RowHighlight(isPlaying: isCurrent))
    }
}
