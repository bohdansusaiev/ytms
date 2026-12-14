import CoreGraphics

/// Sizes and spacing for Now Playing's body below its header: scales down smoothly to fit the
/// 980×600 minimum window, preserves design dimensions at 1280×748, and grows artwork, controls,
/// and the right panel proportionally on larger windows.
struct NowPlayingLayout: Equatable, Sendable {
    let coverSize: CGSize
    let controlsWidth: CGFloat
    let controlScale: CGFloat
    let panelWidth: CGFloat
    /// The widest the panel can be dragged here: the player column keeps room for its controls.
    let maxPanelWidth: CGFloat
    let columnSpacing: CGFloat
    let leadingPadding: CGFloat
    let trailingPadding: CGFloat
    let topPadding: CGFloat
    let bottomPadding: CGFloat
    let stackSpacing: CGFloat
    let titleTopPadding: CGFloat
    let transportSpacing: CGFloat
    let volumeWidth: CGFloat

    /// Non-cover fixed heights inside `PlayerColumn` at `controlScale == 1`: title + artist (~47),
    /// seek bar + times (31), transport play button (62), volume slider + clearance (24), plus margin.
    static let fixedChromeHeight: CGFloat = 166

    /// Total estimated height of `PlayerColumn` for this layout.
    var estimatedColumnHeight: CGFloat {
        coverSize.height + (Self.fixedChromeHeight * controlScale).rounded() + titleTopPadding + stackSpacing * 4
    }

    /// Proportional panel width for a window of `width` when the user hasn't pinned a custom width.
    static func proportionalPanelWidth(for windowWidth: CGFloat, maxPanelWidth: CGFloat) -> CGFloat {
        let extra = max(0, windowWidth - 1280) * 0.22
        return clamp((WindowChrome.panelWidth + extra).rounded(),
                     min: WindowChrome.panelWidth, max: maxPanelWidth)
    }

    /// Computes layout metrics for the region below Now Playing's header (`availableSize`).
    /// Pass `panelWidth: nil` (or `<= 0`) to scale the right panel proportionally with window width.
    static func fit(in availableSize: CGSize, isVideo: Bool, panelWidth requested: CGFloat? = nil) -> Self {
        let width = max(availableSize.width, 0)
        let height = max(availableSize.height, 0)

        // 0 at the minimum window's body height, 1 at spacious sizes (1280×748).
        let minimumBodyHeight = 600 - WindowChrome.topInset - WindowChrome.toolbarHeight
        let hScale = clamp((height - minimumBodyHeight) / (680 - minimumBodyHeight), min: 0, max: 1)
        let wScale = clamp((width - 980) / (1140 - 980), min: 0, max: 1)

        // 1.0 up to 1280×748, growing proportionally above it.
        let growScale = clamp(min(width / 1280, height / 748), min: 1, max: 1.75)
        let controlScale = (1 + (growScale - 1) * 0.4).rounded(to: 0.02)

        let topPadding = WindowChrome.panelGap
        let bottomPadding = WindowChrome.sideInset
        let leadingPadding = lerp(36, 56, wScale).rounded()
        let trailingPadding = WindowChrome.sideInset
        let columnSpacing = lerp(32, 48, wScale).rounded()
        let maxPanelWidth = max(WindowChrome.panelWidth,
                                min(640, width - leadingPadding - trailingPadding - columnSpacing - 340))

        let panelWidth: CGFloat
        if let requested, requested > 0 {
            panelWidth = clamp(requested, min: WindowChrome.panelWidth, max: maxPanelWidth)
        } else {
            panelWidth = proportionalPanelWidth(for: width, maxPanelWidth: maxPanelWidth)
        }

        let stackSpacing = (lerp(12, 16, hScale) * controlScale).rounded()
        let titleTopPadding = (lerp(2, 6, hScale) * controlScale).rounded()

        let availableColumnWidth = max(240, width - leadingPadding - trailingPadding - columnSpacing - panelWidth)
        let availableBodyHeight = max(0, height - topPadding - bottomPadding)
        let chromeHeight = (fixedChromeHeight * controlScale).rounded() + titleTopPadding + stackSpacing * 4
        let maxCoverHeight = max(140, availableBodyHeight - chromeHeight)

        let coverSize: CGSize
        if isVideo {
            let targetWidth = (600 * growScale).rounded()
            let maxWidth = min(targetWidth, availableColumnWidth)
            let widthFromHeight = maxCoverHeight * 16 / 9
            let fittedWidth = min(maxWidth, widthFromHeight).rounded(.down)
            let fittedHeight = min((338 * growScale).rounded(), (fittedWidth * 9 / 16).rounded())
            coverSize = CGSize(width: max(200, fittedWidth), height: max(112, fittedHeight))
        } else {
            let targetSide = (380 * growScale).rounded()
            let side = min(targetSide, availableColumnWidth, maxCoverHeight).rounded(.down)
            let clamped = max(140, side)
            coverSize = CGSize(width: clamped, height: clamped)
        }

        let minControls = (306 * controlScale).rounded()
        let controlsWidth = min(availableColumnWidth, max(coverSize.width, minControls)).rounded(.down)
        let transportSpacing: CGFloat = controlsWidth < (322 * controlScale) ? 18 : (22 * controlScale).rounded()
        let volumeWidth = min(controlsWidth, ((isVideo ? 300 : 240) * controlScale).rounded())

        return Self(
            coverSize: coverSize,
            controlsWidth: controlsWidth,
            controlScale: controlScale,
            panelWidth: panelWidth,
            maxPanelWidth: maxPanelWidth,
            columnSpacing: columnSpacing,
            leadingPadding: leadingPadding,
            trailingPadding: trailingPadding,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            stackSpacing: stackSpacing,
            titleTopPadding: titleTopPadding,
            transportSpacing: transportSpacing,
            volumeWidth: volumeWidth
        )
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        Swift.min(upper, Swift.max(lower, value))
    }

    private static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }
}

private extension CGFloat {
    func rounded(to step: CGFloat) -> CGFloat {
        (self / step).rounded() * step
    }
}
