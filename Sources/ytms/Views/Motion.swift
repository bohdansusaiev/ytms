import AppKit
import SwiftUI

/// `withAnimation`, or none with Reduce Motion on, for what moves the page: a list opened out, a row gone, a scroll.
@MainActor
func withMotion(_ animation: Animation = .smooth,
                reduced: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, _ change: () -> Void) {
    withAnimation(reduced ? nil : animation, change)
}
