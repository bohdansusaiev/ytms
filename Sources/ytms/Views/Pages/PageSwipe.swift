import AppKit
import SwiftUI

/// Two fingers across the page go Back and Forward, as in Safari, if System Settings › Trackpad › Swipe between pages
/// says so. macOS follows the fingers (`trackSwipeEvent`); a chevron comes in from the side with them.
struct PageSwipe: View {
    let canGoBack: Bool
    let canGoForward: Bool
    let goBack: () -> Void
    let goForward: () -> Void
    /// 1 is all the way Back, -1 Forward.
    @State private var amount: CGFloat = 0

    var body: some View {
        SwipeArea(canGoBack: canGoBack, canGoForward: canGoForward, amount: $amount) {
            if $0 { goBack() } else { goForward() }
        }
        .overlay(alignment: amount < 0 ? .trailing : .leading) {
            if amount != 0 {
                Image(systemName: amount < 0 ? "chevron.forward" : "chevron.backward")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(.regularMaterial, in: .circle)
                    .opacity(min(1, abs(amount) * 2))
                    .offset(x: amount.sign == .minus ? 40 + amount * 56 : amount * 56 - 40)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Whether fingers on the trackpad are swiping between pages, told once a gesture from its first real move.
struct SwipeIntent {
    private var isDecided = false
    private var across: CGFloat = 0
    private var along: CGFloat = 0

    /// True once, as the gesture turns out to be a swipe that can go somewhere.
    mutating func isSwipe(began: Bool, across dx: CGFloat, along dy: CGFloat, canGoBack: Bool,
                          canGoForward: Bool) -> Bool {
        if began { self = SwipeIntent() }
        guard !isDecided else { return false }
        across += dx
        along += dy
        guard abs(across) + abs(along) >= 3 else { return false }
        isDecided = true
        return abs(across) > 2 * abs(along) && (across > 0 ? canGoBack : canGoForward)
    }
}

private struct SwipeArea: NSViewRepresentable {
    let canGoBack: Bool
    let canGoForward: Bool
    @Binding var amount: CGFloat
    let go: (_ back: Bool) -> Void

    func makeNSView(context: Context) -> SwipeAreaView { SwipeAreaView() }

    func updateNSView(_ view: SwipeAreaView, context: Context) {
        (view.canGoBack, view.canGoForward) = (canGoBack, canGoForward)
        view.moved = { amount = $0 }
        view.go = go
    }

    static func dismantleNSView(_ view: SwipeAreaView, coordinator: ()) { view.stop() }
}

private final class SwipeAreaView: NSView {
    var canGoBack = false
    var canGoForward = false
    var moved: (CGFloat) -> Void = { _ in }
    var go: (Bool) -> Void = { _ in }
    private var intent = SwipeIntent()
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.takes(event) == true ? nil : event
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    private func takes(_ event: NSEvent) -> Bool {
        guard event.window === window, event.hasPreciseScrollingDeltas,
              !event.phase.isDisjoint(with: [.began, .changed]), NSEvent.isSwipeTrackingFromScrollEventsEnabled,
              bounds.contains(convert(event.locationInWindow, from: nil)),
              intent.isSwipe(began: event.phase.contains(.began), across: event.scrollingDeltaX,
                             along: event.scrollingDeltaY, canGoBack: canGoBack, canGoForward: canGoForward),
              !scrollsAcross(under: event) else { return false }
        let least: CGFloat = canGoForward ? -1 : 0, most: CGFloat = canGoBack ? 1 : 0
        event.trackSwipeEvent(options: [.lockDirection, .clampGestureAmount], dampenAmountThresholdMin: least,
                              max: most) { [weak self] amount, phase, isComplete, _ in
            MainActor.assumeIsolated {
                self?.moved(isComplete ? 0 : amount)
                if phase == .ended, amount != 0 { self?.go(amount > 0) }
            }
        }
        return true
    }

    /// Over something that scrolls sideways itself, the fingers are for it.
    private func scrollsAcross(under event: NSEvent) -> Bool {
        var view = window?.contentView?.hitTest(event.locationInWindow)
        while let here = view {
            if let scroll = here as? NSScrollView, let document = scroll.documentView,
               document.frame.width > scroll.contentView.bounds.width + 1 { return true }
            view = here.superview
        }
        return false
    }
}
