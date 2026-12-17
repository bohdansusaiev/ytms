import SwiftUI
import YTMKit

/// Copy Link and Share for a playlist on YouTube Music: in its page's "…" menu and its sidebar row's.
struct PlaylistLinkItems: View {
    let link: URL

    var body: some View {
        Button("Copy Link", systemImage: "link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(link.absoluteString, forType: .string)
        }
        ShareMenuItem(item: link)
    }
}

extension PlaylistCard {
    /// The playlist on YouTube Music; none for Liked Songs, which is private.
    var link: URL? {
        browseID == "VLLM" ? nil
            : URL(string: "https://music.youtube.com/playlist?list=\(browseID.trimmingPrefix("VL"))")
    }
}
