import SwiftUI

extension Color {
    /// The main window's ground, under the album-colour wash: near black in dark, a soft grey in light.
    static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.059, green: 0.059, blue: 0.075, alpha: 1)
            : NSColor(srgbRed: 0.953, green: 0.953, blue: 0.965, alpha: 1)
    })
}

/// A row's background: tinted while it's the playing song, lightly under the pointer.
struct RowHighlight: ViewModifier {
    /// The page the sidebar is on: grey, as the system's.
    var isCurrent = false
    var isPlaying = false
    var cornerRadius: CGFloat = 8
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(isPlaying ? AnyShapeStyle(PlayingRow()) : isCurrent ? AnyShapeStyle(.fill.tertiary)
                            : hovering ? AnyShapeStyle(.fill.quaternary)
                            : AnyShapeStyle(.clear),
                        in: .rect(cornerRadius: cornerRadius))
            .onRestingHover { hovering = $0 }
    }
}

/// Three bars bouncing in the accent colour: this song is the one playing. Still while paused, out of sight or with
/// Reduce Motion.
struct EqualizerBars: View {
    var isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    var body: some View {
        // 20 a second is plenty for bars this small; left to itself it's every frame, for as long as music plays.
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !isPlaying || reduceMotion || !visible)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3) { bar in
                    RoundedRectangle(cornerRadius: 1)
                        .frame(width: 3, height: isPlaying && !reduceMotion
                               ? 4 + 8 * (0.5 + 0.5 * sin(t * 7.8 + Double(bar) * 2.1)) : 4 + 2 * Double(bar % 2 + 1))
                }
            }
            .frame(height: 12, alignment: .bottom)
        }
        .foregroundStyle(.tint)
        .background { WindowVisibility(visible: $visible) }
        .accessibilityElement()
        .accessibilityLabel(isPlaying ? "Playing" : "Paused")
    }
}

extension View {
    /// A song's cover while it's the one playing: dimmed, with the bars over it.
    func playingBars(_ isCurrent: Bool, isPlaying: Bool) -> some View {
        overlay {
            if isCurrent {
                Color.black.opacity(0.5).overlay {
                    EqualizerBars(isPlaying: isPlaying).environment(\.colorScheme, .dark)   // on the dimmed cover
                }
            }
        }
    }
}

/// A table row's cells: fixed widths where given, the rest shared out by weight. Header and rows
/// use the same columns, so they line up; unlike Grid it works inside a lazy stack.
struct Columns: Layout {
    enum Width { case fixed(CGFloat), share(CGFloat) }
    let widths: [Width]
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 600, height: proposal.height ?? height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var fixed = spacing * CGFloat(max(0, widths.count - 1)), shares: CGFloat = 0
        for width in widths {
            switch width {
            case .fixed(let w): fixed += w
            case .share(let s): shares += s
            }
        }
        let unit = max(0, bounds.width - fixed) / max(shares, 1)
        var x = bounds.minX
        for (view, width) in zip(subviews, widths) {
            let w: CGFloat = switch width {
            case .fixed(let w): w
            case .share(let s): s * unit
            }
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                       proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + spacing
        }
    }
}

extension AnyTransition {
    /// A page coming in, as in the design: up from a little below while it fades in; only the fade
    /// with Reduce Motion. The page it replaces goes at once, so there's nothing to wait through.
    static func rise(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: reduceMotion ? .opacity
                        : .opacity.combined(with: .offset(y: 28)).combined(with: .scale(scale: 0.985)),
                    removal: .gone)
    }

    /// Out of sight from the first moment. With `.identity` alone, a page often stays until the new one's animation is
    /// over, the two pages' words on top of each other.
    private static var gone: AnyTransition {
        .modifier(active: Shown(isShown: false), identity: Shown(isShown: true)).animation(nil)
    }

    private struct Shown: ViewModifier {
        let isShown: Bool
        func body(content: Content) -> some View { content.opacity(isShown ? 1 : 0) }
    }

    /// A side panel coming and going: a short way in from its edge while it fades; only the fade
    /// with Reduce Motion. A short trip, not its whole width, so it's there as soon as you ask.
    static func slide(from edge: HorizontalEdge = .trailing, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(x: edge == .leading ? -28 : 28))
    }
}

// MARK: macOS 26 only

extension View {
    /// A bar over the top of this view that its scroll view runs on under, the content starting below it:
    /// a safe-area bar, so macOS draws its scroll edge blur under the bar, soft (on its own, a window's is
    /// hard: a line under the bar). macOS 15 has no such bar: an inset, with `TopBarBackdrop` for the blur.
    @ViewBuilder func topBar(spacing: CGFloat, @ViewBuilder _ bar: () -> some View) -> some View {
        if #available(macOS 26, *) {
            safeAreaBar(edge: .top, spacing: spacing, content: bar)
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            safeAreaInset(edge: .top, spacing: spacing, content: bar)
        }
    }

    /// Now Playing's round buttons: interactive Liquid Glass; on macOS 15, a material circle.
    @ViewBuilder func glassCircle() -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.interactive(), in: .circle)
        } else {
            background(.ultraThinMaterial, in: .circle)
        }
    }

    /// A toolbar button over a page that's always dark: macOS 15 draws it in the window's colours, near black in light
    /// mode. macOS 26 puts it on glass of its own.
    @ViewBuilder func onDarkPage() -> some View {
        if #available(macOS 26, *) {
            self
        } else {
            environment(\.colorScheme, .dark)
        }
    }

    /// The window grows and shrinks from its top right. macOS 15 has no such anchor: there it keeps
    /// its top left.
    @ViewBuilder func resizeAnchoredTopTrailing() -> some View {
        if #available(macOS 26, *) {
            windowResizeAnchor(.topTrailing)
        } else {
            self
        }
    }
}

extension ToolbarContent {
    /// No glass behind this item. macOS 15 draws none.
    @ToolbarContentBuilder func sharedBackgroundHidden() -> some ToolbarContent {
        if #available(macOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
