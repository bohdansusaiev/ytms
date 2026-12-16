import AppKit
import SwiftUI

/// The Dock icon while a song plays: the app icon with moving bars in place of its mark. With Settings › Appearance ›
/// Animated Dock icon off, or Reduce Motion or Low Power Mode on, it keeps its mark, with still bars beside the stem.
/// Paused, the app's own icon is back.
@MainActor
enum DockIcon {
    static let key = "animatedDockIcon"
    /// Ten frames a second, drawn once and then reused: about 4% of one core, the Dock's share included. Drawing
    /// each one as it's shown took twice that.
    private static let frameTime = 0.1
    private static let frameCount = 20

    /// Watches the player for as long as the app runs. Unbundled (`swift run`) there's no icon to change.
    static func watch(_ player: Player) {
        guard let ground = Bundle.main.image(forResource: "DockIconGround"),
              let still = Bundle.main.image(forResource: "DockIconStill") else { return }
        Task {
            var bars: Task<Void, Never>?
            await observeChanges { player.isPlaying } _: { isPlaying in
                bars?.cancel()
                bars = nil
                if isPlaying {
                    bars = Task { await show(movingOn: ground, still: still) }
                } else if NSApp.dockTile.contentView != nil {
                    NSApp.dockTile.contentView = nil
                    NSApp.dockTile.display()
                }
            }
        }
    }

    /// Shows the bars, or `still`, until it's cancelled. Still, it looks once a second whether they should move again.
    private static func show(movingOn ground: NSImage, still: NSImage) async {
        guard !Task.isCancelled else { return }   // paused again before it began
        let moving = (0..<frameCount).map { image(DockBars.heights(at: Double($0) / Double(frameCount)), on: ground) }
        let tile = NSImageView()
        tile.imageScaling = .scaleProportionallyUpOrDown
        NSApp.dockTile.contentView = tile
        var frame = 0
        while !Task.isCancelled {
            let moves = UserDefaults.standard.object(forKey: key) as? Bool ?? true
                && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                && !ProcessInfo.processInfo.isLowPowerModeEnabled && CGDisplayIsAsleep(CGMainDisplayID()) == 0
            let next = moves ? moving[frame % frameCount] : still
            if tile.image !== next {
                tile.image = next
                NSApp.dockTile.display()
            }
            frame += 1
            try? await Task.sleep(for: .seconds(moves ? frameTime : 1))
        }
    }

    /// At the Dock's largest, 128 points.
    private static func image(_ heights: [Double], on ground: NSImage) -> NSImage? {
        let renderer = ImageRenderer(content: DockBars(heights: heights, ground: ground))
        renderer.scale = 2
        return renderer.nsImage
    }
}
