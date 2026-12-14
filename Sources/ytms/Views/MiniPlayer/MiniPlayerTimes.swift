import SwiftUI
import WidgetShared

/// The time played and the time left, under the mini player's scrubber; LIVE for a live stream. Its own
/// view, so only it redraws on Player's 0.1 s ticks.
struct MiniPlayerTimes: View {
    var previewPosition: Double?
    @Environment(Player.self) private var player

    var body: some View {
        let pos = previewPosition ?? player.position
        HStack {
            if player.isLive {
                LiveTag()
            } else {
                Text(timeText(pos))
            }
            Spacer()
            if !player.isLive {
                Text("−\(timeText(max(0, player.duration - pos)))")
            }
        }
        .font(.system(size: 11).monospacedDigit())
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)   // the scrubber says the same
    }
}
