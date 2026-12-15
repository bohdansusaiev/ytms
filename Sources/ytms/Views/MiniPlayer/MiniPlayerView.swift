import AppKit
import SwiftUI

/// The mini player: a small window you can keep (Window › Switch to Mini Player, ⌥⌘M). The cover,
/// the cover with Up Next / Lyrics / Comments, or a strip; its ⋯ menu, right-click, and vertical
/// swipes switch fluidly between them. Native AppKit window edges resize Cover and Tall smoothly
/// within 10%–20% of screen width and down to the screen's bottom edge.
struct MiniPlayerView: View {
    @Environment(Player.self) private var player
    @AppStorage("miniPlayerForm") private var form = MiniPlayerForm.cover
    @AppStorage("miniPlayerKeepsOnTop") private var keepsOnTop = true
    @AppStorage("miniPlayerOnAllSpaces") private var onAllSpaces = true
    @AppStorage("liquidGlass") private var liquidGlass = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var extras = SongExtras()
    @State private var comments = SongComments()
    @Namespace private var miniCover
    /// Taken on opening, as in the main window: left to macOS, it went to the first control, ring and all.
    @FocusState private var hasFocus: Bool

    /// A hidden title bar still adds its height above the content (32 pt on macOS 26). Leaving it out
    /// of the content's height makes the window the form's size, the form running up under the bar.
    private static let titleBar = NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height

    var body: some View {
        let defaultSize = form.size
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
                if form == .strip {
                    MiniPlayerStrip(coverNamespace: miniCover, onVerticalSwipe: handleVerticalSwipe)
                        .transition(.opacity)
                } else {
                    VStack(spacing: 0) {
                        MiniPlayerCover(size: width, extras: extras, coverNamespace: miniCover,
                                        onVerticalSwipe: handleVerticalSwipe)
                        if form == .coverWithPanel {
                            MiniPlayerPanel(extras: extras, comments: comments)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background {
                        if form == .coverWithPanel {
                            let scale = max(1, max(width, geo.size.height) / 120)
                            ArtworkView(url: player.current?.artworkURL)
                                .frame(width: width / scale, height: geo.size.height / scale)
                                .blur(radius: reduceTransparency ? 0 : 40 / scale)
                                .saturation(1.4)
                                .drawingGroup()
                                .scaleEffect(scale)
                                .frame(width: width, height: geo.size.height)
                                .overlay(.black.opacity(reduceTransparency ? 0.85 : 0.5))
                                .scaleEffect(1.4)
                                .transition(.opacity)
                        }
                    }
                    .clipped()
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.30, bounce: 0.12),
                       value: form)
        }
        .ignoresSafeArea()
        .frame(
            minWidth: form == .strip ? defaultSize.width : MiniPlayerScreenBounds.minimumWidth,
            idealWidth: defaultSize.width,
            maxWidth: form == .strip ? defaultSize.width : .infinity,
            minHeight: (form == .strip ? defaultSize.height : MiniPlayerScreenBounds.minimumWidth) - Self.titleBar,
            idealHeight: defaultSize.height - Self.titleBar,
            maxHeight: form == .strip ? defaultSize.height - Self.titleBar : .infinity
        )
        .background {
            MiniPlayerWindowStyle(
                keepsOnTop: keepsOnTop,
                onAllSpaces: onAllSpaces,
                form: form,
                reduceMotion: reduceMotion,
                onFormChange: setForm
            )
        }
        .contextMenu { MiniPlayerMenu() }
        // Behind it all and out of the mouse's way: the window is dragged by its background.
        .background { Color.clear.holdsFocus($hasFocus, in: MiniPlayer.id).allowsHitTesting(false) }
        .task {
            await Task.yield()   // asked for at once, it's ignored
            hasFocus = true
        }
        .containerBackground(glass ? AnyShapeStyle(.thinMaterial) : AnyShapeStyle(.windowBackground), for: .window)
    }

    private func handleVerticalSwipe(_ direction: MiniPlayerSwipe.VerticalDirection) {
        switch direction {
        case .down:
            if let next = form.expanded { setForm(next) }
        case .up:
            if let prev = form.collapsed { setForm(prev) }
        }
    }

    private func setForm(_ next: MiniPlayerForm) {
        if reduceMotion {
            form = next
        } else {
            withAnimation(.spring(duration: 0.30, bounce: 0.12)) {
                form = next
            }
        }
    }

    private var glass: Bool { liquidGlass && !reduceTransparency }
}

/// Applies `matchedGeometryEffect` when an optional namespace is provided and motion isn't reduced.
struct OptionalMatchedGeometry: ViewModifier {
    let id: String
    let namespace: Namespace.ID?
    let enabled: Bool

    func body(content: Content) -> some View {
        if let namespace, enabled {
            content.matchedGeometryEffect(id: id, in: namespace)
        } else {
            content
        }
    }
}
