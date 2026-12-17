import SwiftUI
import YTMKit

/// YouTube Music's best match, over the rest of the results. Nil while it loads: its place is held, so the
/// library's hits under it stay put.
struct SearchTopResult: View {
    let top: ShelfItem?
    @Environment(Player.self) private var player

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Top result").font(.title2.bold())
            if let top, let track = top.track {
                Button { TrackActions.play([track], from: track, on: player) } label: {
                    CardView(item: top, size: 180)
                }
                .buttonStyle(.plain)
                .modifier(TrackActions(tracks: [track], start: track))
            } else if let top {
                PageLink(item: top) { CardView(item: top, size: 180).modifier(SubscribedBadge(item: top)) }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    RoundedRectangle(cornerRadius: 8).frame(width: 180, height: 180)
                    Capsule().frame(width: 110, height: 11).frame(height: 16)
                    Capsule().frame(width: 150, height: 9).frame(height: 12)
                }
                .shimmering()
                .foregroundStyle(.fill.tertiary)
                .accessibilityElement()
                .accessibilityLabel("Searching YouTube Music…")
            }
        }
    }
}
