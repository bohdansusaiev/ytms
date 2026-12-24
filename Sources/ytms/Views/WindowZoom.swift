import AppKit
import SwiftUI

/// The window grows to fill the screen, or shrinks back. The page is laid out for one size all the way, the larger of
/// the two, and the window opens over it or closes on it. Laid out anew at each step, its covers swelled, then shrank
/// as one more fitted in the row, and every shelf below jumped with them; and a step took longer than a frame.
@MainActor @Observable final class WindowZoom {
    static let shared = WindowZoom()

    /// The window's size the page is laid out for meanwhile; nil otherwise, and it goes by the window.
    private(set) var size: CGSize?
    @ObservationIgnored private var releasing: Task<Void, Never>?

    /// As the green button's zoom does, and a title bar's double-click.
    func zoom(_ window: NSWindow) {
        guard let screen = window.screen else { return window.zoom(nil) }
        hold(from: window.frame.size, to: window.isZoomed ? window.frame.size : screen.visibleFrame.size)
        Task {   // once the page has its size
            window.zoom(nil)
            release(once: window)
        }
    }

    func hold(from old: CGSize, to new: CGSize) {
        releasing?.cancel()
        size = CGSize(width: max(old.width, new.width), height: max(old.height, new.height))
    }

    /// Lets go once the window has stood still for a moment: macOS may still be moving it as `zoom` returns.
    private func release(once window: NSWindow) {
        releasing = Task {
            var last = window.frame
            repeat {
                last = window.frame
                try? await Task.sleep(for: .milliseconds(50))
            } while !Task.isCancelled && window.frame != last
            if !Task.isCancelled { release() }
        }
    }

    func release() { size = nil }
}

extension View {
    /// Laid out for the size the window is on its way to, if it's zooming; `sides` is what's beside the page.
    func holdsWhileZooming(sides: CGFloat) -> some View {
        modifier(HoldsWhileZooming(sides: sides))
    }
}

private struct HoldsWhileZooming: ViewModifier {
    let sides: CGFloat
    private let zoom = WindowZoom.shared

    func body(content: Content) -> some View {
        content
            .frame(width: zoom.size.map { max(0, $0.width - sides) }, height: zoom.size?.height)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
    }
}
