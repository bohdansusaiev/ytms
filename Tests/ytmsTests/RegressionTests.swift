import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import ytms

/// Regression tests for recent UI chrome, hitbox, queue, and Now Playing layout changes.
@MainActor
struct RegressionTests {
    // MARK: - Hitboxes & Window Chrome

    /// The full-screen toolbar hook must never intercept pointer events over TopBar controls or artwork.
    @Test func fullScreenToolbarHookNeverInterceptsClicks() {
        let hook = FullScreenToolbarHook.Hook(reveal: FullScreenReveal())
        hook.frame = NSRect(x: 0, y: 0, width: 320, height: 52)

        #expect(hook.hitTest(NSPoint(x: 0, y: 0)) == nil)
        #expect(hook.hitTest(NSPoint(x: 160, y: 26)) == nil)
        #expect(hook.hitTest(NSPoint(x: 319, y: 51)) == nil)
    }

    /// TopBar's vertical inset keeps the toolbar centered on macOS's window buttons (y = 26).
    @Test func windowChromeCentersToolbarOnWindowButtons() {
        let center = WindowChrome.topInset + WindowChrome.toolbarHeight / 2
        #expect(center == 26)
    }

    // MARK: - Queue & History

    @Test func clearUpcomingKeepsHistoryAndCurrentSong() {
        let player = makePlayer(ids: ["a", "b", "c", "d"], index: 1)

        player.clearUpcoming()

        #expect(player.queue.map(\.videoID) == ["a", "b"])
        #expect(player.current?.videoID == "b")
    }

    @Test func insertClampsAfterCurrentSong() {
        let player = makePlayer(ids: ["a", "b", "c"], index: 1)
        let inserted = QueueItem(videoID: "x", title: "X", artist: "")

        player.insert(inserted, at: 0)

        #expect(player.queue.map(\.videoID) == ["a", "b", "x", "c"])
        #expect(player.current?.videoID == "b")
    }

    @Test func removeUpcomingAndHistoryPreservesCurrentSong() {
        let player = makePlayer(ids: ["a", "b", "c", "d"], index: 2)

        player.remove(atOffsets: IndexSet(integer: 3))
        #expect(player.queue.map(\.videoID) == ["a", "b", "c"])
        #expect(player.current?.videoID == "c")

        player.remove(atOffsets: IndexSet(integer: 0))
        #expect(player.queue.map(\.videoID) == ["b", "c"])
        #expect(player.current?.videoID == "c")
    }

    // MARK: - Now Playing Layout & Artwork Info

    @Test(arguments: [
        (CGSize(width: 980, height: 544), false),
        (CGSize(width: 980, height: 544), true),
        (CGSize(width: 1440, height: 900), false),
        (CGSize(width: 1440, height: 900), true)
    ])
    func nowPlayingLayoutStaysWithinBounds(size: CGSize, isVideo: Bool) {
        let layout = NowPlayingLayout.fit(in: size, isVideo: isVideo)
        let totalWidth = layout.leadingPadding + layout.controlsWidth + layout.columnSpacing
            + layout.panelWidth + layout.trailingPadding
        let totalHeight = layout.topPadding + layout.estimatedColumnHeight + layout.bottomPadding

        #expect(totalWidth <= size.width)
        #expect(totalHeight <= size.height)
        #expect(layout.coverSize.width > 0 && layout.coverSize.height > 0)
        #expect(layout.leadingPadding >= 0 && layout.trailingPadding >= 0)
        #expect(layout.topPadding >= 0 && layout.bottomPadding >= 0)
    }

    @Test func artworkInfoTabsOrder() {
        #expect(ArtworkInfoTab.allCases == [.track, .album, .artist])
    }

    // MARK: - Artwork Color & WCAG Contrast

    @Test func artworkColorMeetsWCAGContrastInLightAndDark() {
        let paleYellow = ArtworkRGB(red: 0.96, green: 0.95, blue: 0.72)
        let darkNavy = ArtworkRGB(red: 0.05, green: 0.07, blue: 0.14)

        let lightAdapted = paleYellow.accessible(for: .light)
        #expect(lightAdapted.contrastRatio(against: 1.0) >= 3.5)

        let lightIncreased = paleYellow.accessible(for: .light, increasedContrast: true)
        #expect(lightIncreased.contrastRatio(against: 1.0) >= 4.5)

        let darkAdapted = darkNavy.accessible(for: .dark)
        #expect(darkAdapted.contrastRatio(against: 0.10) >= 3.5)

        let darkIncreased = darkNavy.accessible(for: .dark, increasedContrast: true)
        #expect(darkIncreased.contrastRatio(against: 0.10) >= 4.5)
    }

    @Test func artworkColorExtractsDominantChromaticColor() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // Dark neutral background with a vibrant orange-red accent region.
        ctx.setFillColor(red: 0.08, green: 0.08, blue: 0.08, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        ctx.setFillColor(red: 0.9, green: 0.25, blue: 0.1, alpha: 1)
        ctx.fill(CGRect(x: 4, y: 4, width: 8, height: 8))

        let image = try #require(ctx.makeImage())
        let dominant = try #require(ArtworkColor.dominant(in: image))
        #expect(dominant.red > 0.7 && dominant.red > dominant.green && dominant.green > dominant.blue)
    }

    // MARK: - Helpers

    private func makePlayer(ids: [String], index: Int) -> Player {
        let player = Player(resolve: { _ in throw CancellationError() })
        let items = ids.map { QueueItem(videoID: $0, title: $0, artist: "") }
        player.restore(SavedQueue(items: items, index: index, position: 0, source: nil))
        return player
    }
}
