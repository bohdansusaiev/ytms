import SwiftUI

/// The menu bar panel's song: its cover, title and artist, and Save to Playlist and Like when signed in.
struct MenuBarSong: View {
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account

    var body: some View {
        let song = player.current
        HStack(spacing: 12) {
            ArtworkView(url: song?.artworkURL?.artwork(size: 112), fallback: song?.artworkURL)
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(song?.title ?? "Nothing playing")
                    .font(.headline)
                HStack(spacing: 5) {
                    if player.isLive { LiveDot() }
                    Text(song?.artist ?? "Play something in ytms")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if account.isSignedIn, let song {
                SaveToPlaylistButton(song: song)
                    .buttonStyle(GlyphButtonStyle(size: 30))
                LikeButton(videoID: song.videoID)
                    .buttonStyle(GlyphButtonStyle(size: 30))
            }
        }
    }
}
