import SwiftUI

/// The mini player's cover, as in the design: at rest only the album art and a hairline of progress;
/// under the pointer, Close, Open ytms and ⋯ along the top, Previous, Play and Next centered in the
/// middle, and the song, Like and the scrubber along the bottom. Swiping stacks adjacent covers like
/// sheets of paper (capped at 50% while held, then slides completely off/on upon commit).
struct MiniPlayerCover: View {
    var size: CGFloat = 280
    let extras: SongExtras
    var coverNamespace: Namespace.ID?
    var onVerticalSwipe: ((MiniPlayerSwipe.VerticalDirection) -> Void)?
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hovering = false
    /// Save to Playlist is open: the controls stay, or the + it hangs from would go with them.
    @State private var saving = false
    @State private var showsInfo = false
    @State private var scrubberFrame = CGRect.zero
    @State private var swipeOffset: CGFloat = 0
    @State private var committed: QueueItem?
    @State private var settling = false
    @State private var scrubPreview: Double?
    @Namespace private var coverSpace

    private static let cornerRadius: CGFloat = 12
    private static let progressThickness: CGFloat = 3
    private static let restingScrubBand: CGFloat = 22

    private var maxPeek: CGFloat { size * 0.5 }
    private var commitThreshold: CGFloat { size * 0.27 }

    private var previousSong: QueueItem? {
        guard let index = player.index, index > 0 else { return nil }
        return player.queue[index - 1]
    }

    private var incoming: QueueItem? {
        if let fade = player.fade, player.queue.indices.contains(fade.to) { return player.queue[fade.to] }
        return player.resolvingPrevious
    }

    private var nextSong: QueueItem? {
        // Next during a fade finishes it, even when its midpoint has already passed.
        let target = player.fade == nil ? player.upNext : incoming
        return target?.id == player.current?.id ? nil : target
    }

    private var pendingCover: QueueItem? {
        guard let committed else { return nil }
        return MiniPlayerSwipe.pendingCover(committed, current: player.current, incoming: incoming)
    }

    var body: some View {
        let song = player.current
        let showsControls = hovering || saving || voiceOver || switchControl || song == nil || swipeOffset != 0
        let previewFraction: Double? = scrubPreview.flatMap { pos in
            player.duration > 0 ? min(1, max(0, pos / player.duration)) : nil
        }

        Color.clear
            .frame(width: size, height: size)
            .background {
                paperStack(song: pendingCover ?? song)
                    .blur(radius: showsInfo && !reduceTransparency ? 24 : 0)
                    .scaleEffect(showsInfo && !reduceTransparency ? 1.12 : 1)
                    .modifier(OptionalMatchedGeometry(id: "miniCover", namespace: coverNamespace,
                                                      enabled: !reduceMotion))
            }
            .overlay {
                if showsInfo && song != nil {
                    ArtworkInfoSheet(extras: extras, systemColorScheme: systemColorScheme,
                                     isPresented: showsInfo, compact: true, cornerRadius: 0) {
                        showsInfo = false
                    }
                    .transition(.opacity)
                } else if showsControls {
                    controls.transition(.opacity)
                } else {
                    ProgressLine(thickness: Self.progressThickness, overrideFraction: previewFraction)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity)
                }
            }
            .clipped()
            .contentShape(.rect)
            .background {
                MiniPlayerCoverScroll(
                    player: player,
                    enabled: !showsInfo,
                    scrubberFrame: showsControls ? scrubberFrame : .zero,
                    restingBandHeight: Self.restingScrubBand,
                    maxSwipeTravel: maxPeek,
                    onSwipeOffset: updateSwipe,
                    onSwipeEnd: finishSwipe,
                    onVerticalSwipe: onVerticalSwipe,
                    onScrubPreview: { scrubPreview = $0 }
                )
            }
            .coordinateSpace(name: coverSpace)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: showsControls)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showsInfo)
            .onChange(of: pendingCover?.id) { _, id in
                if id == nil { committed = nil }
            }
            .environment(\.colorScheme, .dark)
    }

    /// Paper-stacking cover layers: Next rises from behind as Current slides left; Previous slides
    /// in on top from the left, pushing Current down into the stack with a subtle scale and shadow.
    private func paperStack(song: QueueItem?) -> some View {
        let travel = reduceMotion ? 0 : swipeOffset
        let progress = min(1, abs(travel) / max(1, maxPeek))
        let isNext = travel < 0
        let isPrev = travel > 0

        return ZStack {
            if let nextSong {
                coverArt(for: nextSong)
                    .overlay(Color.black.opacity(0.24 * (1 - progress)))
                    .opacity(isNext ? 1 : 0)
                    .scaleEffect(reduceMotion ? 1 : 0.94 + 0.06 * progress)
            }

            coverArt(for: song)
                .overlay(Color.black.opacity(isPrev ? 0.26 * progress : 0))
                .scaleEffect(reduceMotion ? 1 : (isPrev ? 1 - 0.07 * progress : 1 + 0.015 * progress))
                .offset(x: reduceMotion ? 0 : (isNext ? travel : 0))
                .shadow(color: .black.opacity(isNext ? 0.45 * progress : 0), radius: 18, x: 8)

            if let previousSong {
                coverArt(for: previousSong)
                    .offset(x: -size + max(0, travel))
                    .opacity(isPrev ? 1 : 0)
                    .shadow(color: .black.opacity(0.48 * progress), radius: 18, x: 8)
            }
        }
    }

    private func coverArt(for song: QueueItem?) -> some View {
        ArtworkView(url: song?.artworkURL?.artwork(size: 560), fallback: song?.artworkURL)
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: Self.cornerRadius))
    }

    private func updateSwipe(_ raw: CGFloat) {
        guard !settling, pendingCover == nil else { return }
        if (raw < 0 && nextSong == nil) || (raw > 0 && previousSong == nil) {
            swipeOffset = max(-maxPeek, min(maxPeek, raw * 0.15))
        } else {
            swipeOffset = max(-maxPeek, min(maxPeek, raw))
        }
    }

    private func finishSwipe(_ raw: CGFloat) {
        guard !settling, pendingCover == nil else { return }
        let clamped = max(-maxPeek, min(maxPeek, raw))
        if clamped <= -commitThreshold, let nextSong {
            commitSwipe(.next, to: nextSong)
        } else if clamped >= commitThreshold, let previousSong {
            commitSwipe(.previous, to: previousSong)
        } else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { swipeOffset = 0 }
        }
    }

    private func commitSwipe(_ direction: MiniPlayerSwipe.Direction, to destination: QueueItem) {
        let source = player.current?.id
        settling = true
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24), completionCriteria: .removed) {
            swipeOffset = direction == .next ? -(size + 24) : size
        } completion: {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                defer {
                    swipeOffset = 0
                    settling = false
                }
                let adjacent = direction == .next ? nextSong : previousSong
                guard player.current?.id == source, adjacent?.id == destination.id else { return }
                committed = destination
                direction.perform(on: player)
                if pendingCover == nil { committed = nil }
            }
        }
    }

    private var controls: some View {
        ZStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Button("Close Mini Player", systemImage: "xmark") { dismissWindow(id: MiniPlayer.id) }
                    Spacer()
                    if player.current != nil {
                        Button("Track Info", systemImage: "info") { showsInfo = true }
                            .help("Show track, album, and artist details")
                    }
                    Button("Open ytms", systemImage: "arrow.up.left.and.arrow.down.right") {
                        MainWindow.show(openWindow)
                    }
                    MiniPlayerOptionsButton()
                }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(GlyphButtonStyle(size: 24, onGlass: true))
                Spacer(minLength: 0)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        if player.current != nil {
                            MiniPlayerCoverDrag(onDragChanged: updateSwipe, onDragEnded: finishSwipe)
                        }
                    }
                songAndTime
            }
            // Centered horizontally and vertically over the artwork, independent of header/footer height.
            transport
        }
        .labelStyle(.iconOnly)
        .padding(8)
        .background {
            LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0),
                                   .init(color: .clear, location: 0.28),
                                   .init(color: .clear, location: 0.42),
                                   .init(color: .black.opacity(0.78), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private var transport: some View {
        HStack(spacing: 16) {
            Button("Previous", systemImage: "backward.fill", action: player.previous)
                .font(.system(size: 22))
            Button(player.isPlaying ? "Pause" : "Play",
                   systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                   action: player.togglePlay)
                .font(.system(size: 32))
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(GlyphButtonStyle(size: 56))
            Button("Next", systemImage: "forward.fill", action: player.next)
                .font(.system(size: 22))
        }
        .buttonStyle(GlyphButtonStyle(size: 40))
        .disabled(player.current == nil)
    }

    private var songAndTime: some View {
        let space = coverSpace
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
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
                SaveToPlaylistButton(song: player.current, arrowEdge: .top, isOpen: $saving)
                    .font(.system(size: 15))
                    .buttonStyle(GlyphButtonStyle(size: 28))
                LikeButton(videoID: player.current?.videoID)
                    .font(.system(size: 15))
                    .buttonStyle(GlyphButtonStyle(size: 28))
            }
            SeekBar(thickness: 3, height: 13, previewPosition: scrubPreview)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { scrubberFrame = $0 }
            MiniPlayerTimes(previewPosition: scrubPreview)
        }
        .padding(.horizontal, 4)
    }
}
