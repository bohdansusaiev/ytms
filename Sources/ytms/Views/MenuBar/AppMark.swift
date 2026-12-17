import AppKit

/// The app icon's mark, two songs flowing into one, as a template image for the menu bar (it takes
/// the bar's colour, light or dark). The second song's line is half strength, as in the icon.
@MainActor
enum AppMark {
    /// The mark, with a play triangle beside its stem while a song plays (the Dock icon's play badge, in one colour)
    /// and a dot at its top right for an update the user hasn't looked at. Both are drawn into the image because the
    /// status item shows only the label's image, never a SwiftUI overlay. Always the same size, so nothing beside it
    /// shifts.
    static func image(isPlaying: Bool, badged: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            // The icon's 24-point drawing, scaled to fit.
            let scale = rect.width / 24
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * scale, y: y * scale) }
            func stroke(_ path: NSBezierPath, alpha: CGFloat) {
                path.lineWidth = 2.8 * scale
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                NSColor.black.withAlphaComponent(alpha).setStroke()
                path.stroke()
            }
            let joining = NSBezierPath()
            joining.move(to: point(18.7, 4))
            joining.curve(to: point(12, 15.3), controlPoint1: point(18.7, 9.8), controlPoint2: point(12, 10.3))
            stroke(joining, alpha: 0.5)
            let playing = NSBezierPath()
            playing.move(to: point(5.3, 4))
            playing.curve(to: point(12, 15.3), controlPoint1: point(5.3, 9.8), controlPoint2: point(12, 10.3))
            playing.line(to: point(12, 20))
            stroke(playing, alpha: 1)
            if isPlaying {
                let triangle = NSBezierPath()
                triangle.move(to: point(16.7, 14.5))
                triangle.line(to: point(22.4, 18))
                triangle.line(to: point(16.7, 21.5))
                triangle.close()
                triangle.lineWidth = 1.3 * scale   // rounds its corners
                triangle.lineJoinStyle = .round
                NSColor.black.set()
                triangle.fill()
                triangle.stroke()
            }
            if badged {
                // A ring knocked out of the mark around the dot, so it reads as a badge.
                let dot = NSRect(x: 13, y: 0, width: 5, height: 5)
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSColor.black.setFill()
                NSBezierPath(ovalIn: dot).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "ytms" + (isPlaying ? ", playing" : "") + (badged ? ", update available" : "")
        return image
    }
}
