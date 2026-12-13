import SwiftUI

/// The artwork, blurred and saturated, drifting slowly; a still blur with Reduce Motion.
struct LivingArtwork: View {
    let url: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Settings › Appearance › Living artwork; off, like Reduce Motion, the blur stands still.
    @AppStorage("livingArtwork") private var living = true

    var body: some View {
        let still = reduceMotion || !living
        GeometryReader { geo in
            // Blurred small, flattened, then scaled up to cover the window: it looks the same as
            // blurring a window-sized picture every frame, for a sliver of the work.
            let base: CGFloat = 120
            let fill = max(geo.size.width, geo.size.height) / base * 1.6
            TimelineView(.animation(paused: still)) { context in
                let t = still ? 0 : context.date.timeIntervalSinceReferenceDate
                ArtworkView(url: url)
                    .frame(width: base, height: base)
                    .blur(radius: 70 / fill)
                    .saturation(1.4)
                    .drawingGroup()
                    .scaleEffect(fill * (1 + 0.05 * sin(t / 9)))
                    .rotationEffect(.degrees(6 * sin(t / 13)))
                    .offset(x: 40 * sin(t / 11), y: 30 * cos(t / 15))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .overlay { Color.black.opacity(0.32) }
        // The design's ground, under a cover still loading or a song without one: never the page.
        .background(Color(red: 20 / 255, green: 20 / 255, blue: 22 / 255))
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
