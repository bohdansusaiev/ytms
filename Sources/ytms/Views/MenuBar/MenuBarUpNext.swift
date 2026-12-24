import SwiftUI

/// The next few songs, small: cover, title, length. Clicking one plays it.
struct MenuBarUpNext: View {
    let items: [QueueItem]
    @Environment(Player.self) private var player

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Up Next")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 2)
            ForEach(items) { item in
                Button { play(item) } label: {
                    HStack(spacing: 10) {
                        ArtworkView(url: item.artworkURL)
                            .frame(width: 24, height: 24)
                            .clipShape(.rect(cornerRadius: 4))
                            .accessibilityHidden(true)
                        Text(item.title).lineLimit(1)
                        Spacer(minLength: 8)
                        if let duration = item.duration {
                            Text(timeText(duration))
                                .font(.callout)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(MenuRowStyle(height: 30))
            }
        }
    }

    private func play(_ item: QueueItem) {
        if let index = player.queue.firstIndex(where: { $0.id == item.id }) { player.start(index) }
    }
}
