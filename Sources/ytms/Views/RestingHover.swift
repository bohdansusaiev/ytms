import AppKit
import SwiftUI

extension View {
    /// `onHover` for what scrolls: tells of the pointer once the page rests. Rows and cards that only pass under it
    /// have nothing to show, and each drawn again, its menu built, made scrolling stutter.
    func onRestingHover(_ action: @escaping @MainActor (Bool) -> Void) -> some View {
        modifier(RestingHover(action: action))
    }
}

private struct RestingHover: ViewModifier {
    let action: @MainActor (Bool) -> Void
    @State private var hover = HoverAtRest()

    func body(content: Content) -> some View {
        content
            .onHover { hover.pointer(isOver: $0, action) }
            .onDisappear { hover.pointer(isOver: false) { _ in } }
    }
}

/// Whether the pointer is over a view, told only while nothing scrolls. Not observed: a row passing by isn't updated.
@MainActor final class HoverAtRest {
    private let isScrolling: @MainActor () -> Bool
    private var waiting: Task<Void, Never>?
    private var isTold = false

    init(isScrolling: @escaping @MainActor () -> Bool = { Scrolling.isUnderWay }) { self.isScrolling = isScrolling }

    func pointer(isOver: Bool, _ tell: @escaping @MainActor (Bool) -> Void) {
        waiting?.cancel()
        waiting = nil
        guard isOver else {
            if isTold { tell(false) }
            isTold = false
            return
        }
        guard !isTold else { return }
        guard isScrolling() else {
            isTold = true
            return tell(true)
        }
        waiting = Task { [weak self] in
            while let self, !Task.isCancelled, self.isScrolling() {
                try? await Task.sleep(for: .milliseconds(60))
            }
            guard !Task.isCancelled else { return }   // the pointer has left since
            self?.isTold = true
            tell(true)
        }
    }
}

/// Whether anything in ytms is being scrolled: with fingers, a wheel, or gliding on after them.
@MainActor enum Scrolling {
    private static var last = -TimeInterval.infinity
    private static var monitor: Any?

    static var isUnderWay: Bool {
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                last = event.timestamp
                return event
            }
        }
        return ProcessInfo.processInfo.systemUptime - last < 0.12
    }
}
