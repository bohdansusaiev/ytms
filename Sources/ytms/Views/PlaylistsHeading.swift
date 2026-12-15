import SwiftUI

/// The sidebar's Playlists heading, as in the design: small secondary Refresh and + (New Playlist) buttons at its
/// end that show under the pointer, with the keyboard on one, while refreshing, or always with VoiceOver or Switch
/// Control.
struct PlaylistsHeading: View {
    let newPlaylist: () -> Void
    @Environment(Account.self) private var account
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var hovering = false
    @FocusState private var focus: Control?

    private enum Control { case refresh, new }

    private var showsControls: Bool {
        hovering || focus != nil || account.isRefreshingPlaylists || voiceOver || switchControl
    }

    var body: some View {
        HStack(spacing: 2) {
            Text("Playlists")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Group {
                Button(account.isRefreshingPlaylists ? "Refreshing Playlists" : "Refresh Playlists",
                       systemImage: "arrow.clockwise", action: refresh)
                    .buttonStyle(HeadingButtonStyle(hidesIcon: account.isRefreshingPlaylists))
                    .focused($focus, equals: .refresh)
                    .help("Refresh Playlists (⌘R)")
                    .overlay {   // over the button, not in it: VoiceOver would lose the button while it spins
                        if account.isRefreshingPlaylists {
                            ProgressView().controlSize(.mini).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                Button("New Playlist", systemImage: "plus", action: newPlaylist)
                    .buttonStyle(HeadingButtonStyle())
                    .focused($focus, equals: .new)
                    .help("New Playlist")
            }
            .labelStyle(.iconOnly)
            .opacity(showsControls ? 1 : 0)
        }
        .padding(EdgeInsets(top: 14, leading: 10, bottom: 4, trailing: 4))
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }

    private func refresh() { Task { await account.refreshPlaylists() } }
}

private struct HeadingButtonStyle: ButtonStyle {
    var hidesIcon = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(hidesIcon ? AnyShapeStyle(.clear) : AnyShapeStyle(hovering ? .primary : .secondary))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .frame(width: 20, height: 20)
            .background(hovering ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
            .contentShape(.rect(cornerRadius: 6))
            .onHover { hovering = $0 }
    }
}
