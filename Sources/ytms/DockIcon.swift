import AppKit
import SwiftUI

/// The Dock icon while a song plays, as picked in Settings › Appearance (`PlayingIcon`): a play badge on the mark,
/// moving bars in place of it, or the mark with still bars beside its stem. Moving bars become the still ones with
/// Reduce Motion or Low Power Mode on. All are a step brighter than the app's own icon, which is back when paused.
@MainActor
enum DockIcon {
    /// Watches the player for as long as the app runs. Unbundled (`swift run`) there's no icon to change.
    static func watch(_ player: Player) {
        guard let ground = PlayingIcon.ground,
              let stillBars = PlayingIcon.stillBars.picture, let badge = PlayingIcon.playBadge.picture else { return }
        Task {
            var bars: Task<Void, Never>?
            await observeChanges { player.isPlaying } _: { isPlaying in
                bars?.cancel()
                bars = nil
                if isPlaying {
                    bars = Task { await show(movingOn: ground, stillBars: stillBars, badge: badge) }
                } else if NSApp.dockTile.contentView != nil {
                    NSApp.dockTile.contentView = nil
                    NSApp.dockTile.display()
                }
            }
        }
    }

    /// Shows the picked icon until it's cancelled. Still, it looks twice a second for a new pick, or bars that may move
    /// again. Moving costs about 10% of one core, the Dock's share included: the Dock only shows pictures it's handed.
    private static func show(movingOn ground: NSImage, stillBars: NSImage, badge: NSImage) async {
        guard !Task.isCancelled else { return }   // paused again before it began
        let tile = NSImageView()
        tile.imageScaling = .scaleProportionallyUpOrDown
        NSApp.dockTile.contentView = tile
        let frameTime = Duration.seconds(DockBars.loopTime / Double(DockBars.frameCount))
        let start = ContinuousClock.now
        var loop: [NSImage] = []
        while !Task.isCancelled {
            let picked = PlayingIcon.chosen()
            let moves = picked == .movingBars && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                && !ProcessInfo.processInfo.isLowPowerModeEnabled && CGDisplayIsAsleep(CGMainDisplayID()) == 0
            if moves, loop.isEmpty {
                loop = DockBars.loop(on: ground, size: 128).compactMap(\.nsImage)
            }
            // By the clock, so a late frame is skipped and the bars keep their pace.
            let frame = Int((ContinuousClock.now - start) / frameTime)
            let next = moves && !loop.isEmpty ? loop[frame % loop.count] : picked == .playBadge ? badge : stillBars
            if tile.image !== next {
                tile.image = next
                NSApp.dockTile.display()
            }
            if moves {
                try? await Task.sleep(until: start + frameTime * (frame + 1), tolerance: .zero)
            } else {
                try? await Task.sleep(for: .seconds(0.5))
            }
        }
    }
}
