import SwiftUI
import WidgetShared
import YTMKit

extension EnvironmentValues {
    /// Whether Now Playing covers the window. Anything showing the artwork can open it.
    @Entry var showsNowPlaying: Binding<Bool>?
}

extension URL {
    /// Video thumbnails come as hqdefault: 4:3, the 16:9 picture between black bars, which a square crop
    /// keeps. mqdefault is the same picture without them (320×180).
    var unboxed: URL {
        guard host == "i.ytimg.com", pathComponents.count == 4, pathComponents[1] == "vi",
              ["hqdefault.jpg", "sddefault.jpg", "default.jpg"].contains(pathComponents[3]) else { return self }
        return URL(string: "https://i.ytimg.com/vi/\(pathComponents[2])/mqdefault.jpg") ?? self
    }

    /// YouTube's picture URLs carry their size (`=w120-h120…` for artwork, `=s88…` for account and
    /// channel pictures); ask for a bigger one.
    func artwork(size: Int) -> URL {
        // Video thumbnails come as hqdefault, 480×360 with the picture letterboxed; maxresdefault is 1280×720.
        if host == "i.ytimg.com", size > 480, pathComponents.count == 4, pathComponents[1] == "vi" {
            return URL(string: "https://i.ytimg.com/vi/\(pathComponents[2])/maxresdefault.jpg") ?? self
        }
        let string = absoluteString
        if let range = string.range(of: #"=w\d+-h\d+"#, options: .regularExpression) {
            return URL(string: string.replacingCharacters(in: range, with: "=w\(size)-h\(size)")) ?? self
        }
        if let range = string.range(of: #"=s\d+"#, options: .regularExpression) {
            return URL(string: string.replacingCharacters(in: range, with: "=s\(size)")) ?? self
        }
        return self
    }
}

/// Now Playing's right-hand panel.
enum NowPlayingTab: String, CaseIterable, Identifiable {
    case upNext, lyrics, comments, related
    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .upNext: "Up Next"
        case .lyrics: "Lyrics"
        case .comments: "Comments"
        case .related: "Related"
        }
    }
}

/// Full-window Now Playing: the artwork blurred and slowly drifting behind everything; the cover
/// with the song's controls under it; Up Next, Lyrics, Comments or Related beside it.
struct NowPlayingView: View {
    /// Where the cover flies to and from the bar's.
    let cover: Namespace.ID
    @Environment(Player.self) private var player
    @AppStorage("nowPlayingTab") private var tab = NowPlayingTab.upNext
    @AppStorage("nowPlayingShowsPanel") private var showsPanel = true
    /// 0 means proportional auto-width; positive values reflect an edge drag or double-click reset.
    @AppStorage("nowPlayingPanelWidth") private var savedPanelWidth = 0.0
    @Environment(\.isFullScreen) private var isFullScreen
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(FullScreenReveal.self) private var reveal: FullScreenReveal?
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @State private var extras = SongExtras()
    /// Kept while the song plays, so switching tabs doesn't load its comments again.
    @State private var comments = SongComments()
    /// Taken on opening: left on the page under it, keyboard focus fell to the toolbar's Shuffle,
    /// whose ring then showed through Now Playing.
    @FocusState private var hasFocus: Bool

    var body: some View {
        let isVideo = player.current?.isVideo ?? false
        let art = player.current.flatMap { $0.isVideo ? $0.videoArtwork : $0.artworkURL?.artwork(size: 1200) }
        VStack(spacing: 0) {
            header
                .zIndex(1)   // full screen: moved down by the menu bar, over the panel's top
            GeometryReader { geo in
                let requested = savedPanelWidth > 0 ? CGFloat(savedPanelWidth) : nil
                let layout = NowPlayingLayout.fit(in: geo.size, isVideo: isVideo, panelWidth: requested)
                HStack(spacing: showsPanel ? layout.columnSpacing : 0) {
                    PlayerColumn(art: art, cover: cover, layout: layout, extras: extras,
                                 systemColorScheme: systemColorScheme)
                        .frame(maxWidth: .infinity)
                    if showsPanel {
                        panel
                            .frame(width: layout.panelWidth)
                            .frame(maxHeight: .infinity)
                            .background(panelFill, in: .rect(cornerRadius: WindowChrome.panelCornerRadius))
                            .overlay {
                                if contrast == .increased {
                                    RoundedRectangle(cornerRadius: WindowChrome.panelCornerRadius)
                                        .strokeBorder(.white.opacity(0.3))
                                }
                            }
                            .clipShape(.rect(cornerRadius: WindowChrome.panelCornerRadius))
                            .overlay(alignment: .leading) {
                                PanelResizeEdge(
                                    width: Binding(get: { Double(layout.panelWidth) },
                                                   set: { savedPanelWidth = $0 }),
                                    range: Double(WindowChrome.panelWidth)...Double(layout.maxPanelWidth),
                                    edge: .leading
                                ) {
                                    savedPanelWidth = Double(WindowChrome.panelWidth)
                                }
                            }
                            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.15),
                           value: showsPanel)
                .padding(.top, layout.topPadding)
                .padding(.leading, layout.leadingPadding)
                .padding(.trailing, layout.trailingPadding)
                .padding(.bottom, layout.bottomPadding)
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A background, not a ZStack sibling: the filled artwork is taller than the window, and as a
        // sibling it made the whole view taller, pushing the header off the top.
        .background { LivingArtwork(url: art) }
        .holdsFocus($hasFocus)
        .onAppear { hasFocus = true }
        .task(id: player.current?.id) { await precacheNextArtwork() }
        .modifier(IdleFade(isOn: isFullScreen))
    }

    /// Pre-decodes the next track's cover so that a skip updates LivingArtwork immediately.
    private func precacheNextArtwork() async {
        guard let index = player.index else { return }
        let upcoming = player.queue.dropFirst(index + 1).prefix(1)
        let urls = upcoming.compactMap { $0.isVideo ? $0.videoArtwork : $0.artworkURL?.artwork(size: 1200) }
        for url in urls {
            guard !Task.isCancelled else { return }
            _ = await Covers.image(for: url)
        }
    }

    private var panelFill: Color {
        if reduceTransparency { return Color(white: 0.12) }
        return contrast == .increased ? .black.opacity(0.55) : .black.opacity(0.24)
    }

    /// In the title bar: the panel's tabs, AirPlay, Mini Player. Close is the window toolbar's one
    /// button, just after the window's own (RootView): the toolbar takes clicks there. In full screen,
    /// where the toolbar only comes down with the menu bar, Close is here too, stepping back while the
    /// menu bar brings the toolbar's down beside the window's buttons.
    private var header: some View {
        HStack(spacing: 10) {
            if isFullScreen {
                Button("Close Now Playing", systemImage: "chevron.down") { showsNowPlaying?.wrappedValue = false }
                    .keyboardShortcut(.cancelAction)
                    .opacity(reveal?.isShown == true ? 0 : 1)
                    .allowsHitTesting(reveal?.isShown != true)
                    .accessibilityHidden(reveal?.isShown == true)
                    .animation(.easeOut(duration: 0.12), value: reveal?.isShown)
            }
            Spacer()
            AirPlayButton(size: 36, onGlass: true)
            MiniPlayerButton()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(GlyphButtonStyle(size: 36, onGlass: true))   // plain glass: .glass takes the accent
        .overlay {
            HStack(spacing: 2) {
                ForEach(NowPlayingTab.allCases) { item in
                    let selected = showsPanel && tab == item
                    Button {
                        withAnimation(.spring(duration: 0.35, bounce: 0.15)) {
                            if selected {
                                showsPanel = false
                            } else {
                                tab = item
                                showsPanel = true
                            }
                        }
                    } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? .white : .white.opacity(0.75))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(selected ? .white.opacity(0.22) : .clear, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(.white.opacity(0.1), in: .capsule)
        }
        .padding(.horizontal, WindowChrome.sideInset)
        .frame(height: WindowChrome.toolbarHeight)
        .background { Color.clear.titleBarArea() }   // the window moves only by our drag (TitleBarArea)
        .padding(.top, WindowChrome.topInset)
        // Full screen: below the menu bar, on a sheet of blur, as the main window's bar.
        .background(alignment: .bottom) {
            if let reveal {
                MenuBarBackdrop(reveal: reveal, barHeight: WindowChrome.topInset + WindowChrome.toolbarHeight)
            }
        }
        .followsMenuBar(reveal)
        .fadesWhenIdle()
    }

    @ViewBuilder private var panel: some View {
        switch tab {
        case .upNext:
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    if let source = player.source {
                        Text("Playing from \(source)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    UpNextMenu(onGlass: true)
                }
                .padding(.leading, 20)
                .padding(.trailing, 14)
                .padding(.top, 10)
                UpcomingList().padding(.horizontal, 14)   // the window's Up Next list: one list, one behaviour
                AutoplayToggle().padding(.horizontal, 14).padding(.bottom, 14)
            }
        case .lyrics:
            LyricsPanel(extras: extras)
        case .comments:
            CommentsPanel(extras: extras, comments: comments)
        case .related:
            RelatedPanel(extras: extras)
        }
    }
}

/// The cover (16:9 for a video), then title and artist with Like and More, the seek bar, the
/// transport and the volume.
private struct PlayerColumn: View {
    let art: URL?
    let cover: Namespace.ID
    let layout: NowPlayingLayout
    let extras: SongExtras
    let systemColorScheme: ColorScheme
    @Environment(Player.self) private var player
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying

    var body: some View {
        let scale = layout.controlScale
        let actionSize = (36 * scale).rounded()
        VStack(spacing: layout.stackSpacing) {
            FlippableArtwork(art: art, cover: cover, size: layout.coverSize, extras: extras,
                             systemColorScheme: systemColorScheme)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.current?.title ?? "Nothing playing")
                        .font(.system(size: (22 * scale).rounded(), weight: .bold))
                    // Their page, as in the design: Now Playing steps aside for it.
                    Button(player.current?.artist ?? "", action: goToArtist)
                        .buttonStyle(RowLinkStyle())
                        .font(.system(size: (15 * scale).rounded()))
                        .foregroundStyle(.secondary)
                        .accessibilityHint("Shows the artist")
                        .contextMenu { if let artist = player.current?.artistItem { LibraryMenu(item: artist) } }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                SaveToPlaylistButton(song: player.current, answersShortcut: true)
                    .buttonStyle(GlyphButtonStyle(size: actionSize, onGlass: true))
                LikeButton(videoID: player.current?.videoID)
                    .buttonStyle(GlyphButtonStyle(size: actionSize, onGlass: true))
                NowPlayingMoreMenu(item: player.current, size: actionSize)
            }
            .padding(.top, layout.titleTopPadding)
            .frame(width: layout.controlsWidth)
            VStack(spacing: 3) {
                SeekBar(thickness: (6 * scale).rounded(), height: (14 * scale).rounded())
                HStack {
                    if player.isLive {
                        LiveTag(large: true)
                    } else {
                        SongTime { $0.position }
                    }
                    Spacer()
                    if !player.isLive {
                        SongTime(sign: "−") { max(0, $0.duration - $0.position) }
                    }
                }
                .font(.system(size: (12 * scale).rounded()).monospacedDigit())
                .foregroundStyle(.secondary)
            }
            .frame(width: layout.controlsWidth)
            .fadesWhenIdle()
            NowPlayingTransport(spacing: layout.transportSpacing, scale: scale)
                .fadesWhenIdle()
            VolumeSlider()
                .tint(.white)
                .frame(width: layout.volumeWidth)
                .fadesWhenIdle()
        }
    }

    private func goToArtist() {
        guard let id = player.current?.artistID else { return }
        showsNowPlaying?.wrappedValue = false
        page?.wrappedValue = .artist(id)
    }
}

/// A time that runs with the song, in a view of its own: each tick draws it alone, not the column around it.
private struct SongTime: View {
    var sign = ""
    let time: (Player) -> Double
    @Environment(Player.self) private var player

    var body: some View { Text(verbatim: sign + timeText(time(player))) }
}
