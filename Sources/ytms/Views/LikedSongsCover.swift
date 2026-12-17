import SwiftUI

/// Liked Songs' own cover, where there's no song's to show: a white thumb on the accent.
struct LikedSongsCover: View {
    var body: some View {
        Rectangle()
            .fill(.tint)
            .overlay {
                LinearGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.35)], startPoint: .top,
                               endPoint: .bottom)
            }
            .overlay { Image(systemName: "hand.thumbsup.fill").font(.system(size: 52)).foregroundStyle(.white) }
            .accessibilityHidden(true)
    }
}
