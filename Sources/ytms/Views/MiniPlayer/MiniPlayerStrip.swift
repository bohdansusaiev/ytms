import SwiftUI

/// The mini player's strip, for a corner of the screen: the cover, the song, Play and Next, with a
/// progress bar tinted from the cover artwork along the bottom. Hovering keeps Play and Next in
/// place and hints that swiping left reveals Save to Playlist, Like, Previous and ⋯.
struct MiniPlayerStrip: View {
    var coverNamespace: Namespace.ID?
    var onVerticalSwipe: ((MiniPlayerSwipe.VerticalDirection) -> Void)?
    @Environment(Player.self) private var player
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var hovering = false
    /// Whether the secondary controls have been swiped open.
    @State private var revealed = false
    /// Save to Playlist is open: the + it hangs from stays.
    @State private var saving = false
    /// Dominant color extracted from the current track's cover artwork.
    @State private var artworkRGB: ArtworkRGB?
    @State private var scrubPreview: Double?

    private static let swipeThreshold: CGFloat = 28

    var body: some View {
        let showsMore = revealed || saving || voiceOver || switchControl
        let fill = artworkRGB?.accessible(for: colorScheme, increasedContrast: contrast == .increased).color

        VStack(spacing: 0) {
            controlsRow(showsMore: showsMore)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(revealSwipeGesture)
            SeekBar(thickness: 3, height: 12, previewPosition: scrubPreview,
                    fillColor: fill, trackColor: trackColor)
                .padding(.horizontal, 12)
                .padding(.bottom, 3)
        }
        .background {
            MiniPlayerCoverScroll(
                player: player,
                enabled: true,
                scrubberFrame: .zero,
                restingBandHeight: 18,
                onSwipeOffset: { _ in },
                onSwipeEnd: { dx in
                    if dx <= -Self.swipeThreshold { setRevealed(true) } else if dx >= Self.swipeThreshold && !saving {
                        setRevealed(false)
                    }
                },
                onVerticalSwipe: onVerticalSwipe,
                onScrubPreview: { scrubPreview = $0 }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onHover { isHovering in
            hovering = isHovering
            if !isHovering && !saving {
                setRevealed(false)
            }
        }
        .task(id: player.current?.artworkURL) {
            await loadArtworkColor()
        }
    }

    private func controlsRow(showsMore: Bool) -> some View {
        HStack(spacing: 8) {
            ArtworkView(url: player.current?.artworkURL)
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 8))
                .modifier(OptionalMatchedGeometry(id: "miniCover", namespace: coverNamespace,
                                                  enabled: !reduceMotion))
                .contentShape(.rect(cornerRadius: 8))
                .onTapGesture(count: 2) { MainWindow.show(openWindow) }
                .help("Double-click to open ytms")
            VStack(alignment: .leading, spacing: 1) {
                Text(player.current?.title ?? "Nothing playing")
                    .font(.system(size: 13, weight: .semibold))
                if let artist = player.current?.artist {
                    Text(artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 2)

            if showsMore {
                Group {
                    SaveToPlaylistButton(song: player.current, isOpen: $saving)
                        .buttonStyle(GlyphButtonStyle(size: 28))
                    LikeButton(videoID: player.current?.videoID)
                        .buttonStyle(GlyphButtonStyle(size: 28))
                    Button("Previous", systemImage: "backward.fill", action: player.previous)
                        .disabled(player.current == nil)
                }
                .transition(.opacity)
            } else if hovering {
                Button("More Controls", systemImage: "chevron.left") {
                    setRevealed(true)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .buttonStyle(GlyphButtonStyle(size: 22))
                .help("Swipe left for more controls")
                .transition(.opacity)
            }

            Button(player.isPlaying ? "Pause" : "Play",
                   systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                   action: player.togglePlay)
                .font(.system(size: 20))
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(GlyphButtonStyle(size: 34))
                .disabled(player.current == nil)
            Button("Next", systemImage: "forward.fill", action: player.next)
                .disabled(player.current == nil)

            if showsMore {
                MiniPlayerOptionsButton(size: 28, onGlass: false)
                    .transition(.opacity)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(GlyphButtonStyle(size: 32))
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12),
                   value: showsMore)
    }

    private var revealSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 14)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dy) > abs(dx) {
                    if dy >= Self.swipeThreshold { onVerticalSwipe?(.down) }
                    return
                }
                if dx <= -Self.swipeThreshold {
                    setRevealed(true)
                } else if dx >= Self.swipeThreshold && !saving {
                    setRevealed(false)
                }
            }
    }

    private func setRevealed(_ value: Bool) {
        if reduceMotion {
            revealed = value
        } else {
            withAnimation(.spring(duration: 0.28, bounce: 0.12)) {
                revealed = value
            }
        }
    }

    private var trackColor: Color {
        let increased = contrast == .increased
        return colorScheme == .light
            ? .black.opacity(increased ? 0.22 : 0.12)
            : .black.opacity(increased ? 0.55 : 0.35)
    }

    private func loadArtworkColor() async {
        guard let url = player.current?.artworkURL else {
            artworkRGB = nil
            return
        }
        guard let image = await Covers.image(for: url), !Task.isCancelled else {
            if player.current?.artworkURL == url { artworkRGB = nil }
            return
        }
        let extracted = await Task.detached(priority: .utility) {
            ArtworkColor.dominant(in: image)
        }.value
        guard !Task.isCancelled, player.current?.artworkURL == url else { return }
        artworkRGB = extracted
    }
}
