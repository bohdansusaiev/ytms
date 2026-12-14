import SwiftUI

/// How far the song has played, as a thin line you can't click: under the mini player's cover at
/// rest and along its strip. Its own view, so only it redraws on Player's 0.1 s ticks.
struct ProgressLine: View {
    var thickness: CGFloat
    var fillColor: Color?
    var overrideFraction: Double?
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let liveFraction = player.isLive ? 1 : player.duration > 0 ? min(1, player.position / player.duration) : 0
        let fraction = overrideFraction ?? liveFraction
        let increased = contrast == .increased
        let fill = fillColor ?? ArtworkColor.fallback(for: colorScheme, increasedContrast: increased)
        let track: Color = colorScheme == .light
            ? .black.opacity(increased ? 0.22 : 0.12)
            : .black.opacity(increased ? 0.55 : 0.35)

        Rectangle()
            .fill(fill)
            .scaleEffect(x: fraction, anchor: .leading)
            .background(track)
            .frame(height: thickness)
            .accessibilityHidden(true)
    }
}
