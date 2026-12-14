import AppKit
import SwiftUI

/// Observes trackpad scrolls over the cover without taking clicks from its controls.
/// Scrubbing follows macOS trackpad momentum/inertia smoothly via `onScrubPreview`;
/// swiping above the scrubber drives live paper-stacking via `onSwipeOffset`/`onSwipeEnd`.
struct MiniPlayerCoverScroll: NSViewRepresentable {
    let player: Player
    let enabled: Bool
    let scrubberFrame: CGRect
    let restingBandHeight: CGFloat
    var maxSwipeTravel: CGFloat?
    let onSwipeOffset: (CGFloat) -> Void
    let onSwipeEnd: (CGFloat) -> Void
    var onVerticalSwipe: ((MiniPlayerSwipe.VerticalDirection) -> Void)?
    let onScrubPreview: (Double?) -> Void

    func makeNSView(context: Context) -> Monitor { Monitor() }

    func updateNSView(_ view: Monitor, context: Context) {
        view.configuration = self
    }

    private struct Scroll {
        let trackID: UUID
        let scrubberWidth: CGFloat?
        let startPosition: Double
        var swipe = MiniPlayerSwipe()
        var lastTravel: CGFloat = 0
        var hasHorizontal = false
    }

    final class Monitor: NSView {
        var configuration: MiniPlayerCoverScroll? {
            didSet { if configuration?.enabled != true { cancel() } }
        }

        private var scroll: Scroll?
        private var monitor: Any?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            cancel()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }

        private func cancel() {
            if let session = scroll, session.scrubberWidth != nil {
                configuration?.onScrubPreview(nil)
            } else if scroll != nil {
                configuration?.onSwipeEnd(0)
            }
            scroll = nil
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, event.hasPreciseScrollingDeltas,
                  let configuration, configuration.enabled else { return false }

            let phase = event.phase
            let momentum = event.momentumPhase
            let player = configuration.player

            // Momentum events continue an active scrub session for fluid macOS touchpad inertia.
            if !momentum.isEmpty {
                return handleMomentum(event, momentum: momentum, player: player, configuration: configuration)
            }

            if phase == .began {
                scroll = begin(at: convert(event.locationInWindow, from: nil), configuration: configuration)
            }
            guard var session = scroll, player.current?.id == session.trackID else {
                cancel()
                return false
            }

            if phase == .ended || phase == .cancelled {
                return finishFingerPhase(session, cancelled: phase == .cancelled,
                                         player: player, configuration: configuration)
            }
            guard phase == .changed else { return false }

            let dx = MiniPlayerSwipe.fingerDelta(event.scrollingDeltaX,
                                                 invertedFromDevice: event.isDirectionInvertedFromDevice)
            let dy = MiniPlayerSwipe.fingerDelta(event.scrollingDeltaY,
                                                 invertedFromDevice: event.isDirectionInvertedFromDevice)
            let limit = session.scrubberWidth == nil ? configuration.maxSwipeTravel : nil
            if let travel = session.swipe.add(dx: dx, dy: dy, maxTravel: limit) {
                session.hasHorizontal = true
                session.lastTravel = travel
                if let width = session.scrubberWidth {
                    previewScrub(player, from: session.startPosition, dx: travel,
                                 width: width, configuration: configuration)
                } else {
                    configuration.onSwipeOffset(travel)
                }
            }
            scroll = session
            return session.hasHorizontal || (session.scrubberWidth == nil && session.swipe.verticalDirection != nil)
        }

        private func handleMomentum(_ event: NSEvent, momentum: NSEvent.Phase,
                                    player: Player, configuration: MiniPlayerCoverScroll) -> Bool {
            guard var session = scroll, let width = session.scrubberWidth,
                  player.current?.id == session.trackID else { return false }
            let dx = MiniPlayerSwipe.fingerDelta(event.scrollingDeltaX,
                                                 invertedFromDevice: event.isDirectionInvertedFromDevice)
            if let travel = session.swipe.add(dx: dx, dy: 0) {
                session.lastTravel = travel
                previewScrub(player, from: session.startPosition, dx: travel,
                             width: width, configuration: configuration)
            }
            if momentum == .ended || momentum == .cancelled {
                commitScrub(player, from: session.startPosition, dx: session.lastTravel,
                            width: width, configuration: configuration)
                scroll = nil
            } else {
                scroll = session
            }
            return true
        }

        private func finishFingerPhase(_ session: Scroll, cancelled: Bool,
                                       player: Player, configuration: MiniPlayerCoverScroll) -> Bool {
            if let width = session.scrubberWidth {
                if cancelled {
                    configuration.onScrubPreview(nil)
                    scroll = nil
                } else if session.hasHorizontal {
                    // Commit immediately so non-momentum scrubs land right away; keep session alive
                    // in case macOS delivers momentum events right after finger lift.
                    commitScrub(player, from: session.startPosition, dx: session.lastTravel,
                                width: width, configuration: configuration, clearPreview: false)
                    scroll = session
                    let trackID = session.trackID
                    let travel = session.lastTravel
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(60))
                        guard let self, let current = self.scroll,
                              current.trackID == trackID, current.lastTravel == travel else { return }
                        self.configuration?.onScrubPreview(nil)
                        self.scroll = nil
                    }
                } else {
                    scroll = nil
                }
                return session.hasHorizontal
            }
            scroll = nil
            if !cancelled, !session.hasHorizontal, let vertical = session.swipe.verticalDirection {
                configuration.onVerticalSwipe?(vertical)
                return true
            }
            configuration.onSwipeEnd(cancelled ? 0 : session.lastTravel)
            return session.hasHorizontal
        }

        private func begin(at point: CGPoint, configuration: MiniPlayerCoverScroll) -> Scroll? {
            let player = configuration.player
            guard bounds.contains(point), let trackID = player.current?.id else { return nil }
            let scrubber = configuration.scrubberFrame
            let width: CGFloat? = if scrubber.contains(point) {
                scrubber.width
            } else if point.y >= bounds.maxY - configuration.restingBandHeight {
                bounds.width
            } else {
                nil
            }
            return Scroll(trackID: trackID, scrubberWidth: width, startPosition: player.position)
        }

        private func previewScrub(_ player: Player, from startPosition: Double, dx: CGFloat,
                                  width: CGFloat, configuration: MiniPlayerCoverScroll) {
            guard !player.isLive,
                  let position = MiniPlayerSwipe.seekPosition(from: startPosition, dx: dx,
                                                              width: width, duration: player.duration) else { return }
            configuration.onScrubPreview(position)
        }

        private func commitScrub(_ player: Player, from startPosition: Double, dx: CGFloat,
                                 width: CGFloat, configuration: MiniPlayerCoverScroll,
                                 clearPreview: Bool = true) {
            if !player.isLive,
               let position = MiniPlayerSwipe.seekPosition(from: startPosition, dx: dx,
                                                           width: width, duration: player.duration),
               player.position != position {
                player.seek(to: position)
            }
            if clearPreview { configuration.onScrubPreview(nil) }
        }
    }
}
