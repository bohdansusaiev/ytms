import AppKit
import SwiftUI

/// The artwork between the header and transport takes mouse swipes. The rest of the background can move
/// the window as before, and the buttons and scrubber handle their own drags.
struct MiniPlayerCoverDrag: NSViewRepresentable {
    let onSwipe: (MiniPlayerSwipe.Direction) -> Void

    func makeNSView(context: Context) -> DragArea { DragArea() }

    func updateNSView(_ view: DragArea, context: Context) {
        view.onSwipe = onSwipe
    }

    final class DragArea: NSView {
        var onSwipe: (MiniPlayerSwipe.Direction) -> Void = { _ in }
        private var movedByBackground: Bool?
        private var start: (point: NSPoint, onSwipe: (MiniPlayerSwipe.Direction) -> Void)?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
            addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self))
            if let window {
                let pointer = convert(window.mouseLocationOutsideOfEventStream, from: nil)
                holdWindow(bounds.contains(pointer) || start != nil)
            }
        }

        override func mouseEntered(with event: NSEvent) { holdWindow(true) }
        override func mouseExited(with event: NSEvent) { holdWindow(start != nil) }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            start = nil
            holdWindow(false)
            super.viewWillMove(toWindow: newWindow)
        }

        override func mouseDown(with event: NSEvent) {
            start = (event.locationInWindow, onSwipe)
        }

        override func mouseUp(with event: NSEvent) {
            guard let start else { return }
            self.start = nil
            let point = event.locationInWindow
            holdWindow(bounds.contains(convert(point, from: nil)))
            if let direction = MiniPlayerSwipe.direction(dx: point.x - start.point.x, dy: point.y - start.point.y) {
                start.onSwipe(direction)
            }
        }

        // Leave isMovable to ScrubberMouse, which can be tracking at the same time.
        private func holdWindow(_ hold: Bool) {
            guard let window else { return }
            if hold, movedByBackground == nil {
                movedByBackground = window.isMovableByWindowBackground
                window.isMovableByWindowBackground = false
            } else if !hold, let movedByBackground {
                window.isMovableByWindowBackground = movedByBackground
                self.movedByBackground = nil
            }
        }
    }
}
