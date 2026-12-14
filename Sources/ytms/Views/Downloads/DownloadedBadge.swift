import SwiftUI

/// Small badge shown beside a track's duration when it is downloaded or currently downloading.
struct DownloadedBadge: View {
    let videoID: String
    @Environment(Downloads.self) private var downloads

    var body: some View {
        if let share = downloads.progress[videoID] {
            ProgressView(value: share)
                .progressViewStyle(.circular)
                .controlSize(.mini)
                .scaleEffect(0.72)
                .frame(width: 14, height: 14)
                .help("Downloading")
                .accessibilityLabel("Downloading")
        } else if downloads.isDownloaded(videoID) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .help("Downloaded")
                .accessibilityLabel("Downloaded")
        }
    }
}
