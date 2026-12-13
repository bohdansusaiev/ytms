import AppKit
import SwiftUI

/// Observes trackpad scrolls over the cover without taking clicks from its controls.
struct MiniPlayerCoverScroll: NSViewRepresentable {
    let player: Player
    let enabled: Bool
    let scrubberFrame: CGRect
    let restingLineHeight: CGFloat

    func makeNSView(context: Context) -> Monitor { Monitor() }

    func updateNSView(_ view: Monitor, context: Context) {
        view.configuration = self
    }

    private struct Scroll {
        let trackID: UUID
        let scrubberWidth: CGFloat?
        let startPosition: Double
        var swipe = MiniPlayerSwipe()
        var lastTravel: CGFloat?
        var lastSeek: TimeInterval = -.infinity
    }

    final class Monitor: NSView {
        var configuration: MiniPlayerCoverScroll? {
            didSet { if configuration?.enabled != true { scroll = nil } }
        }

        private var scroll: Scroll?
        private var monitor: Any?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            scroll = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, event.hasPreciseScrollingDeltas,
                  event.momentumPhase.isEmpty, let configuration, configuration.enabled else { return false }
            let phase = event.phase
            guard phase == .began || phase == .changed || phase == .ended else {
                scroll = nil
                return false
            }
            let player = configuration.player
            if phase == .began {
                scroll = begin(at: convert(event.locationInWindow, from: nil), configuration: configuration)
            }
            guard var session = scroll, player.current?.id == session.trackID else {
                scroll = nil
                return false
            }
            if phase == .ended {
                scroll = nil
                guard let travel = session.lastTravel else { return false }
                if let width = session.scrubberWidth {
                    seek(player, from: session.startPosition, dx: travel, width: width)
                } else if let direction = MiniPlayerSwipe.direction(dx: travel) {
                    direction.perform(on: player)
                }
                return true
            }
            let dx = MiniPlayerSwipe.fingerDelta(event.scrollingDeltaX,
                                                 invertedFromDevice: event.isDirectionInvertedFromDevice)
            let travel = session.swipe.add(dx: dx, dy: event.scrollingDeltaY)
            session.lastTravel = travel
            // Limit exact playback seeks while still updating the position during the swipe.
            if let width = session.scrubberWidth, let travel, event.timestamp - session.lastSeek >= 0.05 {
                seek(player, from: session.startPosition, dx: travel, width: width)
                session.lastSeek = event.timestamp
            }
            scroll = session
            return travel != nil
        }

        private func begin(at point: CGPoint, configuration: MiniPlayerCoverScroll) -> Scroll? {
            let player = configuration.player
            guard bounds.contains(point), let trackID = player.current?.id else { return nil }
            let scrubber = configuration.scrubberFrame
            let width: CGFloat? = if scrubber.contains(point) {
                scrubber.width
            } else if point.y >= bounds.maxY - configuration.restingLineHeight {
                bounds.width
            } else {
                nil
            }
            return Scroll(trackID: trackID, scrubberWidth: width, startPosition: player.position)
        }

        private func seek(_ player: Player, from startPosition: Double, dx: CGFloat, width: CGFloat) {
            guard !player.isLive,
                  let position = MiniPlayerSwipe.seekPosition(from: startPosition, dx: dx,
                                                             width: width, duration: player.duration),
                  player.position != position else { return }
            player.seek(to: position)
        }
    }
}
