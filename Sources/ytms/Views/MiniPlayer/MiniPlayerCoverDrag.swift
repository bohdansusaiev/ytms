import AppKit
import SwiftUI

/// The artwork between the header and transport takes mouse swipes. The rest of the background can move
/// the window as before, and the buttons and scrubber handle their own drags.
struct MiniPlayerCoverDrag: NSViewRepresentable {
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: (CGFloat) -> Void

    func makeNSView(context: Context) -> DragArea { DragArea() }

    func updateNSView(_ view: DragArea, context: Context) {
        view.onDragChanged = onDragChanged
        view.onDragEnded = onDragEnded
    }

    final class DragArea: NSView {
        var onDragChanged: (CGFloat) -> Void = { _ in }
        var onDragEnded: (CGFloat) -> Void = { _ in }
        private var movedByBackground: Bool?
        private var startPoint: NSPoint?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
            addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self))
            if let window {
                let pointer = convert(window.mouseLocationOutsideOfEventStream, from: nil)
                holdWindow(bounds.contains(pointer) || startPoint != nil)
            }
        }

        override func mouseEntered(with event: NSEvent) { holdWindow(true) }
        override func mouseExited(with event: NSEvent) { holdWindow(startPoint != nil) }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if startPoint != nil { onDragEnded(0) }
            startPoint = nil
            holdWindow(false)
            super.viewWillMove(toWindow: newWindow)
        }

        override func mouseDown(with event: NSEvent) {
            startPoint = event.locationInWindow
        }

        override func mouseDragged(with event: NSEvent) {
            guard let startPoint else { return }
            let dx = event.locationInWindow.x - startPoint.x
            let dy = event.locationInWindow.y - startPoint.y
            if abs(dx) > abs(dy) {
                onDragChanged(dx)
            }
        }

        override func mouseUp(with event: NSEvent) {
            guard let startPoint else { return }
            self.startPoint = nil
            let point = event.locationInWindow
            holdWindow(bounds.contains(convert(point, from: nil)))
            let dx = point.x - startPoint.x
            let dy = point.y - startPoint.y
            onDragEnded(abs(dx) >= abs(dy) * 1.4 ? dx : 0)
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
