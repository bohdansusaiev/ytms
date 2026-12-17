import SwiftUI

/// A song's likes on YouTube ("412K") under Most liked: "…" until they're counted, "—" if it doesn't show them.
struct SongLikes: View {
    let songs: PlaylistSongs
    let videoID: String

    var body: some View {
        let entry = songs.likeCache.entries[videoID]
        Group {
            if let count = entry?.count {
                Text(count, format: .number.notation(.compactName))
                    .help("\(count.formatted()) likes on YouTube")
                    .accessibilityLabel("\(count.formatted(.number.notation(.compactName))) likes")
            } else if entry == nil, songs.likesProgress != nil {
                Text(verbatim: "…").accessibilityLabel("Counting likes")
            } else {
                Text(verbatim: "—").help("No like count").accessibilityLabel("No like count")
            }
        }
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
